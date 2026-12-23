import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_list_controller.dart';
import 'package:suraj_anime/app/modules/watch-party/views/join_by_code_sheet.dart';
import 'package:suraj_anime/app/modules/watch-party/views/watch_party_navigation.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/app/utils/watch_party_rules.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// The LIVE ring, its episode tag and the joining spinner: indicators, which
/// is the accent's job. Never a fill.
const _accent = AppColors.brand;

/// Circle diameter; the tile adds the ring, the label and the member chip.
const _circle = 66.0;
const _tileWidth = 78.0;
const _rowHeight = 108.0;

/// Room above a circle, and between a circle and its label.
const _circleGap = 6.0;

/// The circles' labels: 11 px on a 14 px line.
const _labelSize = 11.0;
const _labelLine = 14.0;

/// Where the strip starts on a phone: a circle sits 6 in from the edge of
/// its tile, so the first one is 18 from the screen's.
const _stripInset = 12.0;

const _title = 'Watch parties';
const _subtitle = 'Watch an episode live with friends';
const _emptyText = 'No live parties right now — start one from any episode';
const _joinLabel = 'Join with a code';
const _joinSemantics = 'Join a watch party with a code';
const _browseLabel = 'Browse parties';
const _browseSemantics = 'Browse live watch parties';

void _openList() => Get.toNamed(Routes.WATCH_PARTIES);

/// Home "Watch parties" section: public, joinable live-viewing rooms as a
/// stories-style strip of circles, under a heading like every other home row.
///
/// Absent entirely — [SizedBox.shrink] — when the feature is off
/// (`ServerConfig.watchPartyEnabled`), same as every other watch-party entry
/// point, and while the very first fetch is in flight (later refreshes keep
/// it on screen).
///
/// When on: the heading "Watch parties", a one-line subtitle saying what a
/// party is, and "See all" opening the searchable list (where private rooms
/// are shown too). With parties live, the strip is every live public party
/// as a poster-in-a-ring circle with its viewer count, most viewers first,
/// then a "Join with a code" circle. With none live, one slim card says so
/// and offers "Join with a code" and "Browse parties" instead of a lone
/// circle. Hosting lives on the watch page — "Start a watch party" under the
/// episode — not here.
class HomePartyShelf extends StatelessWidget {
  const HomePartyShelf({super.key});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<WatchPartyListController>()) {
      return const SizedBox.shrink();
    }
    final controller = Get.find<WatchPartyListController>();

    return Obx(() {
      // Rx values must be read before any early return -- an Obx builder
      // that returns without touching an observable (the flag-off path)
      // registers zero subscriptions and get's RxInterface throws "improper
      // use of a GetX" on that build. `controller.enabled` itself reads
      // GetStorage directly and is not reactive, so it cannot be the first
      // read here.
      final loading = controller.loading.value;
      final parties = controller.stripParties;
      if (!controller.enabled) return const SizedBox.shrink();
      // The very first fetch (nothing known yet) renders nothing rather than
      // a placeholder. Any later refresh -- pull-to-refresh, the first-load
      // retry, opening the list page -- keeps whatever is on screen, strip
      // or empty card, so the section never blanks out under a viewer
      // mid-scroll.
      if (loading && !controller.loadedOnce) return const SizedBox.shrink();

      final pad = pageGutter(context);
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: pad),
              child: const _Heading(),
            ),
            if (parties.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: pad),
                child: const _EmptyCard(),
              )
            else
              _Strip(parties: parties),
          ],
        ),
      );
    });
  }
}

/// The section heading of the redesign — the same one "Trending now" wears —
/// with the subtitle tucked under the title line.
class _Heading extends StatelessWidget {
  const _Heading();

  /// How far the subtitle is drawn up into the heading's touch slack, so it
  /// sits 3 under the title line rather than 11.
  static const double _lift = kKiroHeadingSlack - 3;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const KiroSectionHeading(title: _title, onSeeAll: _openList),
        // Drawn over the bottom of the "See all" target: let taps through.
        IgnorePointer(
          child: Transform.translate(
            offset: const Offset(0, -_lift),
            child: Text(
              _subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  KiroText.bodySm.copyWith(color: KiroTokens.onSurfaceVariant),
            ),
          ),
        ),
        // The lift is paint only: take it back here so the content starts
        // the mock's 12 under the subtitle.
        const SizedBox(height: KiroTokens.gutterMd - _lift),
      ],
    );
  }
}

