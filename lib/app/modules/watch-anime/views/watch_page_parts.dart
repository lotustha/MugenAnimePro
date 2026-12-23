import 'package:flutter/material.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/utils/server_choice.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/language_badge.dart';
import 'package:suraj_anime/widget/ui/meta_line.dart';
import 'package:suraj_anime/widget/ui/section_header.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// What is playing, under the player: the show title, then `S1 · E1` (plus
/// the episode title when it says more), the catalogue badge and [trailing]
/// (the ad-free countdown).
class NowPlayingBlock extends StatelessWidget {
  const NowPlayingBlock({
    super.key,
    required this.title,
    required this.line,
    this.language,
    this.trailing,
  });

  final String title;
  final String line;
  final CatalogueId? language;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: KiroText.headlineMd,
          ),
          const SizedBox(height: 4),
          LayoutBuilder(
            builder: (context, constraints) => Row(
              children: [
                // The meta line ellipsizes before the badge gives way.
                Expanded(
                  child: Row(
                    children: [
                      Flexible(child: MetaLine([line])),
                      if (language != null) ...[
                        if (line.trim().isNotEmpty) const SizedBox(width: 8),
                        LanguageBadge(language!),
                      ],
                    ],
                  ),
                ),
                // Capped, so at a large text scale the chip cannot push the
                // badge off the edge.
                if (trailing != null) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints:
                        BoxConstraints(maxWidth: constraints.maxWidth * 0.45),
                    child: trailing!,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One equal-width action under the player: a 24 px icon over a 12 px label,
/// 64 tall. [active] draws a thin brand ring around the icon carrying
/// [progress] (null = indeterminate).
class WatchActionTile extends StatelessWidget {
  const WatchActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.iconColor = KiroTokens.onSurface,
    this.progress,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color iconColor;
  final double? progress;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 64,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 32,
                height: 32,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (active)
                      SizedBox.expand(
                        child: CircularProgressIndicator(
                          value: progress,
                          strokeWidth: 2,
                          color: KiroTokens.primary,
                        ),
                      ),
                    Icon(icon, size: 24, color: iconColor),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: KiroTokens.bodyFont,
                    color: KiroTokens.onSurfaceVariant,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The server pills: one horizontal row, sub then dub then raw, each labelled
/// by [serverChipLabel]: `Sub HD-1`, and `Server 2 Hindi` for a label that
/// names its own audio. Selection is the caller's ([isSelected]).
class ServerPillRow extends StatelessWidget {
  const ServerPillRow({
    super.key,
    required this.sub,
    required this.dub,
    required this.raw,
    required this.isSelected,
    required this.onSelected,
  });

  final List<Server> sub;
  final List<Server> dub;
  final List<Server> raw;
  final bool Function(Server server) isSelected;
  final ValueChanged<Server> onSelected;

  Widget _pill(Server server, String prefix) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: KiroPill(
          filled: true,
          label: serverChipLabel(server, prefix),
          selected: isSelected(server),
          onTap: () => onSelected(server),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(left: 16, right: 8),
      child: Row(
        children: [
          for (final s in sub) _pill(s, 'Sub'),
          for (final s in dub) _pill(s, 'Dub'),
          for (final s in raw) _pill(s, 'Raw'),
        ],
      ),
    );
  }
}

/// One quiet line under the server pills: something true of this episode's
/// servers as a whole (`No Hindi audio for this episode right now`). Starts
/// where the first pill does, in the caption style of the hints around it.
class ServerRowNote extends StatelessWidget {
  const ServerRowNote({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // A pixel down: a 14 icon on the caption's 16 line.
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(Icons.info_outline_rounded,
                size: 14, color: KiroTokens.onSurfaceVariant),
          ),
          const SizedBox(width: 6),
          Expanded(child: Text(text, style: kKiroCaption)),
        ],
      ),
    );
  }
}

