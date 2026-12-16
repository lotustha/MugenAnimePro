import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_downloads.dart';
import 'package:suraj_anime/app/data/offline/download_gate.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/chapter_start.dart';
import 'package:suraj_anime/app/utils/rewarded_ad_runner.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/theme/app_color.dart';

/// What the unlock dialog shows about the chapter being opened.
class ChapterUnlockTicket {
  const ChapterUnlockTicket({
    required this.chapterId,
    required this.title,
    required this.chapterTitle,
    this.thumbnail,
    this.labelOverride,
  });

  final String chapterId;

  /// The manga's title.
  final String title;
  final String chapterTitle;
  final String? thumbnail;

  /// The dialog's chapter label when it is not one chapter ("12 chapters"
  /// for a batch download).
  final String? labelOverride;

  /// "Ch 12".
  String get label => labelOverride ?? chapterUnlockLabel(chapterTitle);
}

/// The run-time half of the manga chapter gate: where its answers come from.
/// The rule and the order are [chapterGateFor] / [runChapterStart]; this only
/// supplies the ads, the page check and the dialogs, so every entry point
/// (detail, continue reading, history, downloads, offline home, the reader's
/// next / previous / chapter sheet) goes through the same one in
/// `openMangaReader`.
class MangaChapterGate {
  MangaChapterGate({
    required this.adsEnabled,
    required this.adFreeNow,
    required this.checkPages,
    required this.unlock,
    required this.unavailable,
    Future<bool> Function(ChapterUnlockTicket ticket)? unlockDownload,
    Future<void> Function()? vipOnlyDownloadAll,
  })  : unlockDownload = unlockDownload ?? unlock,
        vipOnlyDownloadAll = vipOnlyDownloadAll ?? _noPrompt;

  static Future<void> _noPrompt() async {}

  /// False for a VIP (or with ads switched off server-side).
  final bool Function() adsEnabled;

  /// Inside the shared 45-minute window.
  final bool Function() adFreeNow;

  /// Whether the chapter has pages. Null when the reader cancelled the check.
  final Future<bool?> Function(String chapterId) checkPages;

  /// The dialog and the rewarded video; true once the chapter may open.
  final Future<bool> Function(ChapterUnlockTicket ticket) unlock;

  /// Says the chapter could not be loaded.
  final void Function() unavailable;

  /// The download's dialog and rewarded video (the unlock dialog in download
  /// words); true once the download may start. Defaults to [unlock].
  final Future<bool> Function(ChapterUnlockTicket ticket) unlockDownload;

  /// Tells a free user "Download all" is VIP only and offers the VIP page
  /// ([showDownloadAllVipOnly]). Shows no ad.
  final Future<void> Function() vipOnlyDownloadAll;

  /// "Download all" is VIP only: locked for everyone [adsEnabled] is true for,
  /// inside the 45-minute window too.
  bool get downloadAllLocked => adsEnabled();

  /// Tests install their own gate here.
  static MangaChapterGate? debugOverride;

  /// The gate for this app run: none where no [AdsService] is registered
  /// (tests that do not concern ads), so the reader simply opens.
  static MangaChapterGate? resolve() {
    final override = debugOverride;
    if (override != null) return override;
    if (!Get.isRegistered<AdsService>()) return null;
    return MangaChapterGate.live(Get.find<AdsService>());
  }

  factory MangaChapterGate.live(AdsService ads) => MangaChapterGate(
        adsEnabled: () => ads.adsEnabled,
        adFreeNow: () => ads.adFreeNow,
        checkPages: _checkPagesLive,
        unlock: (t) => unlockChapterWithAdOrVip(ads: ads, ticket: t),
        unlockDownload: (t) =>
            unlockChapterWithAdOrVip(ads: ads, ticket: t, download: true),
        vipOnlyDownloadAll: () => showDownloadAllVipOnly(unit: 'chapters'),
        unavailable: () => AppNotice.show(
          title: 'Chapter unavailable',
          message: 'This chapter could not be loaded. '
              'Check your connection and try again.',
          icon: Icons.cloud_off_rounded,
        ),
      );

  /// Whether a chapter download may start: the anime download's model, one
  /// short video per download (or per "Download all" batch).
  ///
  /// * VIP, or ads switched off on the server (`adsEnabled == false`): yes,
  ///   nothing asked.
  /// * Everyone else is asked, INSIDE the 45-minute ad-free window too: the
  ///   window covers reading and watching, not downloading (owner's rule,
  ///   2026-12-16; the same as `gateDownloadWithAdOrVip`). The video it shows
  ///   still buys the shared window. No ad to be had offers Retry or VIP,
  ///   never a free download.
  ///
  /// Reading a chapter once it is downloaded is free (`openMangaReader`,
  /// [isChapterDownloadedComplete]), offline or online.
  Future<bool> allowDownload(ChapterUnlockTicket ticket) async {
    if (!adsEnabled()) return true;
    return unlockDownload(ticket);
  }