/// Nothing live: what a party is for and the two ways in, in one slim card.
class _EmptyCard extends StatelessWidget {
  const _EmptyCard();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: KiroTokens.surfaceContainer,
        borderRadius: KiroTokens.borderMd,
        border: Border.all(color: KiroTokens.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(KiroTokens.gutterMd,
            KiroTokens.gutterMd, KiroTokens.gutterMd, KiroTokens.gutterXs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _emptyText,
              style:
                  KiroText.bodyMd.copyWith(color: KiroTokens.onSurfaceVariant),
            ),
            const SizedBox(height: KiroTokens.gutterXs),
            // A Wrap, not a Row: with large text the second button drops
            // under the first instead of either label being cut.
            Wrap(
              spacing: KiroTokens.gutterSm,
              children: [
                KiroButton(
                  label: _joinLabel,
                  icon: Icons.key_rounded,
                  semanticLabel: _joinSemantics,
                  onPressed: () => JoinByCodeSheet.show(context),
                ),
                const KiroButton(
                  label: _browseLabel,
                  icon: Icons.grid_view_rounded,
                  primary: false,
                  semanticLabel: _browseSemantics,
                  onPressed: _openList,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The live parties as circles, then the "Join with a code" circle.
class _Strip extends StatelessWidget {
  const _Strip({required this.parties});
  final List<WatchParty> parties;

  @override
  Widget build(BuildContext context) {
    // On a tablet the first circle itself, not its tile, starts at the
    // page gutter, in line with the shelf titles and posters around it.
    final inset = context.isTabletUi
        ? kPageGutterTablet - (_tileWidth - _circle) / 2
        : _stripInset;
    // Tall enough for the join circle's two-line label at the viewer's
    // text size. Scale the label's own font size, then apply its line
    // height: Android 14+ scales small text by more than large, so scaling
    // the 14 px line itself would come up short at the top settings.
    final label = MediaQuery.textScalerOf(context).scale(_labelSize) *
        _labelLine /
        _labelSize;
    final height = math.max(
        _rowHeight, (_circleGap * 2 + _circle + label * 2).ceilToDouble());
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: inset),
        itemCount: parties.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (context, i) {
          if (i == parties.length) return const _JoinCircle();
          final party = parties[i];
          return _PartyCircle(key: ValueKey(party.id), party: party);
        },
      ),
    );
  }
}

const _labelStyle = TextStyle(
    color: AppColors.textMuted,
    fontSize: _labelSize,
    height: _labelLine / _labelSize,
    fontWeight: FontWeight.w600);

/// "Join with a code": a soft off-white fill with an off-white ring and a
/// key, opening the invite-code sheet.
class _JoinCircle extends StatelessWidget {
  const _JoinCircle();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: _joinSemantics,
      // The InkWell's own tap is excluded with its semantics: keep the
      // action on this node so a screen reader can still activate it.
      onTap: () => JoinByCodeSheet.show(context),
      excludeSemantics: true,
      child: SizedBox(
        width: _tileWidth,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => JoinByCodeSheet.show(context),
          child: Column(
            children: [
              const SizedBox(height: _circleGap),
              Container(
                width: _circle,
                height: _circle,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.actionSoft,
                  border: Border.all(color: AppColors.text, width: 1.6),
                ),
                child: const Icon(Icons.key_rounded,
                    color: AppColors.text, size: 26),
              ),
              const SizedBox(height: _circleGap),
              const Text(_joinLabel,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: _labelStyle),
            ],
          ),
        ),
      ),
    );
  }
}

/// One live party: its poster inside a LIVE ring, the party name beneath,
/// and the member count as a chip pinned to the circle. Tapping joins and
/// opens the room, exactly like the old card.
class _PartyCircle extends StatefulWidget {
  final WatchParty party;
  const _PartyCircle({super.key, required this.party});

  @override
  State<_PartyCircle> createState() => _PartyCircleState();
}

class _PartyCircleState extends State<_PartyCircle> {
  bool _joining = false;

  Future<void> _tap() async {
    if (_joining) return;
    setState(() => _joining = true);
    try {
      await joinAndOpenParty(widget.party);
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final party = widget.party;
    final episode = partyEpisodeLabel(party);
    final watching =
        party.memberCount == 1 ? '1 watching' : '${party.memberCount} watching';
    return Semantics(
      button: true,
      label: [
        'Join ${party.title} watch party',
        party.animeTitle,
        if (episode != null) episode,
        watching,
      ].where((s) => s.isNotEmpty).join(', '),
      onTap: _tap,
      excludeSemantics: true,
      child: SizedBox(
        width: _tileWidth,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: _tap,
          child: Column(
            children: [
              const SizedBox(height: 6),
              SizedBox(
                width: _circle,
                height: _circle,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // The LIVE ring: accent, sitting just outside the poster.
                    Container(
                      width: _circle,
                      height: _circle,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: _accent, width: 2.2),
                      ),
                      padding: const EdgeInsets.all(2.5),
                      child: ClipOval(
                        child: party.posterUrl.isEmpty
                            ? const ColoredBox(color: AppColors.surface)
                            : CachedNetworkImage(
                                imageUrl: party.posterUrl,
                                fit: BoxFit.cover,
                                memCacheWidth: 140,
                                errorWidget: (_, __, ___) =>
                                    const ColoredBox(color: AppColors.surface),
                              ),
                      ),
                    ),
                    if (_joining)
                      const Positioned.fill(
                        child: Center(
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: _accent),
                          ),
                        ),
                      ),
                    // Which episode the room is on, pinned to the ring's
                    // upper edge (opposite corner from the member count).
                    if (episode != null)
                      Positioned(
                        left: -4,
                        top: -2,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(
                            color: AppColors.background,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: _accent, width: 1),
                          ),
                          child: Text(episode,
                              style: const TextStyle(
                                  color: _accent,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800)),
                        ),
                      ),
                    // Member count, pinned to the ring's lower edge: an
                    // off-white chip, cut out of the ring by a page-coloured
                    // border.
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: AppColors.action,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: AppColors.background, width: 1.5),
                        ),
                        child: Text('${party.memberCount}',
                            style: const TextStyle(
                                color: AppColors.onAction,
                                fontSize: 10,
                                fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(party.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _labelStyle),
            ],
          ),
        ),
      ),
    );
  }
}
