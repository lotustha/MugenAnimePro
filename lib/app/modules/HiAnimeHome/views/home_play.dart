import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/sources/catalogue.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_billboard.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/adult_lock.dart';
import 'package:suraj_anime/app/views/views/adult_lock_guard.dart';
import 'package:suraj_anime/theme/app_color.dart';

/// Test seams. The real paths reach the network and the router.
@visibleForTesting
void Function(SmallAnimeDetail item)? openWatchDirectOverride;
@visibleForTesting
Future<List<dynamic>> Function(SmallAnimeDetail item)?
    watchDirectFetchOverride;
@visibleForTesting
void Function(List<dynamic> arguments)? watchDirectNavigateOverride;

/// `Continue` when the viewer has watched [item] (history match by detailUrl,
/// falling back to title), otherwise `Play`; [suffix] is e.g. ` in Hindi`.
String playLabel(SmallAnimeDetail item, {String suffix = ''}) {
  var watched = false;
  if (Get.isRegistered<LocalStorageService>()) {
    watched = Get.find<LocalStorageService>()
        .myWatchedHistoryList
        .any((h) => h.detailUrl.isNotEmpty
            ? h.detailUrl == item.detailUrl
            : h.title.toLowerCase() == item.title.toLowerCase());
  }
  return '${watched ? 'Continue' : 'Play'}$suffix';
}

/// Opens the watch page for [item] and lets it auto-play (it resumes the last
/// episode or starts at the first; its ad/VIP gate is untouched). Falls back
/// to the detail page when the title has nothing to play or the fetch fails.
/// Identifies the newest open; an older call that finishes late must not
/// touch the newer call's spinner or navigate.
Object? _activeOpen;

Future<void> openWatchDirect(SmallAnimeDetail item) async {
  final override = openWatchDirectOverride;
  if (override != null) return override(item);

  // Already known to be 18+ with 18+ mode off: refused before anything is
  // fetched. Unlocking from the notice carries the tap out.
  if (adultTitleLocked(path: item.detailUrl)) {
    showAdultLockedNotice(onUnlocked: () => openWatchDirect(item));
    return;
  }

  final token = _activeOpen = Object();
  Get.dialog(
    const Center(child: CircularProgressIndicator(color: AppColors.text)),
  );
  Anime? anime;
  try {
    final fetch = watchDirectFetchOverride;
    final result = fetch != null
        ? await fetch(item)
        : (await Get.find<Catalogue>()
                .sourceFor(item)
                .details(item.detailUrl))
            .toLegacyList();
    final a = result[0] as Anime;
    final seasons = (result[1] as List)
        .whereType<Season>()
        .where((s) => !a.watchUrl.contains(s.link.toString()))
        .toList();
    if (a.watchUrl != '' && (seasons.isNotEmpty || a.totalEpisodes > 0)) {
      a.seasonList = seasons.map((s) => s as Season?).toList();
      anime = a;
    }
  } catch (_) {
    anime = null;
  }
  // A newer open took over, or the viewer backed out of the spinner: this
  // call owns nothing any more, so it does nothing (no pop, no fallback).
  if (!identical(_activeOpen, token) || !(Get.isDialogOpen ?? false)) return;
  _activeOpen = null;
  Get.back<void>();

  if (anime == null) return openAnimeDetail(item);
  // The details that just came in may be the first to say this title is
  // 18+: asked again before the player opens.
  if (adultTitleLocked(isAdult: anime.isAdult, path: item.detailUrl)) {
    showAdultLockedNotice(onUnlocked: () => openWatchDirect(item));
    return;
  }
  final args = [item, anime];
  final navigate = watchDirectNavigateOverride;
  if (navigate != null) return navigate(args);
  Get.toNamed(Routes.WATCH_ANIME, arguments: args);
}

/// The white Play button: label follows the watch history, tap plays.
class HomePlayAction extends StatelessWidget {
  const HomePlayAction(
      {super.key, required this.item, this.suffix = '', this.beforeOpen});
  final SmallAnimeDetail item;
  final String suffix;
  final VoidCallback? beforeOpen;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (Get.isRegistered<LocalStorageService>()) {
        Get.find<LocalStorageService>().myWatchedHistoryList.length;
      }
      return HomePlayButton(
        label: playLabel(item, suffix: suffix),
        onPressed: () {
          beforeOpen?.call();
          openWatchDirect(item);
        },
      );
    });
  }
}
