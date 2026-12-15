import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/rating_service.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/mixed_feed.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/controllers/hi_anime_home_controller.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/controllers/title_facts.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_billboard.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_play.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_trending.dart'
    show trendingBadge;
import 'package:suraj_anime/app/views/views/rating_controls.dart'
    show ratingTargetId;
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/ui/meta_line.dart';
import 'package:suraj_anime/widget/ui/poster_card.dart';

/// Widest the sheet gets: the mock's `max-w-md`, centred on a wide screen.
const double kPreviewMaxWidth = 448;

/// Quick preview for a tapped poster, as the "Kiro" mock draws it: the
/// poster beside the language tag, rating, title, meta and two lines of
/// synopsis, then Play and My List, then "More info".
///
/// What the card gave is there at once; the synopsis and genre come from
/// the home's title facts (asked for here, a skeleton until they land) and
/// the rating from its own request, so the sheet never waits on the network.
Future<void> showHomePreview(MixedCard card) {
  return Get.bottomSheet<void>(
    HomePreviewSheet(card: card),
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.65),
    isScrollControlled: true,
    enableDrag: true,
  );
}

void _go(SmallAnimeDetail item) {
  Get.back<void>();
  openAnimeDetail(item);
}

/// "TV · 25 eps · Action": type, episode count and the first genre.
String previewMeta(SmallAnimeDetail item, TitleFacts? facts) {
  final type = capitaliseType(
      (item.type?.trim().isNotEmpty ?? false) ? item.type! : facts?.type ?? '');
  var eps = item.episodeCount ?? item.subCount;
  if (eps <= 0) eps = facts?.latestEpisode ?? 0;
  return [
    if (type.isNotEmpty) type,
    if (eps > 0) eps == 1 ? '1 ep' : '$eps eps',
    if (facts?.firstGenre != null) facts!.firstGenre!,
  ].join(' · ');
}

class HomePreviewSheet extends StatefulWidget {
  const HomePreviewSheet({super.key, required this.card});
  final MixedCard card;

  static const surfaceKey = ValueKey('preview-surface');
  static const closeKey = ValueKey('preview-close');
  static const posterKey = ValueKey('preview-poster');
  static const moreInfoKey = ValueKey('preview-more-info');

  @override
  State<HomePreviewSheet> createState() => _HomePreviewSheetState();
}

class _HomePreviewSheetState extends State<HomePreviewSheet> {
  RatingSummary? _rating;

  TitleFactsCache? get _facts => Get.isRegistered<HiAnimeHomeController>()
      ? Get.find<HiAnimeHomeController>().facts
      : null;

  @override
  void initState() {
    super.initState();
    _facts?.want(widget.card.primary);
    _loadRating();
  }

