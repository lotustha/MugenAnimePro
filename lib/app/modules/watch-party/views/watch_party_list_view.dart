import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shimmer/shimmer.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_list_controller.dart';
import 'package:suraj_anime/app/modules/watch-party/views/join_by_code_sheet.dart';
import 'package:suraj_anime/app/modules/watch-party/views/watch_party_navigation.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/app/utils/watch_party_rules.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

// The accent is kept for progress (pull to refresh, the joining spinner), the
// search cursor and the live mark beside a room's head count.
const _accent = KiroTokens.primary;
const _bg = KiroTokens.background;
const _card = KiroTokens.surfaceContainer;
const _publicTint = AppColors.success;

/// The side padding the search field and the rows share, in a page [width]
/// wide: 16 on a phone, as before; on a tablet whatever centres a column of
/// rows with thumbnails. The list keeps the width of the page, so it scrolls
/// (and pulls to refresh) from the margins too.
double _sideInset(BuildContext context, double width) => context.isTabletUi
    ? columnInset(context, width, maxWidth: kListColumnMaxWidth)
    : 16;

/// "View all" watch parties: every live room — public and private — most
/// viewers first, with a search box over party title, anime and host.
///
/// Reached from the home strip's trailing circle. Public rows join on tap;
/// private rows open the invite-code sheet instead (the list never carries
/// the code, so knowing a private room exists gets nobody in). The list is
/// the same one the strip shows, held by [WatchPartyListController].
class WatchPartyListView extends StatefulWidget {
  const WatchPartyListView({super.key});

  @override
  State<WatchPartyListView> createState() => _WatchPartyListViewState();
}

class _WatchPartyListViewState extends State<WatchPartyListView> {
  WatchPartyListController get controller =>
      Get.find<WatchPartyListController>();
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    // A fresh page starts unfiltered even though the controller (and any
    // earlier search) outlives it, and re-pulls so the counts are current.
    controller.query.value = '';
    controller.refreshParties();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return KiroPage(
        child: Scaffold(
      backgroundColor: _bg,
      appBar: KiroPageAppBar(
        title: 'Watch parties',
        actions: [
          KiroPageIconButton(
            tooltip: 'Join with code',
            icon: Icons.key_rounded,
            onPressed: () => JoinByCodeSheet.show(context),
          ),
        ],
      ),
      // The width the page is given decides the column, not the window's.
      body: LayoutBuilder(builder: (context, box) {
        final inset = _sideInset(context, box.maxWidth);
        return Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                  inset, KiroTokens.gutterMd, inset, KiroTokens.gutterSm),
              child: KiroSearchField(
                controller: _search,
                hint: 'Search anime, host or party',
                onChanged: (v) => controller.query.value = v,
              ),
            ),
            Expanded(
              child: Obx(() {
                final loading = controller.loading.value;
                final query = controller.query.value;
                // Rooms this viewer is not shown at all (a locked 18+
                // title) do not count as live for the empty state either.
                final all = controller.openParties;
                final visible = controller.visibleParties;

                if (loading && all.isEmpty) return _ShimmerRows(inset: inset);

                return RefreshIndicator(
                  color: KiroTokens.onPrimaryContainer,
                  backgroundColor: KiroTokens.primaryContainer,
                  onRefresh: controller.refreshParties,
                  child: visible.isEmpty
                      ? _EmptyState(query: query, anyLive: all.isNotEmpty)
                      : ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(inset, 4, inset, 24),
                          itemCount: visible.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (context, i) => _PartyRow(
                              key: ValueKey(visible[i].id), party: visible[i]),
                        ),
                );
              }),
            ),
          ],
        );
      }),
    ));
  }
}

/// One live room. Public: tap joins and opens it. Private: tap asks for the
/// invite code — the badge tells the viewer that before they tap.
class _PartyRow extends StatefulWidget {
  final WatchParty party;
  const _PartyRow({super.key, required this.party});

  @override
  State<_PartyRow> createState() => _PartyRowState();
}

class _PartyRowState extends State<_PartyRow> {
  bool _joining = false;