  /// One chapter open through the gate. [automatic] is the reader's
  /// auto-advance; [open] pushes the reader.
  Future<ChapterStartOutcome> start({
    required ChapterUnlockTicket ticket,
    required bool automatic,
    required FutureOr<void> Function() open,
    bool Function()? stillWanted,
  }) {
    var cancelled = false;
    return runChapterStart(
      gate: chapterGateFor(
        adsEnabled: adsEnabled(),
        adFreeNow: adFreeNow(),
        automatic: automatic,
      ),
      hasPages: () async {
        final readable = await checkPages(ticket.chapterId);
        if (readable == null) {
          cancelled = true;
          return false;
        }
        return readable;
      },
      unlock: () => unlock(ticket),
      open: open,
      unavailable: unavailable,
      stillWanted: () => !cancelled && (stillWanted?.call() ?? true),
    );
  }
}

/// Whether [chapterId] is downloaded and complete: its download finished and
/// every saved page is still on disk ([MangaDownloads.localPages]). Such a
/// chapter was paid for with one video when it was downloaded, so it opens
/// free from every entry point -- the reader's next / previous / chapter
/// sheet / end card / auto-advance included, offline or online. A chapter
/// still downloading, failed, or missing a page answers false and stays
/// gated. Tests install their own answer in [debugDownloadedOverride].
Future<bool> isChapterDownloadedComplete(String chapterId) async {
  final override = debugDownloadedOverride;
  if (override != null) return override(chapterId);
  if (!Get.isRegistered<MangaDownloads>()) return false;
  final dl = Get.find<MangaDownloads>();
  if (!dl.isReady) await dl.ready;
  return dl.localPages(chapterId)?.isNotEmpty ?? false;
}

/// See [isChapterDownloadedComplete].
bool Function(String chapterId)? debugDownloadedOverride;

/// Pages the gate fetched before asking for the ad, handed to the reader that
/// opens next so a free reader's chapter is not fetched twice. One entry:
/// only the chapter just unlocked is ever waiting.
class ChapterPagesHandoff {
  ChapterPagesHandoff._();

  static String? _id;
  static List<String>? _pages;

  static void put(String chapterId, List<String> pages) {
    _id = chapterId;
    _pages = pages;
  }

  /// The handed-over pages of [chapterId], once; null for any other chapter.
  static List<String>? take(String chapterId) {
    if (_id != chapterId) return null;
    final pages = _pages;
    _id = null;
    _pages = null;
    return pages;
  }
}

/// How long the check waits for the server's page list. The same budget the
/// episode gate gives the servers (watch_anime_controller `_serverFetchBudget`).
const Duration kChapterCheckBudget = Duration(seconds: 25);

Future<bool?> _checkPagesLive(String chapterId) async {
  // A downloaded chapter lists its files: no network, no spinner.
  final dl =
      Get.isRegistered<MangaDownloads>() ? Get.find<MangaDownloads>() : null;
  if (dl != null) {
    if (!dl.isReady) await dl.ready;
    final local = dl.localPages(chapterId);
    if (local != null) return local.isNotEmpty;
  }
  if (!Get.isRegistered<MangaApi>()) return false;
  final api = Get.find<MangaApi>();
  final fetch = api
      .chapterPages(chapterId)
      .timeout(kChapterCheckBudget)
      .then((pages) {
    if (pages.isNotEmpty) ChapterPagesHandoff.put(chapterId, pages);
    return pages.isNotEmpty;
  }).catchError((Object _) => false);
  return runWithCheckingDialog(fetch);
}

/// Shows a small "Opening chapter..." card while [work] runs, so the tap that
/// owes an ad is not a dead tap during the page check. Backing out cancels:
/// null. Same pattern as [runRewardedAdWithLoading].
Future<T?> runWithCheckingDialog<T extends Object>(Future<T> work) async {
  final cancel = Completer<void>();
  Get.dialog(
    PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !cancel.isCompleted) cancel.complete();
      },
      child: const Center(
        child: Card(
          color: AppColors.surface,
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: AppColors.brand),
                SizedBox(height: 16),
                Text('Opening chapter...',
                    style: TextStyle(color: AppColors.textMuted)),
              ],
            ),
          ),
        ),
      ),
    ),
    barrierDismissible: false,
  );
  final result = await Future.any<T?>([
    work,
    cancel.future.then((_) => null),
  ]);
  // The dialog route is already gone once the cancel fired.
  if (cancel.isCompleted) return null;
  final ctx = Get.overlayContext;
  if (ctx != null && ctx.mounted && Navigator.canPop(ctx)) Navigator.pop(ctx);
  return result;
}

