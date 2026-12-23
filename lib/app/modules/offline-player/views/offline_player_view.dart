import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/utils/close_own_route.dart';
import 'package:suraj_anime/app/data/offline/offline_episode_rows.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:video_player/video_player.dart';

import '../controllers/offline_player_controller.dart';
import 'offline_caption.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// The accent, here only for what plays or loads: the scrubber, the progress
/// rings and the mark on the episode that is playing.
const _accent = KiroTokens.primary;

// The controls are drawn over the video: their white, and the black scrims
// under them, are content and stay as they are. The episode drawer and the
// buttons are page chrome and read AppColors.
class OfflinePlayerView extends GetView<OfflinePlayerController> {
  const OfflinePlayerView({super.key});

  @override
  Widget build(BuildContext context) {
    final OfflinePlayerController controller = this.controller;
    final page = Scaffold(
      // Pure black behind the video.
      backgroundColor: Colors.black,
      body: Obx(() {
        final err = controller.error.value;
        if (err != null) return _ErrorPanel(message: err);
        if (!controller.ready.value) {
          return const Center(
            child: CircularProgressIndicator(color: _accent),
          );
        }
        final player = controller.player!;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: controller.toggleControls,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Fit-aware scaling: FittedBox handles every mode uniformly
              // (contain = letterboxed, cover = crop, fill = stretch,
              // fitWidth/fitHeight = fill one axis), clipped to the screen.
              Obx(() {
                final size = player.value.size;
                final w = size.width > 0 ? size.width : 16.0;
                final h = size.height > 0 ? size.height : 9.0;
                return ClipRect(
                  child: FittedBox(
                    fit: controller.fit.value,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(
                      width: w,
                      height: h,
                      child: VideoPlayer(player),
                    ),
                  ),
                );
              }),
              // Captions (only when the download has a subtitle track).
              Obx(() => OfflineCaptionLayer(
                    subtitlesOn: controller.subtitlesOn.value,
                    player: player,
                    background: offlineCaptionBackground(GetStorage()),
                    fit: controller.fit.value,
                    controlsVisible: controller.controlsVisible.value,
                  )),
              Obx(() => controller.upNext.value != null
                  ? const _UpNextCard()
                  : const SizedBox.shrink()),
              Obx(() => controller.controlsVisible.value
                  ? const _Controls()
                  : const SizedBox.shrink()),
              Obx(() => controller.showEpisodes.value
                  ? const _EpisodeDrawer()
                  : const SizedBox.shrink()),
            ],
          ),
        );
      }),
    );
    // The controller is handed this page's route from a child, so the page
    // itself is not rebuilt each time something opens over the player.
    return OwnRoute(onRoute: controller.attachRoute, child: page);
  }
}

class _Controls extends GetView<OfflinePlayerController> {
  const _Controls();