  Future<void> _loadRating() async {
    final id = ratingTargetId(widget.card.primary.detailUrl);
    if (id.isEmpty || !Get.isRegistered<RatingService>()) return;
    try {
      final r = await Get.find<RatingService>()
          .summaryFor(targetType: 'anime', targetId: id);
      if (mounted) setState(() => _rating = r);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final item = card.primary;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: kPreviewMaxWidth),
        child: Semantics(
          scopesRoute: true,
          namesRoute: true,
          explicitChildNodes: true,
          label: item.title,
          child: DecoratedBox(
            key: HomePreviewSheet.surfaceKey,
            decoration: const BoxDecoration(
              color: KiroTokens.surfaceContainerLow,
              borderRadius: BorderRadius.vertical(
                  top: Radius.circular(KiroTokens.radiusLg)),
              border: Border(
                top: BorderSide(color: KiroTokens.outlineVariant),
                left: BorderSide(color: KiroTokens.outlineVariant),
                right: BorderSide(color: KiroTokens.outlineVariant),
              ),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.9),
              child: SingleChildScrollView(
                child: Stack(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                          KiroTokens.pageMargin,
                          KiroTokens.gutterSm,
                          KiroTokens.pageMargin,
                          KiroTokens.gutterXl + bottom),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Drag handle (py-4 around a 4 high pill).
                          const SizedBox(
                            height: 12,
                            child: Center(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: KiroTokens.outlineVariant,
                                  borderRadius: BorderRadius.all(
                                      Radius.circular(KiroTokens.radiusFull)),
                                ),
                                child: SizedBox(width: 40, height: 4),
                              ),
                            ),
                          ),
                          const SizedBox(height: KiroTokens.gutterLg),
                          _info(context, item),
                          const SizedBox(height: KiroTokens.gutterLg),
                          if (card.isDual) _dualActions() else _singleActions(),
                          const SizedBox(height: KiroTokens.gutterLg),
                          _moreInfo(item),
                        ],
                      ),
                    ),
                    // The mock's 32 dp close button at the top right, over
                    // the handle row, in a 44 dp hit box.
                    Positioned(
                      top: KiroTokens.gutterSm - 6,
                      right: KiroTokens.pageMargin - 6,
                      child: _CloseButton(onTap: () => Get.back<void>()),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _info(BuildContext context, SmallAnimeDetail item) {
    final facts = _facts;
    return LayoutBuilder(builder: (context, c) {
      final col = (c.maxWidth - 11 * KiroTokens.gutterMd) / 12;
      final posterWidth = 4 * col + 3 * KiroTokens.gutterMd;
      final infoWidth = 8 * col + 7 * KiroTokens.gutterMd;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            key: HomePreviewSheet.posterKey,
            width: posterWidth,
            height: posterWidth * 4 / 3,
            child: Container(
              decoration: BoxDecoration(
                color: KiroTokens.surfaceContainer,
                borderRadius: KiroTokens.borderSm,
                border: Border.all(color: KiroTokens.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: item.imageUrl.isEmpty
                  ? null
                  : Semantics(
                      image: true,
                      label: '${item.title} poster',
                      child: Image(
                        image:
                            posterImage(item.imageUrl, width: 300, height: 430),
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: KiroTokens.gutterMd),
          SizedBox(
            width: infoWidth,
            child: facts == null
                ? _infoColumn(item, null, pending: false)
                : Obx(() => _infoColumn(item, facts[item.detailUrl],
                    pending: facts.pending(item.detailUrl))),
          ),
        ],
      );
    });
  }

  Widget _infoColumn(SmallAnimeDetail item, TitleFacts? facts,
      {required bool pending}) {
    final card = widget.card;
    final items = [card.primary, if (card.other != null) card.other!];
    final rating = _rating;
    final showRating = rating != null && shouldShowAverage(rating.count);
    final meta = previewMeta(item, facts);
    final synopsis = facts?.synopsis ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Clear of the close button's hit box at the right.
        Padding(
          padding: const EdgeInsets.only(right: 32),
          child: Wrap(
            spacing: KiroTokens.gutterSm,
            runSpacing: KiroTokens.gutterXs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final i in items)
                KiroTag(
                  label: trendingBadge(i),
                  accent: trendingBadge(i) != 'SUB',
                  fill: KiroTokens.surfaceContainerHigh,
                ),
              if (showRating)
                Semantics(
                  label: 'Rated ${rating.average.toStringAsFixed(1)} out of 5',
                  excludeSemantics: true,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.star,
                          size: 14, color: KiroTokens.tertiary),
                      const SizedBox(width: 4),
                      Text(
                        rating.average.toStringAsFixed(1),
                        style: KiroText.labelSm
                            .copyWith(fontFeatures: KiroText.tabular),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: KiroTokens.gutterXs),
        Semantics(
          header: true,
          child: Text(
            item.title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: KiroText.headlineMd,
          ),
        ),
        if (meta.isNotEmpty) ...[
          const SizedBox(height: KiroTokens.gutterXs),
          Text(
            meta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: KiroText.labelSm.copyWith(
              color: KiroTokens.onSurfaceVariant,
              fontFeatures: KiroText.tabular,
            ),
          ),
        ],
        if (synopsis.isNotEmpty) ...[
          const SizedBox(height: KiroTokens.gutterXs),
          Text(
            synopsis,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: KiroText.bodySm.copyWith(color: KiroTokens.onSurfaceVariant),
          ),
        ] else if (pending) ...[
          const SizedBox(height: KiroTokens.gutterXs),
          const Column(
            key: ValueKey('preview-synopsis-skeleton'),
            mainAxisSize: MainAxisSize.min,
            children: [
              KiroTextSkeleton(lineHeight: 16),
              KiroTextSkeleton(lineHeight: 16, widthFactor: 0.6),
            ],
          ),
        ],
      ],
    );
  }

  /// Play (Continue once it is in the history) and My List, equal halves.
  Widget _singleActions() {
    return Row(
      children: [
        Expanded(child: _PlayButton(item: widget.card.primary)),
        const SizedBox(width: KiroTokens.gutterSm),
        Expanded(child: _MyListButton(item: widget.card.primary)),
      ],
    );
  }

  /// A title in both catalogues: a Play for each ("Play in Sub/Dub", "Play
  /// in Hindi"), side by side when both labels fit and stacked when not,
  /// then My List.
  Widget _dualActions() {
    final card = widget.card;
    final items = [card.primary, card.other!];
    final sub = items.firstWhere(
        (i) => catalogueOfItem(i) == CatalogueId.anikoto,
        orElse: () => card.primary);
    final hindi = items.firstWhere(
        (i) => catalogueOfItem(i) == CatalogueId.hindi,
        orElse: () => card.other!);
    final subPlay = _PlayButton(item: sub, suffix: ' in Sub/Dub');
    final hindiPlay = _PlayButton(item: hindi, suffix: ' in Hindi');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Watch in',
            style:
                KiroText.labelSm.copyWith(color: KiroTokens.onSurfaceVariant)),
        const SizedBox(height: KiroTokens.gutterXs),
        LayoutBuilder(builder: (context, c) {
          final half = (c.maxWidth - KiroTokens.gutterSm) / 2;
          final scaler = MediaQuery.textScalerOf(context);
          double widthOf(String label) {
            final p = TextPainter(
              text: TextSpan(text: label, style: KiroText.labelLg),
              textDirection: TextDirection.ltr,
              textScaler: scaler,
              maxLines: 1,
            )..layout();
            final w = p.width;
            p.dispose();
            return w + 20 + KiroTokens.gutterSm + 2 * KiroTokens.gutterLg;
          }

          final need = math.max(
            widthOf(playLabel(sub, suffix: ' in Sub/Dub')),
            widthOf(playLabel(hindi, suffix: ' in Hindi')),
          );
          if (need <= half) {
            return Row(children: [
              Expanded(child: subPlay),
              const SizedBox(width: KiroTokens.gutterSm),
              Expanded(child: hindiPlay),
            ]);
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              subPlay,
              const SizedBox(height: KiroTokens.gutterSm),
              hindiPlay,
            ],
          );
        }),
        const SizedBox(height: KiroTokens.gutterSm),
        _MyListButton(item: card.primary),
      ],
    );
  }

  /// "More info": a hairline above, the info icon, the label and a chevron.
  Widget _moreInfo(SmallAnimeDetail item) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: KiroTokens.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: KiroTokens.gutterMd),
        child: Semantics(
          button: true,
          label: 'More info',
          excludeSemantics: true,
          child: InkWell(
            key: HomePreviewSheet.moreInfoKey,
            onTap: () => _go(item),
            borderRadius: KiroTokens.borderXs,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: const Row(
                children: [
                  Icon(Icons.info_outline,
                      size: 20, color: KiroTokens.onSurfaceVariant),
                  SizedBox(width: KiroTokens.gutterSm),
                  Expanded(
                    child: Text('More info', style: KiroText.titleMd),
                  ),
                  Icon(Icons.chevron_right,
                      size: 20, color: KiroTokens.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Close preview',
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: 'Close preview',
        excludeSemantics: true,
        child: GestureDetector(
          key: HomePreviewSheet.closeKey,
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: Material(
                color: Colors.transparent,
                shape: const RoundedRectangleBorder(
                    borderRadius: KiroTokens.borderSm),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onTap,
                  highlightColor: KiroTokens.surfaceContainerHigh,
                  splashColor: Colors.transparent,
                  child: const SizedBox(
                    width: 32,
                    height: 32,
                    child: Icon(Icons.close,
                        size: 20, color: KiroTokens.onSurfaceVariant),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The sheet's Play: closes the sheet and opens the watch page directly,
/// resuming as before ([openWatchDirect]); "Continue" once it is in the
/// history.
class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.item, this.suffix = ''});
  final SmallAnimeDetail item;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (Get.isRegistered<LocalStorageService>()) {
        Get.find<LocalStorageService>().myWatchedHistoryList.length;
      }
      return KiroButton(
        large: true,
        expand: true,
        sheetSpacing: true,
        label: playLabel(item, suffix: suffix),
        icon: Icons.play_arrow,
        onPressed: () {
          Get.back<void>();
          openWatchDirect(item);
        },
      );
    });
  }
}

/// "My List" with a plus, "In My List" with a tick once saved.
class _MyListButton extends StatelessWidget {
  const _MyListButton({required this.item});
  final SmallAnimeDetail item;

  @override
  Widget build(BuildContext context) {
    final storage = Get.find<LocalStorageService>();
    return Obx(() {
      // Read the list so the button follows changes made elsewhere.
      storage.myAnimeList.length;
      final saved = storage.isAnimeInMyList(item);
      return KiroButton(
        primary: false,
        large: true,
        expand: true,
        sheetSpacing: true,
        label: saved ? 'In My List' : 'My List',
        icon: saved ? Icons.check : Icons.add,
        semanticLabel: saved
            ? 'Remove ${item.title} from My List'
            : 'Add ${item.title} to My List',
        onPressed: () => storage.toggleFavorite(item),
      );
    });
  }
}