/// The chapter's unlock: the episode gate's dialog and rewarded video
/// (`WatchAnimeController._unlockLockedEpisode`) in manga words. The reward is
/// the shared 45-minute window, not this chapter.
///
/// [download] words it for a download instead: the same dialog, the same
/// video and the same window, but the reward is the download starting.
Future<bool> unlockChapterWithAdOrVip({
  required AdsService ads,
  required ChapterUnlockTicket ticket,
  bool download = false,
}) {
  final vip = ads.vipPurchasable;
  return runChapterUnlock(
    download: download,
    adsEnabled: () => ads.adsEnabled,
    confirm: () => ads.showUnlockChoice(
      title: download
          ? 'Download to read offline'
          : 'Read ad-free for 45 minutes',
      message: download
          ? 'Watch one short video to download. Downloaded chapters open '
              'free, even offline, and every chapter and episode is ad-free '
              'for 45 minutes.${vip ? ' Or go VIP for no ads ever.' : ''}'
          : vip
              ? 'Watch one short video and every chapter and episode is '
                  'unlocked for 45 minutes, with no more ads. Or go VIP for '
                  'no ads ever.'
              : 'Watch one short video and every chapter and episode is '
                  'unlocked for 45 minutes, with no more ads.',
      posterUrl: ticket.thumbnail,
      animeTitle: ticket.title,
      episodeLabel: ticket.label,
    ),
    adUnavailable: () => ads.showAdUnavailable(
      message: 'We could not load an ad. This usually means an ad blocker or '
          'a private DNS is filtering them. Try again'
          '${vip ? ', or go VIP to ${download ? 'download' : 'read'} with no ads at all.' : '.'}',
      posterUrl: ticket.thumbnail,
      animeTitle: ticket.title,
      episodeLabel: ticket.label,
    ),
    showAd: () => runRewardedAdWithLoading(
      show: () => ads.showRewardedAd(optIn: false),
      loadingText: download
          ? 'Loading ad to start the download...'
          : 'Loading ad to unlock chapter...',
    ),
    openVip: () async {
      await Get.toNamed(Routes.VIP_PAGE);
    },
    onEarned: ads.grantAdFreeWindow,
    notice: (title, message) => AppNotice.show(title: title, message: message),
  );
}

/// The unlock loop's rules with the dialogs and the ad passed in, so they are
/// tested without AdMob or a navigator. Mirrors the episode's: a dismissal is
/// a "Chapter locked" notice; VIP opens the chapter only if they bought; an ad
/// that cannot load offers Retry or VIP, never a free chapter. With
/// [download] the same loop gates a download: a dismissal is silent (as the
/// anime download's), and nothing is downloaded without the video or VIP.
Future<bool> runChapterUnlock({
  bool download = false,
  required bool Function() adsEnabled,
  required Future<UnlockChoice> Function() confirm,
  required Future<UnlockChoice> Function() adUnavailable,
  required Future<RewardedAdOutcome> Function() showAd,
  required Future<void> Function() openVip,
  required void Function() onEarned,
  required void Function(String title, String message) notice,
}) async {
  var choice = await confirm();
  while (true) {
    switch (choice) {
      case UnlockChoice.dismissed:
        if (!download) {
          notice('Chapter locked',
              'Watch a short video for 45 minutes of ad-free reading, or go VIP.');
        }
        return false;

      case UnlockChoice.goVip:
        await openVip();
        // A verified purchase flips adsEnabled: read right away.
        return !adsEnabled();

      case UnlockChoice.promoEarned:
        // A promo stood in for a blocked or unfilled ad: it is that ad.
        onEarned();
        return true;

      case UnlockChoice.watchAd:
      case UnlockChoice.retry:
        final outcome = await showAd();
        switch (outcome) {
          case RewardedAdOutcome.earned:
            onEarned();
            return true;
          case RewardedAdOutcome.cancelled:
            notice(
                'No reward earned',
                download
                    ? 'You cancelled before the video finished, so the '
                        'download did not start. Watch the full video to '
                        'download.'
                    : 'You cancelled before the video finished, so no '
                        'ad-free time was added. Watch the full video for '
                        '45 minutes.');
            return false;
          case RewardedAdOutcome.skipped:
            notice(
                'No reward earned',
                download
                    ? 'The video was closed early, so the download did not '
                        'start. Watch it all the way through to download.'
                    : 'The video was closed early, so no ad-free time was '
                        'added. Watch it all the way through for 45 minutes.');
            return false;
          case RewardedAdOutcome.unavailable:
            choice = await adUnavailable();
        }
    }
  }
}