  String _fmt(Duration d) {
    final h = d.inHours;
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final item = controller.item;
    return Container(
      color: Colors.black45,
      child: SafeArea(
        child: Column(
          children: [
            Row(children: [
              IconButton(
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                onPressed: Get.back,
              ),
              Expanded(
                child: Text(
                  item == null
                      ? ''
                      : '${item.animeTitle}'
                          '${item.season != null && item.episodeNumber != null ? ' — S${item.season} E${item.episodeNumber}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontFamily: KiroTokens.bodyFont,
                      fontSize: 14,
                      fontWeight: FontWeight.w400,
                      color: Colors.white),
                ),
              ),
              // Aspect / fit mode.
              IconButton(
                tooltip: 'Screen fit',
                icon:
                    const Icon(Icons.aspect_ratio_rounded, color: Colors.white),
                onPressed: controller.cycleFit,
              ),
              // Captions — only when this download has a subtitle track.
              Obx(() => controller.hasSubtitles.value
                  ? IconButton(
                      tooltip: 'Subtitles',
                      icon: Icon(
                        controller.subtitlesOn.value
                            ? Icons.closed_caption
                            : Icons.closed_caption_off_outlined,
                        // On or off is the icon's shape, not the accent.
                        color: Colors.white,
                      ),
                      onPressed: controller.toggleSubtitles,
                    )
                  : const SizedBox.shrink()),
              // Auto-play next downloaded episode.
              Obx(() => IconButton(
                    tooltip: 'Auto-play next',
                    icon: Icon(
                      Icons.playlist_play_rounded,
                      // On is full white, off is dimmed: no accent.
                      color: controller.autoNext.value
                          ? Colors.white
                          : Colors.white54,
                    ),
                    onPressed: controller.toggleAutoNext,
                  )),
              // Episode drawer: every episode of this season, downloaded or
              // fetchable right here.
              IconButton(
                tooltip: 'Episodes',
                icon: const Icon(Icons.video_library_outlined,
                    color: Colors.white),
                onPressed: controller.toggleEpisodesPanel,
              ),
              const SizedBox(width: 4),
            ]),
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  iconSize: 36,
                  icon: const Icon(Icons.replay_10, color: Colors.white),
                  onPressed: () => controller.seekBy(-10),
                ),
                const SizedBox(width: 24),
                Obx(() => IconButton(
                      iconSize: 64,
                      icon: Icon(
                        controller.playing.value
                            ? Icons.pause_circle_filled
                            : Icons.play_circle_filled,
                        color: Colors.white,
                      ),
                      onPressed: controller.togglePlay,
                    )),
                const SizedBox(width: 24),
                IconButton(
                  iconSize: 36,
                  icon: const Icon(Icons.forward_10, color: Colors.white),
                  onPressed: () => controller.seekBy(10),
                ),
              ],
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Obx(() {
                final pos = controller.position.value;
                final dur = controller.duration.value;
                final fraction = dur.inMilliseconds == 0
                    ? 0.0
                    : (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0);
                return Row(children: [
                  Text(_fmt(pos),
                      style: const TextStyle(
                          fontFamily: KiroTokens.bodyFont,
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                          color: Colors.white70)),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2,
                        thumbShape:
                            const RoundSliderThumbShape(enabledThumbRadius: 6),
                      ),
                      child: Slider(
                        value: fraction,
                        activeColor: _accent,
                        inactiveColor: Colors.white24,
                        onChanged: controller.seekToFraction,
                      ),
                    ),
                  ),
                  Text(_fmt(dur),
                      style: const TextStyle(
                          fontFamily: KiroTokens.bodyFont,
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                          color: Colors.white70)),
                ]);
              }),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Up next" card shown when an episode ends and the next one is downloaded.
class _UpNextCard extends GetView<OfflinePlayerController> {
  const _UpNextCard();