/// Sub or Dub, named: `Japanese SUB | English DUB`, a two-way switch over
/// the server row. Shown only when the episode has both; each side moves
/// the player to a server of that group (see `serverForAudio`).
class AudioSwitch extends StatelessWidget {
  const AudioSwitch({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  /// What is playing now; null (a raw server) lights neither side.
  final SubDubAudio? selected;
  final ValueChanged<SubDubAudio> onSelected;

  static ValueKey<String> keyOf(SubDubAudio a) => ValueKey('audio-${a.name}');

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: 'Audio language',
      child: Container(
        height: 44,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: KiroTokens.surfaceContainer,
          borderRadius: KiroTokens.borderSm,
          border: Border.all(color: KiroTokens.outlineVariant),
        ),
        child: Row(
          children: [
            for (final a in SubDubAudio.values)
              Expanded(child: _segment(a, a == selected)),
          ],
        ),
      ),
    );
  }

  Widget _segment(SubDubAudio a, bool on) {
    final fg = on ? KiroTokens.background : KiroTokens.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: on,
      label: '${a.label} audio, ${a.tag == 'SUB' ? 'subtitled' : 'dubbed'}',
      excludeSemantics: true,
      child: GestureDetector(
        key: keyOf(a),
        behavior: HitTestBehavior.opaque,
        onTap: on ? null : () => onSelected(a),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            color: on ? KiroTokens.onSurface : Colors.transparent,
            borderRadius: KiroTokens.borderXs,
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                on ? Icons.volume_up_rounded : Icons.volume_down_rounded,
                size: 16,
                color: fg,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(a.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KiroText.labelMd.copyWith(color: fg)),
              ),
              const SizedBox(width: 6),
              Text(a.tag,
                  style: KiroText.labelSm.copyWith(
                      color: fg.withValues(alpha: 0.75),
                      letterSpacing: 0.6)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The Filler and Auto skip switches, as filled pills (selected = off-white).
class ListTogglePills extends StatelessWidget {
  const ListTogglePills({
    super.key,
    required this.fillerOn,
    required this.autoSkipOn,
    required this.onToggleFiller,
    required this.onToggleAutoSkip,
  });

  final bool fillerOn;
  final bool autoSkipOn;
  final VoidCallback onToggleFiller;
  final VoidCallback onToggleAutoSkip;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        KiroPill(
          label: 'Filler',
          selected: fillerOn,
          filled: true,
          onTap: onToggleFiller,
        ),
        const SizedBox(width: 8),
        KiroPill(
          label: 'Auto skip',
          selected: autoSkipOn,
          filled: true,
          onTap: onToggleAutoSkip,
        ),
      ],
    );
  }
}

/// [toggles] (when given) on the left, `Prev E n` / `Next E n` on the right,
/// each button only when that episode exists. Scrolls sideways rather than
/// overflowing when everything does not fit.
class EpisodeNavRow extends StatelessWidget {
  const EpisodeNavRow({
    super.key,
    this.prev,
    this.next,
    required this.onEpisode,
    this.toggles,
  });

  final Episode? prev;
  final Episode? next;
  final ValueChanged<Episode> onEpisode;
  final Widget? toggles;

  @override
  Widget build(BuildContext context) {
    final prev = this.prev;
    final next = this.next;
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth.isFinite ? constraints.maxWidth : 0.0;
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: (width - 32).clamp(0.0, double.infinity),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (toggles != null)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: toggles!,
                )
              else
                const SizedBox.shrink(),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (prev != null)
                    KiroSecondaryButton(
                      compact: true,
                      expand: false,
                      icon: Icons.skip_previous_rounded,
                      iconSize: 18,
                      label: 'Prev E${prev.order}',
                      onPressed: () => onEpisode(prev),
                    ),
                  if (prev != null && next != null) const SizedBox(width: 8),
                  if (next != null)
                    KiroSecondaryButton(
                      compact: true,
                      expand: false,
                      icon: Icons.skip_next_rounded,
                      iconSize: 18,
                      label: 'Next E${next.order}',
                      onPressed: () => onEpisode(next),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    });
  }
}

/// `Episodes` with the count, the list/grid toggle and the sort pill.
class EpisodeListHeaderBar extends StatelessWidget {
  const EpisodeListHeaderBar({
    super.key,
    required this.count,
    required this.grid,
    required this.ascending,
    required this.onToggleGrid,
    required this.onToggleSort,
  });

  /// `9`, or `3 / 9` while a search narrows the list.
  final String count;
  final bool grid;
  final bool ascending;
  final VoidCallback onToggleGrid;
  final VoidCallback onToggleSort;

  static const _title = 'Episodes';

  /// The least of the row the controls get, whatever the title needs.
  static const double _controlsFloor = 0.4;

  /// Between the title and the count.
  static const double _gap = 8;

