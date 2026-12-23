import 'package:cached_network_image/cached_network_image.dart';
import 'package:calendar_timeline/calendar_timeline.dart';
import 'package:flutter/material.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/AnimeSchedulePage/views/persistentHeader.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../controllers/anime_schedule_page_controller.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';

class AnimeSchedulePageView extends GetView<AnimeSchedulePageController> {
  const AnimeSchedulePageView({super.key});

  @override
  Widget build(BuildContext context) {
    final AnimeSchedulePageController airingController =
        Get.put(AnimeSchedulePageController());

    return KiroPage(
      child: Scaffold(
        backgroundColor: KiroTokens.background,
        appBar: KiroPageAppBar(
          title: 'Airing',
          actions: [
            KiroPill(
              label: 'Today',
              leading: Icons.calendar_today_rounded,
              selected: false,
              onTap: airingController.resetSelectedDate,
            ),
            const SizedBox(width: KiroTokens.gutterXs),
          ],
        ),
        body: CustomScrollView(
          slivers: [
            SliverPersistentHeader(
              pinned: false,
              floating: true,
              delegate: PersistentHeader(
                widget: Container(
                  width: double.infinity,
                  height: 150,
                  padding: const EdgeInsets.only(
                      top: KiroTokens.gutterLg, bottom: KiroTokens.gutterSm),
                  // A surface with a hairline under it; the picked day is
                  // the off-white pill.
                  decoration: const BoxDecoration(
                    color: KiroTokens.surfaceContainerLow,
                    border: Border(
                        bottom: BorderSide(color: KiroTokens.outlineVariant)),
                  ),
                  child: CalendarTimeline(
                    showYears: false,
                    initialDate: airingController.selectedDate,
                    firstDate:
                        DateTime.now().subtract(const Duration(days: 10)),
                    lastDate: DateTime.now().add(const Duration(days: 30)),
                    onDateSelected: (date) {
                      airingController.selectedDate = date;
                      airingController.formatDate = date.millisecondsSinceEpoch;
                      airingController.getAiring(airingController.formatDate);
                    },
                    leftMargin: KiroTokens.pageMargin,
                    monthColor: KiroTokens.onSurfaceVariant,
                    dayColor: KiroTokens.onSurface,
                    // dayNameColor is the picked day's name, on the pill.
                    dayNameColor: KiroTokens.onPrimaryContainer,
                    activeDayColor: KiroTokens.onPrimaryContainer,
                    activeBackgroundDayColor: KiroTokens.primaryContainer,
                    locale: 'en',
                  ),
                ),
              ),
            ),
            Obx(() {
              if (airingController.isLoading.value) {
                return const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(KiroTokens.gutterXl),
                    child: KiroLoading(),
                  ),
                );
              }
              final list = airingController.newAiringModelList;
              if (list.isEmpty) {
                return const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.only(top: KiroTokens.gutterXl),
                    child: KiroEmptyState(
                      icon: Icons.event_busy_rounded,
                      title: 'Nothing airs this day',
                      body: 'Pick another day on the calendar.',
                    ),
                  ),
                );
              }
              return SliverPadding(
                padding: const EdgeInsets.fromLTRB(KiroTokens.pageMargin,
                    KiroTokens.gutterMd, KiroTokens.pageMargin, 32),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => Obx(() {
                      final item = airingController.newAiringModelList[index];
                      return _AiringRow(
                        image: item.image ?? '',
                        title: item.title ?? '',
                        episode: item.episode,
                        time: item.time,
                        onTap: () =>
                            airingController.getSmallAnimeDetails(item),
                      );
                    }),
                    childCount: list.length,
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}

/// One airing anime: a hairline poster, the title and when the episode
/// airs, in a list row.
class _AiringRow extends StatelessWidget {
  const _AiringRow({
    required this.image,
    required this.title,
    required this.episode,
    required this.time,
    required this.onTap,
  });

  final String image;
  final String title;
  final String? episode;
  final String? time;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final seconds = int.tryParse(time ?? '');
    final when = seconds == null
        ? null
        : timeago.format(
            DateTime.fromMillisecondsSinceEpoch(seconds * 1000).toLocal(),
            allowFromNow: true);
    return Semantics(
      button: true,
      label: [
        title,
        if (episode != null) 'Episode $episode',
        if (when != null) when
      ].join(', '),
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: KiroTokens.borderMd,
        highlightColor: KiroTokens.surfaceContainer,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: KiroTokens.gutterSm),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: KiroTokens.borderSm,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: KiroTokens.borderSm,
                    border: Border.all(color: KiroTokens.outlineVariant),
                  ),
                  child: CachedNetworkImage(
                    width: 72,
                    height: 104,
                    // Slot is 72x104 logical; cap the decode near 3x.
                    memCacheWidth: 216,
                    imageUrl: image,
                    fit: BoxFit.cover,
                    placeholder: (context, url) =>
                        const ColoredBox(color: KiroTokens.surfaceContainer),
                    errorWidget: (context, url, error) => const ColoredBox(
                      color: KiroTokens.surfaceContainer,
                      child: Icon(Icons.broken_image_outlined,
                          color: KiroTokens.outline),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: KiroTokens.gutterMd),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: KiroText.titleMd),
                    if (episode != null) ...[
                      const SizedBox(height: KiroTokens.gutterXs),
                      Text('Episode $episode',
                          style: KiroText.labelMd.copyWith(
                              color: KiroTokens.primary,
                              fontFeatures: KiroText.tabular)),
                    ],
                    if (when != null) ...[
                      const SizedBox(height: 2),
                      Text(when, style: kKiroRowSubtitle),
                    ],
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
