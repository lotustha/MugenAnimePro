import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/controllers/hi_anime_home_controller.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/device_lock.dart';

/// GetStorage keys holding lists fetched from our backend, which were
/// filtered by whichever 18+ mode was on when they were fetched.
List<String> get kAdultFilteredCacheKeys =>
    HiAnimeHomeController.adultFilteredCacheKeys;

/// What the phone's confirm sheet is headed with when 18+ mode is turned on.
const String kAdultUnlockPromptTitle = 'Unlock 18+ mode';
const String kAdultUnlockPromptSubtitle = "Confirm it's you to show 18+ titles";

/// Asks the phone to confirm its owner; see [DeviceLock.authenticate].
typedef AdultUnlock = Future<DeviceLockResult> Function();

/// How an attempt to turn 18+ mode on ended.
enum AdultUnlockOutcome {
  /// The mode was on already; the phone was not asked.
  alreadyOn,

  /// The phone confirmed its owner and the mode is now on.
  unlocked,

  /// The viewer closed the phone's prompt. Nothing to say.
  cancelled,

  /// The phone asked and did not accept (locked out, timed out).
  failed,

  /// The phone has no PIN, pattern or password to ask for.
  noLock,

  /// The phone could not ask at all.
  unavailable,
}

/// The app's own prompt: the phone's fingerprint, face, PIN, pattern or
/// password, under the 18+ heading.
Future<DeviceLockResult> askPhoneLockForAdultMode() =>
    DeviceLock.instance.authenticate(
      title: kAdultUnlockPromptTitle,
      subtitle: kAdultUnlockPromptSubtitle,
    );

/// Turns 18+ mode ON. The one way in: every switch, question and "Unlock"
/// button ends here, and the mode comes on only when the phone's own lock
/// confirms the viewer ([unlock], the system prompt unless a test says
/// otherwise). Asked every time; a mode that is already on is left alone.
///
/// With [answered] the attempt also counts as the one-time question's
/// answer, and that is recorded before the phone is asked: a viewer who
/// said Yes and then backed out of the prompt is not asked the question
/// again on the next launch.
///
/// On success the flag is stored at once (see [AdultMode.turnOnWith]), then
/// the lists fetched under the old mode are dropped and a live home re-pulls
/// its shelves. [waitForLists] false returns without waiting for that: for
/// callers with a page on screen, which follows the flag itself.
Future<AdultUnlockOutcome> unlockAdultMode({
  bool answered = false,
  AdultMode? mode,
  GetStorage? box,
  HiAnimeHomeController? Function() home = builtHomeControllerOrNull,
  AdultUnlock? unlock,
  bool waitForLists = true,
}) async {
  final flag = mode ?? AdultMode.instance;
  if (answered) flag.markAsked();
  if (flag.isOn) return AdultUnlockOutcome.alreadyOn;

  final result = await flag.turnOnWith(unlock ?? askPhoneLockForAdultMode);
  switch (result) {
    case DeviceLockResult.success:
      final lists = _refetchLists(on: true, box: box, home: home);
      if (waitForLists) {
        await lists;
      } else {
        unawaited(lists.catchError((Object e) {
          debugPrint('[adult] lists not refreshed: $e');
        }));
      }
      return AdultUnlockOutcome.unlocked;
    case DeviceLockResult.cancelled:
      return AdultUnlockOutcome.cancelled;
    case DeviceLockResult.failed:
      return AdultUnlockOutcome.failed;
    case DeviceLockResult.noLock:
      return AdultUnlockOutcome.noLock;
    case DeviceLockResult.unavailable:
      return AdultUnlockOutcome.unavailable;
  }
}

/// Records the viewer's 18+ choice and makes it visible without a restart.
///
/// Turning ON goes through [unlockAdultMode] and happens only if the phone
/// confirms its owner ([unlock]). Turning OFF asks nothing.
///
/// With [answered] the choice also counts as the one-time question's answer.
/// Every later backend request carries the new mode at once (the interceptor
/// reads the in-memory flag). The cached lists are dropped so no later screen
/// paints titles from the old mode, and a live home re-pulls its shelves.
/// Screens opened after this (search, view-all, genre lists) build fresh
/// controllers and so fetch under the new mode anyway.
///
/// Returns whether the mode changed.
Future<bool> applyAdultMode(
  bool on, {
  bool answered = false,
  AdultMode? mode,
  GetStorage? box,
  HiAnimeHomeController? Function() home = builtHomeControllerOrNull,
  AdultUnlock? unlock,
}) async {
  if (on) {
    final outcome = await unlockAdultMode(
      answered: answered,
      mode: mode,
      box: box,
      home: home,
      unlock: unlock,
    );
    return outcome == AdultUnlockOutcome.unlocked;
  }

  final flag = mode ?? AdultMode.instance;
  final changed = flag.isOn;
  flag.turnOff();
  if (answered) flag.markAsked();
  if (!changed) return false;
  await _refetchLists(on: false, box: box, home: home);
  return true;
}

/// Drops the lists cached under the other mode and reloads a live home.
Future<void> _refetchLists({
  required bool on,
  required GetStorage? box,
  required HiAnimeHomeController? Function() home,
}) async {
  final storage = box ?? GetStorage();
  for (final key in kAdultFilteredCacheKeys) {
    await storage.remove(key);
  }
  await home()?.reloadForAdultModeChange(hideAdult: !on);
}