  /// The row's width minus the title's own width, held to at least
  /// [_controlsFloor] of the row.
  static double _controlsBudget(BuildContext context, double width) {
    if (!width.isFinite) return double.infinity;
    final title = TextPainter(
      text: TextSpan(text: _title, style: SectionHeader.titleStyleOf(context)),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final room = width - title.width.ceilToDouble() - _gap;
    title.dispose();
    return room.clamp(width * _controlsFloor, width);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 8),
      child: LayoutBuilder(
        builder: (context, constraints) => SectionHeader(
          title: _title,
          // The title is whole first: in the landscape rail (280 px) a
          // fixed 70% for the controls left it "Episod…". What is left goes
          // to the controls, which scale down together rather than overflow
          // (none of them can drop out, and a pill cannot wrap) -- but never
          // below [_controlsFloor] of the row, so large text cannot squeeze
          // them out of reach; then it is the title that gives.
          trailing: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: _controlsBudget(context, constraints.maxWidth),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    count,
                    maxLines: 1,
                    style: const TextStyle(
                      fontFamily: KiroTokens.bodyFont,
                      color: KiroTokens.onSurfaceVariant,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  // List or grid. A thousand-episode list is a minute of
                  // scrolling; a grid of numbers is a glance.
                  Semantics(
                    button: true,
                    label: grid ? 'Show as list' : 'Show as grid',
                    child: IconButton(
                      onPressed: onToggleGrid,
                      icon: Icon(
                        grid
                            ? Icons.view_list_rounded
                            : Icons.grid_view_rounded,
                        size: 20,
                        color: KiroTokens.onSurface,
                      ),
                    ),
                  ),
                  KiroPill(
                    filled: true,
                    label: ascending ? 'Oldest' : 'Newest',
                    trailing: Icons.arrow_drop_down_rounded,
                    onTap: onToggleSort,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One numbered cell in grid mode.
///
/// The grid exists for long-running series: a thousand-episode list is a minute
/// of scrolling where a grid of numbers is a glance. But a number alone is not
/// enough to choose from -- the state that decides whether tapping costs you an
/// ad has to survive the switch to grid, or the grid is only good for series you
/// have already paid for.
///
/// So it carries the SAME three states as before:
///
///   locked    faint closed padlock                -- tapping costs an unlock
///   unlocked  muted open padlock                  -- currently playing
///   watched   muted open padlock + tick, dimmed   -- already seen
///
/// "Unlocked" and "watched" are one condition in the grid (isWatched ||
/// playing), and they stay one condition here; the tick is what separates
/// seen from playing. VIP sees no padlock at all (the header says so once).
class EpisodeGridTile extends StatelessWidget {
  const EpisodeGridTile({
    super.key,
    required this.episode,
    required this.playing,
    required this.vip,
    required this.onTap,
  });

  final Episode episode;
  final bool playing;
  final bool vip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final watched = episode.isWatched;
    final unlocked = watched || playing;
    final numberColour = watched && !playing
        ? KiroTokens.onSurfaceVariant
        : KiroTokens.onSurface;

    return Semantics(
      button: true,
      selected: playing,
      label: 'Episode ${episode.order}, '
          '${vip ? (watched ? 'watched, VIP' : 'VIP') : unlocked ? (watched ? 'watched' : 'unlocked') : 'locked'}'
          '${episode.isFiller ? ', filler' : ''}',
      child: Material(
        color: playing
            ? KiroTokens.surfaceContainerHigh
            : KiroTokens.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: KiroTokens.borderSm,
          side: BorderSide(
              color: playing ? KiroTokens.primary : KiroTokens.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          highlightColor: KiroTokens.surfaceContainerHigh,
          splashColor: Colors.transparent,
          child: SizedBox.expand(
            child: Stack(
              children: [
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${episode.order ?? ''}',
                        maxLines: 1,
                        style: TextStyle(
                          fontFamily: KiroTokens.displayFont,
                          color: numberColour,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          fontFeatures: KiroText.tabular,
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!vip)
                            Icon(
                              unlocked
                                  ? Icons.lock_open_rounded
                                  : Icons.lock_rounded,
                              size: 11,
                              color: unlocked
                                  ? KiroTokens.onSurfaceVariant
                                  : KiroTokens.outline,
                            ),
                          if (watched && !playing) ...[
                            const SizedBox(width: 2),
                            const Icon(Icons.check_rounded,
                                size: 11, color: KiroTokens.onSurfaceVariant),
                          ],
                          if (episode.isFiller) ...[
                            const SizedBox(width: 3),
                            const Text(
                              'Filler',
                              maxLines: 1,
                              style: TextStyle(
                                fontFamily: KiroTokens.bodyFont,
                                color: AppColors.warning,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                if (playing)
                  const Positioned(
                    key: ValueKey('grid-playing-underline'),
                    left: 12,
                    right: 12,
                    bottom: 0,
                    height: 2,
                    child: ColoredBox(color: KiroTokens.primary),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
