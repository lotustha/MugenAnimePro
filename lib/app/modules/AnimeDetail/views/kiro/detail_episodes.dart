import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/controllers/anime_detail_controller.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/views/kiro/detail_overview.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/utils/episode_title.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';

/// "Ep 1 · Homecoming", or "Ep 1" when the episode has no title of its own.
String detailEpisodeTitle(Episode ep, {required String showTitle}) {
  final order = ep.order;
  final title = episodeDisplayTitle(ep, showTitle: showTitle);
  final plain = order == null ? 'Episode' : 'Episode $order';
  if (order == null) return title;
  return title == plain ? 'Ep $order' : 'Ep $order · $title';
}

/// "23m · Hindi / Sub · Filler · Watched": the row's second line.
String detailEpisodeLine(
  Episode ep, {
  required String duration,
  required String languages,
  required bool watched,
}) =>
    [
      duration.trim(),
      languages,
      if (ep.isFiller) 'Filler',
      if (watched) 'Watched',
    ].where((p) => p.isNotEmpty).join(' · ');

/// The season header: "Season 1 · Kazekage Rescue" at title-md in the
/// headline face, the episode count at the right ("32 EPS"). With more than
/// one season the name opens the season picker.
class KiroSeasonHeader extends StatelessWidget {
  const KiroSeasonHeader({
    super.key,
    required this.heading,
    required this.count,
    this.onPick,
  });

  final String heading;
  final int? count;
  final VoidCallback? onPick;

  static const pickKey = ValueKey('detail-season-header');