  @override
  Widget build(BuildContext context) {
    final next = controller.upNext.value;
    if (next == null) return const SizedBox.shrink();
    final label = next.season != null && next.episodeNumber != null
        ? 'S${next.season} · E${next.episodeNumber}'
        : (next.episodeTitle.isNotEmpty ? next.episodeTitle : 'Next episode');
    return SafeArea(
      child: Align(
        alignment: Alignment.bottomRight,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Container(
            width: 300,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              // A scrim over the video, with white text on it.
              color: Colors.black.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: KiroTokens.outlineVariant),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('UP NEXT',
                    style: TextStyle(
                        fontFamily: KiroTokens.bodyFont,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.4,
                        color: KiroTokens.onSurfaceVariant)),
                const SizedBox(height: 4),
                Text(
                  '${next.animeTitle} · $label',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontFamily: KiroTokens.bodyFont,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.white),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: KiroTokens.primaryContainer,
                        foregroundColor: KiroTokens.onPrimaryContainer,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                      onPressed: controller.playNext,
                      icon: const Icon(Icons.play_arrow_rounded, size: 20),
                      label: const Text('Play now'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: controller.cancelUpNext,
                    child: const Text('Cancel',
                        style: TextStyle(color: Colors.white70)),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorPanel extends GetView<OfflinePlayerController> {
  final String message;
  const _ErrorPanel({required this.message});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // On the black video frame, as the controls are: white, dimmed.
            const Icon(Icons.broken_image_outlined,
                color: Colors.white54, size: 40),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontFamily: KiroTokens.bodyFont,
                      fontSize: 14,
                      fontWeight: FontWeight.w400,
                      color: Colors.white70)),
            ),
            const SizedBox(height: 16),
            Row(mainAxisSize: MainAxisSize.min, children: [
              TextButton(
                onPressed: Get.back,
                child: const Text('Close', style: kKiroDialogAction),
              ),
              const SizedBox(width: 12),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: KiroTokens.primaryContainer,
                  foregroundColor: KiroTokens.onPrimaryContainer,
                ),
                onPressed: controller.deleteAndClose,
                child: const Text('Delete download'),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

/// Right-side episode drawer: the whole season, downloaded or not.
///
/// Downloaded rows play in place; in-flight rows show live progress; absent
/// rows start the same gated download flow as the watch page and auto-play
/// when they finish. Scrim tap or the close button dismisses.
class _EpisodeDrawer extends GetView<OfflinePlayerController> {
  const _EpisodeDrawer();

  @override
  Widget build(BuildContext context) {
    final width = math.min(340.0, MediaQuery.sizeOf(context).width * 0.45);
    return Row(
      children: [
        // Scrim: closes the drawer without waking the player controls.
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: controller.toggleEpisodesPanel,
            child: const ColoredBox(color: Colors.black38),
          ),
        ),
        SizedBox(
          width: width,
          child: Material(
            // The page surface, a little see-through over the video.
            color: KiroTokens.surfaceContainer.withValues(alpha: 0.95),
            child: SafeArea(
              left: false,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 6, 6),
                    child: Row(
                      children: [
                        const Icon(Icons.video_library_outlined,
                            color: KiroTokens.onSurface, size: 18),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Episodes',
                            style: TextStyle(
                                fontFamily: KiroTokens.bodyFont,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: KiroTokens.onSurface),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          icon: const Icon(Icons.close,
                              color: KiroTokens.onSurfaceVariant, size: 20),
                          onPressed: controller.toggleEpisodesPanel,
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: KiroTokens.outlineVariant),
                  Obx(() {
                    final err = controller.episodesError.value;
                    if (err == null) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Text(err,
                          style: const TextStyle(
                              fontFamily: KiroTokens.bodyFont,
                              fontSize: 11,
                              fontWeight: FontWeight.w400,
                              color: KiroTokens.outline)),
                    );
                  }),
                  Expanded(
                    child: Obx(() {
                      if (controller.episodesLoading.value &&
                          controller.episodeRows.isEmpty) {
                        return const Center(
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: _accent),
                          ),
                        );
                      }
                      final rows = controller.episodeRows;
                      if (rows.isEmpty) {
                        return const Center(
                          child: Text('No episodes here yet.',
                              style: TextStyle(
                                  fontFamily: KiroTokens.bodyFont,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w400,
                                  color: KiroTokens.outline)),
                        );
                      }
                      return ListView.builder(
                        itemCount: rows.length,
                        itemBuilder: (context, i) {
                          final row = rows[i];
                          return _EpisodeRowTile(
                            key: ValueKey(row.episode.episodeLink ?? 'row-$i'),
                            row: row,
                          );
                        },
                      );
                    }),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _EpisodeRowTile extends GetView<OfflinePlayerController> {
  final OfflineEpisodeRow row;
  const _EpisodeRowTile({super.key, required this.row});

  @override
  Widget build(BuildContext context) {
    final d = row.download;
    final isCurrent = d != null && d.key == controller.downloadKey;
    final n = row.episode.order;
    final title = (row.episode.title ?? '').trim();
    return InkWell(
      onTap: () => controller.onEpisodeRowTap(row),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                [
                  if (n != null) 'E$n',
                  if (title.isNotEmpty) title,
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                // The playing row is bold and carries the accent mark at its
                // end; its title stays the text colour.
                style: TextStyle(
                    fontFamily: KiroTokens.bodyFont,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: KiroTokens.onSurface),
              ),
            ),
            const SizedBox(width: 10),
            _trailing(d, isCurrent),
          ],
        ),
      ),
    );
  }

  Widget _trailing(DownloadItem? d, bool isCurrent) {
    // Preparing (gate/servers/probe) shows on the row that started it.
    return Obx(() {
      final link = row.episode.episodeLink;
      if (link != null &&
          controller.preparingEpisodeKey.value ==
              downloadKeyFromEpisodeLink(link)) {
        return const SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2, color: _accent),
        );
      }
      switch (d?.status) {
        case DownloadStatus.done:
          return Icon(
            isCurrent ? Icons.equalizer_rounded : Icons.play_arrow_rounded,
            color: isCurrent ? _accent : KiroTokens.onSurfaceVariant,
            size: 20,
          );
        case DownloadStatus.queued:
        case DownloadStatus.fetching:
        case DownloadStatus.downloading:
          final p = controller.downloadProgress[d!.key] ?? 0.0;
          return SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              value: p > 0 ? p : null,
              color: _accent,
              backgroundColor: KiroTokens.outlineVariant,
            ),
          );
        case DownloadStatus.paused:
        case DownloadStatus.failed:
          return const Icon(Icons.refresh_rounded,
              color: AppColors.warning, size: 20);
        case null:
          return const Icon(Icons.download_rounded,
              color: KiroTokens.onSurfaceVariant, size: 20);
      }
    });
  }
}
