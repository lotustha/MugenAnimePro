import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_play.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/modules/watch_anime_history/bindings/watch_anime_history_binding.dart';
import 'package:suraj_anime/app/modules/watch_anime_history/views/watch_anime_history_view.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/adult_hidden.dart';
import 'package:suraj_anime/app/utils/adult_lock.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/app/views/views/adult_lock_guard.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// Most history titles the strip shows after the one in progress.
const int kContinueMax = 15;

/// Width of a resume card (the mock's `w-64`).
const double kResumeCardWidth = 256;

/// Test seams: the real paths reach the router.
@visibleForTesting
void Function(SmallAnimeDetail? short, Anime? main)? resumeInProgressOverride;
@visibleForTesting
VoidCallback? openHistoryOverride;

/// Minutes in an episode from a listing's duration ("24m", "23 min",
/// "1h 30m", "24 min per ep"), or null when it says none.
int? episodeMinutes(String? duration) {
  final d = duration?.toLowerCase() ?? '';
  if (d.isEmpty) return null;
  final h = RegExp(r'(\d+)\s*h').firstMatch(d);
  final m = RegExp(r'(\d+)\s*m').firstMatch(d);
  final total = (h == null ? 0 : int.parse(h.group(1)!) * 60) +
      (m == null ? 0 : int.parse(m.group(1)!));
  return total > 0 ? total : null;
}

/// The line under a resume card's title: the episode's name and, when the
/// length is known, the time left -- "Arise from the Shadow · 14m left".
String resumeSubtitle({
  required Episode? episode,
  double? progress,
  String? duration,
}) {
  final parts = <String>[];
  final order = episode?.order ?? 0;
  final name = episode?.title?.trim() ?? '';
  if (name.isNotEmpty) {
    parts.add(name);
  } else if (order > 0) {
    parts.add('Episode $order');
  }
  final minutes = episodeMinutes(duration);
  if (minutes != null && progress != null && progress > 0 && progress < 1) {
    final left = (minutes * (1 - progress)).ceil();
    if (left > 0) parts.add('${left}m left');
  }
  return parts.isEmpty ? 'Resume' : parts.join(' · ');
}

/// One card of the strip, worked out from what the app keeps.
class ResumeEntry {
  const ResumeEntry({required this.item, required this.inProgress});

  final SmallAnimeDetail item;

  /// The title the player last had open: it alone has a saved position.
  final bool inProgress;
}

/// The strip's cards: the title in progress first (the one the player has a
/// position for), then the watch history, one card a title, newest first.
///
/// A title that is closed to this viewer now (18+, with 18+ mode off) gets
/// no card: the one in progress by the flag stored with it or by its path,
/// one from the history by its path. They are left out before [max] is
/// counted, so the cards behind them move up. The title in progress keeps
/// its name taken even while it is hidden, or the history would put it back
/// under another path. Nothing stored is changed.
List<ResumeEntry> resumeEntries({
  required SmallAnimeDetail? short,
  required Anime? main,
  required List<SmallAnimeDetail> history,
  int max = kContinueMax,
}) {
  final seen = <String>{
    if (main != null) main.title,
    if (main != null && short != null) short.title,
  };
  final showInProgress = main != null &&
      !adultTitleLocked(isAdult: main.isAdult, path: short?.detailUrl ?? '');
  return [
    if (showInProgress)
      ResumeEntry(
        item: short ??
            SmallAnimeDetail(
                title: main.title, imageUrl: main.imageUrl, detailUrl: '',
                subCount: 0),
        inProgress: true,
      ),
    for (final item in history
        .where((h) =>
            !adultTitleLocked(path: h.detailUrl) && seen.add(h.title))
        .take(max))
      ResumeEntry(item: item, inProgress: false),
  ];
}

/// "Continue watching", the first of the designed sections: 256-wide 16:9
/// cards in a lazy horizontal list. Absent while there is nothing to resume.
class KiroContinueWatching extends StatelessWidget {
  const KiroContinueWatching({super.key});

  static void _seeAll() {
    final override = openHistoryOverride;
    if (override != null) return override();
    Get.to(
      () => WatchAnimeHistoryView(),
      binding: WatchAnimeHistoryBinding(),
      arguments: ['Watched History', '/watched-history', false],
    );
  }

  /// Height of the strip for the text size: the card (its border, the 16:9
  /// art, 12 + title + 4 + line + 12) and the 4 under it.
  static double stripHeight(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final art = (kResumeCardWidth - 2) * 9 / 16;
    final text = scaler.scale(15) * 20 / 15 +
        KiroTokens.gutterXs +
        scaler.scale(12) * 16 / 12;
    return (2 + art + KiroTokens.gutterMd * 2 + text + KiroTokens.gutterXs)
        .ceilToDouble();
  }

