import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/offline/offline_mode_service.dart';
import 'package:suraj_anime/app/data/sources/catalogue.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/utils/adult_lock.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';
import 'package:suraj_anime/app/utils/close_own_route.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';

/// What the locked notice says under [kAdultLockedTitle] when a title was
/// refused from somewhere other than its own page.
const String kAdultLockedNoticeMessage = 'Turn on 18+ mode to open it.';

/// The notice's action.
const String kAdultLockedNoticeAction = 'Unlock';

/// How long [adultGuard] waits for the catalogue before deciding on what it
/// already knows.
const Duration kAdultGuardFetchTimeout = Duration(seconds: 5);

/// Test seams: the notice, the catalogue and the network state.
@visibleForTesting
void Function(String message, VoidCallback? onUnlocked)?
    adultLockedNoticeOverride;
@visibleForTesting
Future<Anime?> Function(String path)? adultGuardFetchOverride;
@visibleForTesting
bool Function()? adultGuardOnlineOverride;

/// Tells the viewer a title stays closed while 18+ mode is off, with Unlock
/// on the notice. Unlock asks the phone's lock; [onUnlocked] runs once the
/// mode is on, so the tap that was refused can be carried out after all.
void showAdultLockedNotice({
  String message = kAdultLockedNoticeMessage,
  VoidCallback? onUnlocked,
}) {
  final override = adultLockedNoticeOverride;
  if (override != null) return override(message, onUnlocked);
  AppNotice.show(
    title: kAdultLockedTitle,
    message: message,
    icon: Icons.lock_outline_rounded,
    actionLabel: kAdultLockedNoticeAction,
    onAction: () => unawaited(unlockAdultThen(onUnlocked)),
  );
}

/// Asks to turn 18+ mode on and, if the phone confirms, runs [then].
Future<void> unlockAdultThen(VoidCallback? then) async {
  if (await requestAdultModeOn(null) && then != null) then();
}

/// The gate in front of every opener that plays a title straight away from
/// something stored or listed: the continue-watching card, the cast bar, a
/// comment's episode, the home Play button.
///
/// Returns the [Anime] to open with, or null when the title is closed (the
/// locked notice has been shown, and [onUnlocked] runs if the viewer
/// unlocks from it).
///
///  * known 18+ (by [anime] or by its [path]) with the mode off: refused;
///  * a stored copy saved before the flag existed says nothing either way,
///    so with the mode off and a network the catalogue is asked first
///    (behind a spinner, for at most [kAdultGuardFetchTimeout]). The answer
///    is stamped on the copy returned, so it is asked once;
///  * the catalogue not answering leaves it at what is known. The tap has
///    paid for the wait once: the next one on the same title this launch
///    opens at once, and the catalogue is asked again behind it. An 18+
///    answer then reaches the known set, which the open watch page follows.
Future<Anime?> adultGuard({
  required String path,
  required Anime anime,
  VoidCallback? onUnlocked,
}) async {
  if (adultTitleLocked(isAdult: anime.isAdult, path: path)) {
    showAdultLockedNotice(onUnlocked: onUnlocked);
    return null;
  }
  if (anime.adultKnown || AdultMode.instance.isOn) return anime;
  final online =
      adultGuardOnlineOverride?.call() ?? !OfflineModeService.noNetwork;
  if (!online) return anime;

  final key = adultTitleKey(path);
  if (_answers.containsKey(key)) {
    final said = _answers[key];
    // Said "not 18+" earlier this launch; the caller just had nowhere to
    // keep the stamped copy.
    if (said == false) return anime.withAdult(false);
    if (said == null) {
      unawaited(_ask(path));
      return anime;
    }
  }

  final fresh = await behindSpinner(_ask(path));
  if (fresh == null) return anime;
  if (adultTitleLocked(isAdult: fresh.isAdult, path: path)) {
    showAdultLockedNotice(onUnlocked: onUnlocked);
    return null;
  }
  return anime.withAdult(fresh.isAdult);
}

/// What the catalogue said this launch about each title [adultGuard] asked
/// it about, by title key: 18+ or not, or null where it did not answer.
final Map<String, bool?> _answers = {};

/// Forgets what [adultGuard] was told this launch (tests).
@visibleForTesting
void resetAdultGuardMemory() => _answers.clear();

/// The title's details from its own catalogue, or null when they did not
/// come in time. The fetch itself records an 18+ answer in the known set;
/// the answer, or the lack of one, is remembered for this launch.
Future<Anime?> _ask(String path) async {
  final key = adultTitleKey(path);
  Anime? answer;
  try {
    final fetch = adultGuardFetchOverride;
    final asked = fetch != null
        ? fetch(path)
        : Get.find<Catalogue>()
            .sourceForDetailUrl(path)
            .details(path)
            .then<Anime?>((bundle) => bundle.anime);
    answer = await asked.timeout(kAdultGuardFetchTimeout);
  } catch (_) {
    answer = null;
  }
  // A real answer is never replaced by a later failure.
  if (answer != null || !_answers.containsKey(key)) {
    _answers[key] = answer?.isAdult;
  }
  return answer;
}

/// Runs [work] with a spinner over the app, so a tap that has to ask the
/// network first is not a dead tap. The spinner is this function's own
/// route: it is closed, and only it, before the answer is handed back, so
/// whatever the caller opens next lands on a clean stack. With no window to
/// draw on it is skipped.
///
/// [holdBack] keeps the back button from closing the spinner: for work
/// that is short and bounded, where an answer arriving behind the viewer's
/// back would open a page they had walked away from.
Future<T> behindSpinner<T>(Future<T> work, {bool holdBack = true}) async {
  final context = Get.overlayContext;
  if (context == null || !context.mounted) return work;
  final navigator = Navigator.of(context, rootNavigator: true);
  final spinner = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: !holdBack,
      child: const Center(
        child: CircularProgressIndicator(color: KiroTokens.primary),
      ),
    ),
  );
  unawaited(navigator.push(spinner));
  try {
    return await work;
  } finally {
    closeRoute(spinner);
  }
}