  @override
  Widget build(BuildContext context) {
    final title = Text(
      heading,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: KiroText.sectionTitle.copyWith(fontSize: 15, height: 20 / 15),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          Expanded(
            child: onPick == null
                ? Semantics(header: true, child: title)
                : Semantics(
                    button: true,
                    label: '$heading, change season',
                    excludeSemantics: true,
                    child: GestureDetector(
                      key: pickKey,
                      behavior: HitTestBehavior.opaque,
                      onTap: onPick,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Row(
                          children: [
                            Flexible(child: title),
                            const SizedBox(width: KiroTokens.gutterXs),
                            const Icon(Icons.expand_more,
                                size: 18, color: KiroTokens.onSurfaceVariant),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
          if (count != null) ...[
            const SizedBox(width: KiroTokens.gutterSm),
            Text(
              '$count EPS',
              style: KiroText.labelSm.copyWith(
                  color: KiroTokens.tertiary, fontFeatures: KiroText.tabular),
            ),
          ],
        ],
      ),
    );
  }
}

/// The season picker: a Kiro sheet of the title's seasons.
Future<void> showKiroSeasonPicker(
  BuildContext context, {
  required List<Season> seasons,
  required Season? selected,
  required ValueChanged<Season> onPick,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: KiroTokens.surfaceContainerLow,
    barrierColor: Colors.black.withValues(alpha: 0.65),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      side: BorderSide(color: KiroTokens.outlineVariant),
    ),
    builder: (context) => SafeArea(
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: KiroDetailHeading('Seasons'),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                itemCount: seasons.length,
                itemBuilder: (context, i) {
                  final s = seasons[i];
                  final on = identical(s, selected);
                  return Semantics(
                    button: true,
                    selected: on,
                    child: InkWell(
                      onTap: () {
                        Navigator.of(context).pop();
                        onPick(s);
                      },
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                detailSeasonHeading(s, i),
                                style: KiroText.bodyMd.copyWith(
                                  color: on
                                      ? KiroTokens.primary
                                      : KiroTokens.onSurface,
                                ),
                              ),
                            ),
                            if (on)
                              const Icon(Icons.check,
                                  size: 20, color: KiroTokens.primary),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Jump to an episode by number, sort, and (when the season has any)
/// fillers on or off: the watch page's list controls, in the mock's language.
class KiroEpisodeTools extends StatefulWidget {
  const KiroEpisodeTools({
    super.key,
    required this.query,
    required this.onQuery,
    required this.ascending,
    required this.onToggleSort,
    required this.showFillerToggle,
    required this.fillerOn,
    required this.onToggleFiller,
  });

  final String query;
  final ValueChanged<String> onQuery;
  final bool ascending;
  final VoidCallback onToggleSort;
  final bool showFillerToggle;
  final bool fillerOn;
  final VoidCallback onToggleFiller;

  static const fieldKey = ValueKey('detail-episode-jump');
  static const sortKey = ValueKey('detail-episode-sort');
  static const fillerKey = ValueKey('detail-episode-filler');

  @override
  State<KiroEpisodeTools> createState() => _KiroEpisodeToolsState();
}

class _KiroEpisodeToolsState extends State<KiroEpisodeTools> {
  late final _text = TextEditingController(text: widget.query);

  @override
  void didUpdateWidget(KiroEpisodeTools old) {
    super.didUpdateWidget(old);
    // Cleared by a season switch.
    if (widget.query != _text.text) _text.text = widget.query;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Widget _square({
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool? toggled,
    bool on = false,
  }) {
    return Semantics(
      button: true,
      toggled: toggled,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Material(
          key: key,
          color: on
              ? KiroTokens.secondaryContainer
              : KiroTokens.surfaceContainerHigh,
          shape: const RoundedRectangleBorder(
            borderRadius: KiroTokens.borderSm,
            side: BorderSide(color: KiroTokens.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Icon(icon, size: 20, color: KiroTokens.onSurface),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding:
                const EdgeInsets.symmetric(horizontal: KiroTokens.gutterMd),
            decoration: BoxDecoration(
              color: KiroTokens.surfaceContainer,
              borderRadius: KiroTokens.borderSm,
              border: Border.all(color: KiroTokens.outlineVariant),
            ),
            child: Row(
              children: [
                const Icon(Icons.search,
                    size: 18, color: KiroTokens.onSurfaceVariant),
                const SizedBox(width: KiroTokens.gutterSm),
                Expanded(
                  child: TextField(
                    key: KiroEpisodeTools.fieldKey,
                    controller: _text,
                    onChanged: widget.onQuery,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: KiroText.bodyMd,
                    cursorColor: KiroTokens.primary,
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: 'Jump to episode',
                      hintStyle: KiroText.bodyMd
                          .copyWith(color: KiroTokens.onSurfaceVariant),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: KiroTokens.gutterSm),
        _square(
          key: KiroEpisodeTools.sortKey,
          icon: widget.ascending ? Icons.arrow_upward : Icons.arrow_downward,
          label: widget.ascending
              ? 'Sorted first to last, sort last to first'
              : 'Sorted last to first, sort first to last',
          onTap: widget.onToggleSort,
        ),
        if (widget.showFillerToggle) ...[
          const SizedBox(width: KiroTokens.gutterSm),
          _square(
            key: KiroEpisodeTools.fillerKey,
            icon: widget.fillerOn ? Icons.filter_alt_off : Icons.filter_alt,
            label: 'Show filler episodes',
            toggled: widget.fillerOn,
            on: !widget.fillerOn,
            onTap: widget.onToggleFiller,
          ),
        ],
      ],
    );
  }
}

/// What the row's download icon shows for an episode's download state.
({IconData icon, Color color, String label}) detailDownloadLook(
    DownloadItem? item, String episodeLabel) {
  switch (item?.status) {
    case null:
      return (
        icon: Icons.download,
        color: KiroTokens.onSurfaceVariant,
        label: 'Download $episodeLabel',
      );
    case DownloadStatus.done:
      return (
        icon: Icons.download_done,
        color: KiroTokens.tertiary,
        label: '$episodeLabel downloaded, open Downloads',
      );
    case DownloadStatus.queued:
    case DownloadStatus.fetching:
    case DownloadStatus.downloading:
      return (
        icon: Icons.downloading,
        color: KiroTokens.tertiary,
        label: '$episodeLabel downloading, open Downloads',
      );
    case DownloadStatus.paused:
      return (
        icon: Icons.pause_circle_outline,
        color: KiroTokens.tertiary,
        label: '$episodeLabel download paused, resume',
      );
    case DownloadStatus.failed:
      return (
        icon: Icons.error_outline,
        color: KiroTokens.error,
        label: '$episodeLabel download failed, try again',
      );
  }
}

/// One episode as a card: the play square (`primary-container` for the
/// episode Play would start, a padlock while episodes are locked), the
/// title, the "23m · Hindi" line, and the download icon at the right with
/// a hit area of its own.
class KiroEpisodeRow extends StatelessWidget {
  const KiroEpisodeRow({
    super.key,
    required this.title,
    required this.line,
    required this.current,
    required this.locked,
    required this.watched,
    required this.download,
    required this.onPlay,
    required this.onDownload,
  });

  final String title;
  final String line;
  final bool current;
  final bool locked;
  final bool watched;
  final DownloadItem? download;
  final VoidCallback onPlay;
  final VoidCallback onDownload;

  static ValueKey<String> downloadKeyOf(String title) =>
      ValueKey('detail-episode-download:$title');

  @override
  Widget build(BuildContext context) {
    final look = detailDownloadLook(download, title);
    return Stack(
      children: [
        Semantics(
          button: true,
          label: [
            title,
            line,
            if (locked) 'locked, unlock to play',
            if (current) 'up next',
          ].join(', '),
          excludeSemantics: true,
          child: Material(
            color: KiroTokens.surfaceContainer,
            shape: const RoundedRectangleBorder(
              borderRadius: KiroTokens.borderMd,
              side: BorderSide(color: KiroTokens.outlineVariant),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPlay,
              highlightColor: KiroTokens.surfaceContainerHigh,
              splashColor: Colors.transparent,
              child: Padding(
                padding: const EdgeInsets.all(KiroTokens.gutterMd),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: current
                            ? KiroTokens.primaryContainer
                            : KiroTokens.surfaceContainerHigh,
                        borderRadius: KiroTokens.borderSm,
                        border: current
                            ? null
                            : Border.all(color: KiroTokens.outlineVariant),
                      ),
                      child: Icon(
                        locked ? Icons.lock : Icons.play_arrow,
                        size: 18,
                        color: current
                            ? KiroTokens.onPrimaryContainer
                            : KiroTokens.onSurface,
                      ),
                    ),
                    const SizedBox(width: KiroTokens.gutterMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: KiroText.titleMd.copyWith(
                              color: watched && !current
                                  ? KiroTokens.onSurfaceVariant
                                  : KiroTokens.onSurface,
                              fontFeatures: KiroText.tabular,
                            ),
                          ),
                          if (line.isNotEmpty)
                            Text(
                              line,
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
                    const SizedBox(width: KiroTokens.gutterMd),
                    // Room for the download icon, drawn by its own hit box.
                    const SizedBox(width: 20),
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 0,
          bottom: 0,
          right: 0,
          width: 20 + KiroTokens.gutterMd * 2 + 8,
          child: Semantics(
            button: true,
            label: look.label,
            excludeSemantics: true,
            child: GestureDetector(
              key: downloadKeyOf(title),
              behavior: HitTestBehavior.opaque,
              onTap: onDownload,
              child: Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(right: KiroTokens.gutterMd),
                  child: Icon(look.icon, size: 20, color: look.color),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// An episode row while the season loads.
class KiroEpisodeRowSkeleton extends StatelessWidget {
  const KiroEpisodeRowSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const KiroDetailCard(
      child: Row(
        children: [
          KiroSkeleton(width: 32, height: 32, border: false),
          SizedBox(width: KiroTokens.gutterMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                KiroTextSkeleton(lineHeight: 20, widthFactor: 0.6),
                KiroTextSkeleton(lineHeight: 16, widthFactor: 0.35),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