  Future<void> _tap() async {
    if (_joining) return;
    if (widget.party.isPrivate) {
      await JoinByCodeSheet.show(context);
      return;
    }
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
    return Material(
      color: _card,
      shape: const RoundedRectangleBorder(
        borderRadius: KiroTokens.borderMd,
        side: BorderSide(color: KiroTokens.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _tap,
        highlightColor: KiroTokens.surfaceContainerHigh,
        child: Padding(
          padding: const EdgeInsets.all(KiroTokens.gutterSm + 2),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: KiroTokens.borderSm,
                child: SizedBox(
                  width: 52,
                  height: 70,
                  child: party.posterUrl.isEmpty
                      ? const ColoredBox(color: KiroTokens.surfaceContainerHigh)
                      : CachedNetworkImage(
                          imageUrl: party.posterUrl,
                          fit: BoxFit.cover,
                          memCacheWidth: 120,
                          errorWidget: (_, __, ___) => const ColoredBox(
                              color: KiroTokens.surfaceContainerHigh),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(party.title.isEmpty ? party.animeTitle : party.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KiroText.titleMd),
                    const SizedBox(height: 2),
                    Text(
                        episode == null
                            ? party.animeTitle
                            : '${party.animeTitle} · $episode',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: kKiroRowSubtitle),
                    if (party.hostName.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text('Host · ${party.hostName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: KiroText.labelSm
                              .copyWith(color: KiroTokens.outline)),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (_joining)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child:
                      CircularProgressIndicator(strokeWidth: 2, color: _accent),
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // The live mark of a room that is on right now.
                        const Icon(Icons.people_alt_rounded,
                            color: _accent, size: 15),
                        const SizedBox(width: 4),
                        Text('${party.memberCount}',
                            style: KiroText.labelMd.copyWith(
                                color: KiroTokens.onSurface,
                                fontFeatures: KiroText.tabular)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _VisibilityChip(isPrivate: party.isPrivate),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VisibilityChip extends StatelessWidget {
  final bool isPrivate;
  const _VisibilityChip({required this.isPrivate});

  @override
  Widget build(BuildContext context) {
    final color = isPrivate ? KiroTokens.onSurfaceVariant : _publicTint;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        borderRadius: KiroTokens.borderXs,
        border: Border.all(color: color.withValues(alpha: 0.6), width: 1),
        color: color.withValues(alpha: 0.10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(isPrivate ? Icons.lock_rounded : Icons.public_rounded,
              size: 11, color: color),
          const SizedBox(width: 3),
          Text(isPrivate ? 'PRIVATE' : 'PUBLIC',
              style: KiroText.labelSm
                  .copyWith(color: color, fontSize: 10, letterSpacing: 0.6)),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final String query;
  final bool anyLive;
  const _EmptyState({required this.query, required this.anyLive});

  @override
  Widget build(BuildContext context) {
    final searching = query.trim().isNotEmpty;
    // A list, so the pull to refresh still works with nothing in it.
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        const SizedBox(height: 72),
        KiroEmptyState(
          icon: searching ? Icons.search_off_rounded : Icons.groups_rounded,
          title: searching
              ? 'Nothing matches “${query.trim()}”'
              : 'No parties are live right now',
          body: searching
              ? (anyLive
                  ? 'Try the anime, the host, or the party name.'
                  : 'No parties are live right now.')
              : 'Open an episode and start one — or join with a code.',
        ),
      ],
    );
  }
}

class _ShimmerRows extends StatelessWidget {
  const _ShimmerRows({required this.inset});

  /// The side padding of the list these rows stand in for.
  final double inset;

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: KiroTokens.surfaceContainer,
      highlightColor: KiroTokens.surfaceContainerHigh,
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(inset, 4, inset, 24),
        itemCount: 6,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (_, __) => Container(
          height: 90,
          decoration: BoxDecoration(
              // The shimmer only reads this box's shape, not its colour.
              color: KiroTokens.surfaceContainer,
              borderRadius: KiroTokens.borderMd),
        ),
      ),
    );
  }
}
