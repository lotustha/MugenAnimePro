import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/utils/episode_title.dart';
import 'package:suraj_anime/theme/app_color.dart';

import '../../../views/views/vip_badge.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/utils/ad_free_window.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// One episode row: number column, title, and the one state that matters
/// before a tap — a faint padlock when tapping costs an unlock.
///
/// Laid out to fit the list's fixed `kEpisodeRowHeight` extent.
class EpisodeCard extends StatelessWidget {
  const EpisodeCard({
    super.key,
    required this.episode,
    this.currentPlayingEpisode,
    this.loadVideoLink,
    this.toggleWatched,
    this.animeTitle = '',
  });

  final Rx<Episode> episode;
  final Episode? currentPlayingEpisode;
  final VoidCallback? loadVideoLink;
  final VoidCallback? toggleWatched;

  /// The show's title, stripped from episode titles that repeat it.
  final String animeTitle;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final ep = episode.value;
      final isCurrent = ep.id == currentPlayingEpisode?.id;
      // Inside an ad-free window every episode is open, so none of them may
      // show a padlock. Watched-state no longer implies unlocked: a rewarded
      // video buys 45 minutes across the whole catalogue rather than one
      // episode forever, and when the window lapses everything locks again.
      // Reading the Rx (not the getter) is what makes these repaint the
      // moment a window is granted or expires.
      final adFree = Get.isRegistered<AdsService>() &&
          adFreeWindowActive(
              Get.find<AdsService>().adFreeUntil.value, DateTime.now());
      // VIP paid the lock away, so never show them one (the header says
      // "VIP · all unlocked" once instead of a crown on every row).
      final isUnlocked = adFree || isCurrent || viewerIsVip();
      // The padlock wins over the watched tick: what a tap costs matters more
      // than having seen it.
      final Widget? trailing = !isUnlocked
          ? const Icon(Icons.lock_rounded, size: 18, color: KiroTokens.outline)
          : (ep.isWatched && !isCurrent)
              ? const Icon(Icons.check_rounded,
                  size: 18, color: KiroTokens.onSurfaceVariant)
              : null;

      final title = episodeDisplayTitle(ep, showTitle: animeTitle);
      final dimmed = ep.isWatched && !isCurrent;

      return Material(
        color: isCurrent ? kKiroPrimarySoft : Colors.transparent,
        child: InkWell(
          onTap: loadVideoLink,
          highlightColor: KiroTokens.surfaceContainerHigh,
          splashColor: Colors.transparent,
          child: Row(
            children: [
              if (isCurrent)
                const SizedBox(
                  width: 3,
                  child: ColoredBox(
                    key: ValueKey('episode-playing-bar'),
                    color: KiroTokens.primary,
                    child: SizedBox.expand(),
                  ),
                )
              else
                const SizedBox(width: 3),
              SizedBox(
                width: 53,
                child: Center(
                  child: Text(
                    '${ep.order ?? ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: KiroTokens.displayFont,
                      color: isCurrent
                          ? KiroTokens.onSurface
                          : KiroTokens.onSurfaceVariant,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      fontFeatures: KiroText.tabular,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KiroText.titleMd.copyWith(
                        color: dimmed
                            ? KiroTokens.onSurfaceVariant
                            : KiroTokens.onSurface,
                      ),
                    ),
                    if (isCurrent || ep.isFiller)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Row(
                          children: [
                            if (isCurrent)
                              Flexible(
                                child: Text('Playing',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: kKiroCaption.copyWith(
                                        color: KiroTokens.primary)),
                              ),
                            if (isCurrent && ep.isFiller)
                              const SizedBox(width: 8),
                            if (ep.isFiller)
                              Flexible(
                                child: Text('Filler',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: kKiroCaption.copyWith(
                                        color: AppColors.warning)),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(
                width: 48,
                child: trailing == null ? null : Center(child: trailing),
              ),
            ],
          ),
        ),
      );
    });
  }
}