  @override
  Widget build(BuildContext context) {
    final settings = Get.find<GlobalSettingsProvider>();
    final storage = Get.find<LocalStorageService>();
    return Obx(() {
      followAdultLock();
      final entries = resumeEntries(
        short: settings.globalShortAnimeDetail.value,
        main: settings.globalMainAnime.value,
        history: storage.myWatchedHistoryList.toList(),
      );
      if (entries.isEmpty) return const SizedBox.shrink();
      final pad = pageGutter(context);
      return Padding(
        padding: const EdgeInsets.only(top: kKiroSectionGap),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: pad),
              child: KiroSectionHeading(
                  title: 'Continue watching', onSeeAll: _seeAll),
            ),
            const SizedBox(height: kKiroHeadingGap),
            SizedBox(
              height: stripHeight(context),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.fromLTRB(pad, 0, pad, KiroTokens.gutterXs),
                itemCount: entries.length,
                separatorBuilder: (_, __) =>
                    const SizedBox(width: KiroTokens.gutterMd),
                itemBuilder: (context, i) {
                  final e = entries[i];
                  return e.inProgress
                      ? _InProgressCard(settings: settings, storage: storage)
                      : _HistoryCard(item: e.item, storage: storage);
                },
              ),
            ),
          ],
        ),
      );
    });
  }
}

/// The title in progress. Its own Obx: list items are built lazily, outside
/// the strip's, and the progress moves while the player runs.
class _InProgressCard extends StatelessWidget {
  const _InProgressCard({required this.settings, required this.storage});
  final GlobalSettingsProvider settings;
  final LocalStorageService storage;

  /// Straight to the player with the title as it was stored, so the 18+
  /// lock is asked here: a locked title is refused, and a copy stored
  /// before the app knew which titles are 18+ is checked first.
  Future<void> _resume() async {
    final short = settings.globalShortAnimeDetail.value;
    var main = settings.globalMainAnime.value;
    if (short != null && main != null) {
      main = await adultGuard(
          path: short.detailUrl, anime: main, onUnlocked: _resume);
      if (main == null) return;
    }
    final override = resumeInProgressOverride;
    if (override != null) return override(short, main);
    Get.toNamed(Routes.WATCH_ANIME, arguments: [short, main]);
  }

  /// Long press: off the strip, with Undo (the card has no close button in
  /// the design). The title also leaves the watch history: it is there too,
  /// and would otherwise come straight back as a history card -- which is
  /// why the last title on the strip could never be removed.
  void _remove() {
    final main = settings.globalMainAnime.value;
    final short = settings.globalShortAnimeDetail.value;
    final episode = settings.globalAnimeEpisode.value;
    final progress = settings.globalProgressBar.value;
    settings.clearContinueWatching();
    final fromHistory = storage.removeFromWatchedHistory(
        [if (main != null) main.title, if (short != null) short.title]);
    AppNotice.show(
      title: 'Removed from Continue watching',
      message: main?.title ?? short?.title ?? '',
      icon: Icons.history_rounded,
      actionLabel: 'Undo',
      onAction: () {
        if (main != null) settings.loadMainAnime(main);
        if (short != null) settings.loadShortAnimeDetail(short);
        if (episode != null) settings.loadAnimeEpisode(episode);
        settings.globalProgressBar.value = progress;
        settings.saveProgressBar();
        storage.restoreWatchedHistory(fromHistory);
      },
    );
  }

  @override
  Widget build(BuildContext context) => Obx(() {
        final main = settings.globalMainAnime.value;
        final short = settings.globalShortAnimeDetail.value;
        final episode = settings.globalAnimeEpisode.value;
        final progress = settings.globalProgressBar.value.clamp(0.0, 1.0);
        final image = (short?.imageUrl.isNotEmpty ?? false)
            ? short!.imageUrl
            : (main?.imageUrl ?? '');
        return KiroResumeCard(
          key: const ValueKey('resume-in-progress'),
          title: main?.title ?? short?.title ?? '',
          imageUrl: image,
          episode: episode?.order,
          subtitle: resumeSubtitle(
            episode: episode,
            progress: progress,
            duration: main?.duration ?? short?.duration,
          ),
          progress: progress,
          accentBadge: true,
          onTap: _resume,
          onLongPress: _remove,
        );
      });
}

/// A title from the watch history: the episode it was last on, no position
/// (the app keeps one only for the title in progress). Tap plays it from
/// there; long press takes it off the strip with Undo, like the card in
/// progress.
class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.item, required this.storage});
  final SmallAnimeDetail item;
  final LocalStorageService storage;

  Episode? _lastEpisode() {
    try {
      final list = storage.getThisAnimeWatchedEpisodeList(item);
      return list.isEmpty ? null : list.first;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final episode = _lastEpisode();
    return KiroResumeCard(
      key: ValueKey('resume:${item.detailUrl}|${item.title}'),
      title: item.title,
      imageUrl: item.imageUrl,
      episode: episode?.order,
      subtitle: resumeSubtitle(episode: episode),
      progress: null,
      onTap: () => openWatchDirect(item),
      onLongPress: _remove,
    );
  }

  void _remove() {
    final removed = storage.removeFromWatchedHistory([item.title]);
    if (removed.isEmpty) return;
    AppNotice.show(
      title: 'Removed from Continue watching',
      message: item.title,
      icon: Icons.history_rounded,
      actionLabel: 'Undo',
      onAction: () => storage.restoreWatchedHistory(removed),
    );
  }
}

