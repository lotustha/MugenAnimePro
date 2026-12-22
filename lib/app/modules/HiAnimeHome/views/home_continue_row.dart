import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/sources/mixed_feed.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_row.dart';
import 'package:suraj_anime/app/modules/watch_anime_history/bindings/watch_anime_history_binding.dart';
import 'package:suraj_anime/app/modules/watch_anime_history/views/watch_anime_history_view.dart';
import 'package:suraj_anime/app/views/views/adult_lock_guard.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/ui/poster_card.dart';
import 'package:suraj_anime/widget/ui/section_header.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

const int _kMaxHistory = 15;

/// Test seam: where the in-progress card goes (the router otherwise).
@visibleForTesting
void Function(SmallAnimeDetail? short, Anime? main)? continueRowResumeOverride;

/// "Continue watching": the in-progress title first (progress bar, `E<n>`, a
/// clear button, tap resumes), then the watch history deduped by title. History
/// posters open the preview sheet. Renders nothing when both are empty.
class HomeContinueRow extends StatelessWidget {
  const HomeContinueRow({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = Get.find<GlobalSettingsProvider>();
    final storage = Get.find<LocalStorageService>();
    return Obx(() {
      final main = settings.globalMainAnime.value;
      final short = settings.globalShortAnimeDetail.value;
      final seen = <String>{
        if (main != null) main.title,
        if (main != null && short != null) short.title,
      };
      final history = <SmallAnimeDetail>[];
      for (final item in storage.myWatchedHistoryList) {
        if (history.length >= _kMaxHistory) break;
        if (seen.add(item.title)) history.add(item);
      }
      final hasProgress = main != null;
      if (!hasProgress && history.isEmpty) return const SizedBox.shrink();

      final size = homePosterSize(context);
      final pad = pageGutter(context);
      final count = history.length + (hasProgress ? 1 : 0);
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.only(left: pad, right: pad - 12),
              child: SectionHeader(
                title: 'Continue watching',
                onSeeAll: () => Get.to(
                  () => WatchAnimeHistoryView(),
                  binding: WatchAnimeHistoryBinding(),
                  arguments: ['Watched History', '/watched-history', false],
                ),
              ),
            ),
            SizedBox(
              height: size.height + kHomeCaptionHeight,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: pad),
                itemCount: count,
                itemBuilder: (context, i) {
                  final Widget card;
                  if (hasProgress && i == 0) {
                    card = _InProgressCard(
                      settings: settings,
                      width: size.width,
                      height: size.height,
                    );
                  } else {
                    final item = history[i - (hasProgress ? 1 : 0)];
                    card = HomePosterCard(
                      card: MixedCard(item),
                      showBadges: false,
                      width: size.width,
                      height: size.height,
                    );
                  }
                  return Padding(
                    padding: const EdgeInsets.only(right: kHomePosterGap),
                    child: card,
                  );
                },
              ),
            ),
          ],
        ),
      );
    });
  }
}

class _InProgressCard extends StatelessWidget {
  const _InProgressCard({
    required this.settings,
    required this.width,
    required this.height,
  });

  final GlobalSettingsProvider settings;
  final double width;
  final double height;

  /// Straight to the player with the title as it was stored, so the 18+
  /// lock is asked here first (see [adultGuard]).
  Future<void> _resume() async {
    final short = settings.globalShortAnimeDetail.value;
    var main = settings.globalMainAnime.value;
    if (short != null && main != null) {
      main = await adultGuard(
          path: short.detailUrl, anime: main, onUnlocked: _resume);
      if (main == null) return;
    }
    final override = continueRowResumeOverride;
    if (override != null) return override(short, main);
    Get.toNamed('/watch-anime', arguments: [short, main]);
  }

  // Its own Obx: ListView.builder builds items lazily, outside the row's Obx,
  // so the progress and episode would otherwise freeze at first paint.
  @override
  Widget build(BuildContext context) => Obx(() => _build(context));

  Widget _build(BuildContext context) {
    final main = settings.globalMainAnime.value;
    final short = settings.globalShortAnimeDetail.value;
    final order = settings.globalAnimeEpisode.value?.order;
    final progress = settings.globalProgressBar.value.clamp(0.0, 1.0);
    final imageUrl = (short?.imageUrl.isNotEmpty ?? false)
        ? short!.imageUrl
        : (main?.imageUrl ?? '');
    final title = main?.title ?? short?.title ?? '';
    final scale = width / 180;
    return SizedBox(
      width: width,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _resume,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: width,
              height: height,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const ColoredBox(color: AppColors.surface),
                    if (imageUrl.isNotEmpty)
                      Image(
                        image: posterImage(
                          imageUrl,
                          width: (400 * scale).round(),
                          height: (570 * scale).round(),
                        ),
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    if (order != null)
                      Positioned(
                        left: 6,
                        bottom: 6,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            // Scrims over the poster: black, not a surface.
                            color: Colors.black.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            child: Text(
                              'E$order',
                              style: const TextStyle(
                                fontFamily: 'Mulish',
                                color: AppColors.text,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      top: 0,
                      right: 0,
                      child: GestureDetector(
                        key: const ValueKey('continue-clear'),
                        behavior: HitTestBehavior.opaque,
                        onTap: settings.clearContinueWatching,
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.6),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.close_rounded,
                                color: AppColors.text, size: 18),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (progress > 0)
              Container(
                key: const ValueKey('continue-progress'),
                height: 3,
                margin: const EdgeInsets.only(top: 2),
                alignment: Alignment.centerLeft,
                color: AppColors.border,
                child: FractionallySizedBox(
                  widthFactor: progress,
                  child: const ColoredBox(
                    color: AppColors.brand,
                    child: SizedBox(height: 3),
                  ),
                ),
              )
            else
              const SizedBox(height: 5),
            const SizedBox(height: 3),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Mulish',
                color: AppColors.textMuted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