/// The mock's resume card: `surface-container`, hairline, radius 8; 16:9 art
/// with a bottom scrim, "EP n" top-left, the play square bottom-right and a
/// 4 px progress bar along the foot; the title (title-md) and a line
/// (body-sm, `on-surface-variant`) under it.
class KiroResumeCard extends StatelessWidget {
  const KiroResumeCard({
    super.key,
    required this.title,
    required this.imageUrl,
    required this.subtitle,
    required this.onTap,
    this.episode,
    this.progress,
    this.accentBadge = false,
    this.onLongPress,
    this.art,
    this.badgeLabel,
    this.actionIcon = Icons.play_arrow,
  });

  /// Draws the art instead of loading [imageUrl] (a cover that needs its
  /// CDN's headers), given the art's width for the decode size.
  final Widget Function(BuildContext context, double width)? art;

  /// The badge's text instead of "EP nn" (the Manga tab's "CH 12").
  final String? badgeLabel;

  /// The glyph on the bottom-right square.
  final IconData actionIcon;

  final String title;
  final String imageUrl;
  final String subtitle;
  final int? episode;

  /// 0..1, or null when the position is not known (no bar is drawn).
  final double? progress;

  /// The first card's EP badge is `tertiary`, the rest `on-surface`.
  final bool accentBadge;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    const inner = kResumeCardWidth - 2;
    const artHeight = inner * 9 / 16;
    final ep = episode;
    final p = progress;
    final badge = badgeLabel ??
        (ep != null && ep > 0 ? 'EP ${ep.toString().padLeft(2, '0')}' : null);
    final paint = art;
    return Semantics(
      button: true,
      label: [
        title,
        if (badgeLabel != null) badgeLabel!.toLowerCase(),
        if (badgeLabel == null && ep != null && ep > 0) 'episode $ep',
        subtitle,
      ].join(', '),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          width: kResumeCardWidth,
          decoration: BoxDecoration(
            color: KiroTokens.surfaceContainer,
            borderRadius: KiroTokens.borderMd,
            border: Border.all(color: KiroTokens.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: artHeight,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const ColoredBox(color: KiroTokens.surfaceContainerHigh),
                    if (paint != null)
                      paint(context, inner)
                    else if (imageUrl.isNotEmpty)
                      Image(
                        image: ResizeImage.resizeIfNeeded(
                          context.cacheWidthFor(inner),
                          null,
                          CachedNetworkImageProvider(imageUrl),
                        ),
                        fit: BoxFit.cover,
                        alignment: const Alignment(0, -0.4),
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    // from-surface-container-lowest/90 via-transparent.
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          stops: [0, 0.5, 1],
                          colors: [
                            KiroTokens.surfaceContainerLowest90,
                            Color(0x000A0E14),
                            Color(0x000A0E14),
                          ],
                        ),
                      ),
                    ),
                    if (badge != null)
                      Positioned(
                        left: KiroTokens.gutterSm,
                        top: KiroTokens.gutterSm,
                        child: KiroTag(
                          label: badge,
                          accent: accentBadge,
                        ),
                      ),
                    Positioned(
                      right: KiroTokens.gutterSm,
                      bottom: KiroTokens.gutterMd,
                      child: _PlaySquare(icon: actionIcon),
                    ),
                    if (p != null)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 4,
                        child: ColoredBox(
                          key: const ValueKey('resume-progress'),
                          color: KiroTokens.surfaceContainerHighest,
                          child: FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: p,
                            child: const ColoredBox(
                                color: KiroTokens.primaryContainer),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(KiroTokens.gutterMd),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KiroText.titleMd,
                    ),
                    const SizedBox(height: KiroTokens.gutterXs),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KiroText.bodySm.copyWith(
                        color: KiroTokens.onSurfaceVariant,
                        fontFeatures: KiroText.tabular,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The 32 dp `primary-container` square with a filled play arrow.
class _PlaySquare extends StatelessWidget {
  const _PlaySquare({required this.icon});
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: KiroTokens.primaryContainer,
        borderRadius: KiroTokens.borderSm,
      ),
      child: SizedBox(
        width: 32,
        height: 32,
        child: Icon(icon, size: 18, color: KiroTokens.onPrimaryContainer),
      ),
    );
  }
}
