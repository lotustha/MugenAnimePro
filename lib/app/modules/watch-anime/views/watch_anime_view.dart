import 'dart:async';

import 'package:animate_do/animate_do.dart';
import 'package:flutter/material.dart';
import 'package:suraj_anime/app/utils/close_own_route.dart';
import 'package:suraj_anime/app/utils/server_choice.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/sources/mixed_feed.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/modules/watch-party/views/create_party_sheet.dart';
import 'package:suraj_anime/app/modules/watch-party/views/party_chat_overlay.dart';
import 'package:suraj_anime/app/modules/watch-party/views/party_chat_panel.dart';
import 'package:suraj_anime/app/modules/watch-party/views/watch_party_navigation.dart';
import 'package:suraj_anime/app/views/views/episode_comment_ticker.dart';
import 'package:suraj_anime/app/views/views/rating_controls.dart';
import 'package:suraj_anime/app/views/views/vip_badge.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/utils/ad_free_window.dart';
import 'package:suraj_anime/app/utils/episode_title.dart';
import 'package:suraj_anime/app/utils/scroll_safety.dart';

import '../controllers/watch_anime_controller.dart';
import 'download_tile_state.dart';
import 'episode_card.dart';
import 'watch_page_parts.dart';
import 'watch_player.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
import 'package:suraj_anime/widget/ui/kiro_scope.dart';

// The leave-party dialog's fill. Everything below the player is drawn in the
// Kiro look (lib/theme/kiro_tokens.dart); the player keeps its own palette
// (watch_player.dart).
const _surface = KiroTokens.surfaceContainerHigh;

class WatchAnimeView extends GetView<WatchAnimeController> {
  const WatchAnimeView({super.key});

  @override
  Widget build(BuildContext context) {
    // Resolved once, here, and captured by every closure below. `controller`
    // is a getter that calls Get.find on each read, and the closures below are
    // re-invoked *during layout* -- the LayoutBuilder's build callback runs
    // from performLayout. Leaving the route deletes this fenix-bound
    // controller while the outgoing page is still being laid out, so the
    // re-read threw '"WatchAnimeController" not found' out of the render tree,
    // where nothing catches it. Reading it once, at build time, means the
    // layout pass uses the instance the page was built with.
    final WatchAnimeController controller = this.controller;

    // No AppBar. It cost a fixed strip of height on a screen whose whole point
    // is a 16:9 player, and its only real content was a back button and a title
    // that the row above the player now carries.
    //
    // Wrapped in its own Obx (rather than reading isAppFullscreen/party
    // directly) so canPop -- and the leave-party confirm -- update the
    // instant either flips, without needing a StatefulWidget here.
    final page = Obx(() {
      final hasParty = controller.party.value != null;
      return PopScope(
        // The first back press belongs to fullscreen, then to a live party's
        // leave-confirm; only once neither applies does back behave normally.
        // Leaving straight from a filled window would strand the app in
        // immersive mode with the orientation still locked sideways.
        canPop: !controller.isAppFullscreen.value && !hasParty,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          if (controller.isAppFullscreen.value) {
            controller.exitAppFullscreenIfOpen();
            return;
          }
          if (hasParty) {
            final isHost = controller.party.value?.isHost ?? false;
            final leave = await confirmLeaveParty(context, isHost: isHost);
            // Navigator.pop, never Get.back -- Get.back() after an
            // AppNotice/dialog leaves GetX's own stack out of step in this
            // project (see the memory note on the snackbar/back trap).
            if (leave == true && context.mounted) Navigator.of(context).pop();
          }
        },
        // KiroScope: the shared section headings, pills and cards under the
        // player take the Kiro look. No theme swap here: the player and its
        // controls keep their own.
        child: KiroScope(
            child: Scaffold(
          backgroundColor: KiroTokens.background,
          // Insets are dropped entirely while the player owns the window.
          // windowLayoutInDisplayCutoutMode lets the window reach under the
          // punch-hole, but MediaQuery still reports the cutout as padding, so a
          // plain SafeArea hands that strip straight back and the video stops
          // short of the camera. Only the booleans change here -- SafeArea is a
          // Padding underneath, so toggling them re-lays-out without remounting
          // the subtree, and the live InAppWebView keeps playing.
          body: Obx(() {
            final filled = controller.isAppFullscreen.value;
            final party = controller.party.value;
            return SafeArea(
              top: !filled,
              left: !filled,
              right: !filled,
              bottom: false,
              // One body on every device and in both orientations. The split
              // pane existed to make tablets read well sideways, and it cost
              // more than it bought: branching on window width swapped the
              // whole subtree the moment a phone turned, and two different
              // types at one tree position means Flutter discards the
              // subtree -- taking the live InAppWebView with it and
              // reloading the video mid-play. Turning the screen must never
              // be able to do that, so there is now nothing to swap.
              child: LayoutBuilder(builder: (context, constraints) {
                final sideways = constraints.maxWidth > constraints.maxHeight;
                return Stack(
                  children: [
                    _PhoneBody(controller: controller),
                    // Portrait hosts the chat inline where the comment
                    // ticker sits (_EpisodeEngagementBar / PartyChatPanel).
                    // Landscape and app-driven fullscreen have no scrolling
                    // page under the player for that, so a toggleable
                    // overlay floats over the video's right edge instead.
                    if (party != null && (sideways || filled))
                      Positioned.fill(
                          child: PartyChatOverlay(controller: party)),
                  ],
                );
              }),
            );
          }),
        )),
      );
    });
    // The controller is handed this page's route from a child, so the page
    // itself is not rebuilt each time a sheet or a dialog opens over the
    // player.
    return OwnRoute(onRoute: controller.attachRoute, child: page);
  }
}

/// "Leave the party?" -- the same dark AlertDialog chrome the rest of the
/// app uses for a destructive-ish confirm (see settings_view.dart).
///
/// [isHost] changes the copy, not the flow: a host leaving ENDS the party
/// (spec §2.2 -- `party.php`'s `leave` action tears it down for everyone
/// the moment the host is the one who leaves), so promising a host they can
/// "rejoin while the party is still live" is a promise the backend breaks
/// on the very next request.
Future<bool?> confirmLeaveParty(BuildContext context, {required bool isHost}) {
  return showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: _surface,
      surfaceTintColor: Colors.transparent,
      shape: kKiroDialogShape,
      title: const Text('Leave the party?', style: KiroText.headlineMd),
      content: Text(
        isHost
            ? "You're the host -- leaving will end this watch party for "
                'everyone in it.'
            : "You'll stop seeing chat and the host's updates. You can "
                'rejoin from the home screen while the party is still live.',
        style: kKiroDialogBody,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Stay', style: kKiroDialogAction),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          // The accent is not a button colour: the confirming action is the
          // plain text colour, bold.
          child:
              Text(isHost ? 'End party' : 'Leave', style: kKiroDialogConfirm),
        ),
      ],
    ),
  );
}

/// How much of a sideways window the episode rail asks for, and the bounds it
/// is held to.
///
/// A bare percentage is the number that looks right on the phone it was tuned
/// on and wrong on everything else. An episode list has a width at which it
/// reads well and gains nothing beyond it, so past the maximum the extra width
/// goes to the video, where it is worth something.
const double _kRailFraction = 0.32;
const double _kRailMin = 280;
const double _kRailMax = 380;

/// The most of a sideways pane the video may take.
///
/// Landscape on a phone is around 384dp tall. An uncapped 16:9 video across the
/// pane would take all of it and leave nothing for the servers, the episode nav
/// and the conversation underneath.
///
/// Raised from 0.58 after seeing it on a device: the cap is what decides the
/// video's WIDTH too, and at 0.58 a 553dp pane showed a 366dp video sitting in
/// 187dp of black. The material below scrolls, so it does not need the height a
/// fixed stack would -- and the video is what the screen is for.
const double _kVideoHeightCap = 0.72;

/// The watch page body, in both orientations and both fullscreen states.
///
/// A single [Flex] whose direction flips, NOT two layouts chosen between.
///
/// The player hosts a live InAppWebView, and a moved child is a rebuilt child:
/// swapping the subtree at that position disposes the platform view and ends
/// playback mid-episode. Flipping `direction` on one Flex changes a property of
/// an existing render object instead, so child 0 keeps its element and the
/// video plays straight through a rotation.
///
/// For the same reason the rail COLLAPSES rather than disappears when the
/// player goes fullscreen: removing it would renumber the children.
class _PhoneBody extends StatelessWidget {
  final WatchAnimeController controller;
  const _PhoneBody({required this.controller});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      // Every dimension below is derived from these constraints, and both of
      // this page's CustomScrollViews sit in an `Expanded` beneath them. An
      // unbounded constraint therefore does not produce a wrong layout, it
      // produces a viewport with a non-finite scroll offset -- and that throws
      // from inside performLayout, every frame, forever. See
      // [canLayoutViewport]. The route key on those Crashlytics events says
      // `/watch-anime`; this is the only place on the route where the numbers
      // are derived rather than constant.
      if (!canLayoutViewport(constraints, Axis.horizontal) ||
          !canLayoutViewport(constraints, Axis.vertical)) {
        return const SizedBox.shrink();
      }
      return Obx(() {
        final fullscreen = controller.isAppFullscreen.value;
        final sideways = constraints.maxWidth > constraints.maxHeight;
        final twoPane = sideways && !fullscreen;

        final railWidth = twoPane
            ? (constraints.maxWidth * _kRailFraction)
                .clamp(_kRailMin, _kRailMax)
                .toDouble()
            : 0.0;
        final paneWidth = constraints.maxWidth - railWidth;

        final double playerHeight;
        if (fullscreen) {
          playerHeight = constraints.maxHeight;
        } else if (twoPane) {
          final natural = paneWidth * 9 / 16;
          final capped = constraints.maxHeight * _kVideoHeightCap;
          playerHeight = natural < capped ? natural : capped;
        } else {
          playerHeight = paneWidth * 9 / 16;
        }

        return Flex(
          direction: twoPane ? Axis.horizontal : Axis.vertical,
          children: [
            // Child 0, always. Never wrapped conditionally, never reordered.
            SizedBox(
              width: paneWidth,
              height: twoPane ? constraints.maxHeight : playerHeight,
              child: _PlayerPane(
                controller: controller,
                playerWidth: paneWidth,
                playerHeight: playerHeight,
                showBody: twoPane,
              ),
            ),
            // Child 1 holds no platform view, so it is free to change shape.
            if (twoPane)
              SizedBox(
                width: railWidth,
                height: constraints.maxHeight,
                child: _EpisodePane(controller: controller),
              )
            else
              Expanded(child: _WatchScrollBody(controller: controller)),
          ],
        );
      });
    });
  }
}

/// The player, plus whatever belongs to what is playing.
///
/// [showBody] is the sideways case. Upright, the material below the player is
/// part of the page scroll instead, so this is only ever the player itself.
class _PlayerPane extends StatelessWidget {
  final WatchAnimeController controller;
  final double playerWidth;
  final double playerHeight;
  final bool showBody;

  const _PlayerPane({
    required this.controller,
    required this.playerWidth,
    required this.playerHeight,
    required this.showBody,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Always first. Anything below may come and go freely -- adding a LATER
        // sibling does not renumber this one, so the webview survives it.
        WatchPlayer(
          controller: controller,
          widthOverride: playerWidth,
          heightOverride: playerHeight,
        ),
        if (showBody)
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _NowPlaying(controller: controller),
                _ServerButtons(controller: controller),
                _EpisodeNavBar(controller: controller, showFiller: false),
                _EpisodeEngagementBar(controller: controller, inRail: true),
              ],
            ),
          ),
      ],
    );
  }
}

/// Sideways: the episode rail, with its own scroller.
///
/// Its controls are the ones that act on the LIST -- season, search, filler,
/// list-versus-grid. What acts on PLAYBACK stays with the player.
///
/// Stateful only for the hand-off with the upright page: on a tablet the row
/// that was first in the list that left is first in the one that arrives
/// ([EpisodeListHandoffState]). Nothing else is kept here.
class _EpisodePane extends StatefulWidget {
  final WatchAnimeController controller;
  const _EpisodePane({required this.controller});

  @override
  State<_EpisodePane> createState() => _EpisodePaneState();
}

class _EpisodePaneState extends State<_EpisodePane>
    with EpisodeListHandoffState<_EpisodePane> {
  WatchAnimeController get controller => widget.controller;

  @override
  EpisodeListHandoff get listHandoff => controller.listHandoff;

  @override
  ScrollController get listScroll => controller.episodePaneScrollController;

  /// The rail's list is the whole of its scroll view.
  @override
  double? get listLeadingExtent => 0;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: KiroTokens.background,
        border: Border(left: BorderSide(color: KiroTokens.outlineVariant)),
      ),
      child: Column(
        children: [
          _SeasonSelector(controller: controller),
          _EpisodeHeader(controller: controller, showFiller: true),
          _EpisodeJumpField(controller: controller),
          Expanded(
            child: Obx(() {
              final loading = controller.isLoadingEpisodes.value;
              final episodes = controller.filteredEpisodes;
              return CustomScrollView(
                controller: controller.episodePaneScrollController,
                slivers: [
                  _episodeSliver(context, controller, loading, episodes),
                  SliverToBoxAdapter(
                    child: SizedBox(
                        height: MediaQuery.paddingOf(context).bottom + 8),
                  ),
                ],
              );
            }),
          ),
        ],
      ),
    );
  }
}

/// The episode list, as rows or as a grid of numbers.
///
/// Shared by the upright page and the sideways rail so the two cannot drift
/// apart in what they show or in how a row behaves.
Widget _episodeSliver(
  BuildContext context,
  WatchAnimeController controller,
  bool loading,
  List<Episode> episodes,
) {
  if (loading) {
    return const SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child:
            Center(child: CircularProgressIndicator(color: KiroTokens.primary)),
      ),
    );
  }

  if (episodes.isEmpty) {
    return const SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(
          child: Text('No episodes found', style: kKiroDialogBody),
        ),
      ),
    );
  }

  if (controller.isGridMode.value) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 76,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.1,
        ),
        delegate: SliverChildBuilderDelegate(
          (_, i) =>
              _EpisodeGridTile(controller: controller, episode: episodes[i]),
          childCount: episodes.length,
        ),
      ),
    );
  }

  final showTitle = controller.mainAnime.title;
  return SliverFixedExtentList(
    itemExtent: kEpisodeRowHeight,
    delegate: SliverChildBuilderDelegate(
      (_, i) {
        final ep = episodes[i];
        return Obx(() => EpisodeCard(
              episode: ep.obs,
              currentPlayingEpisode: controller.currentPlayingEpisode.value,
              loadVideoLink: () => controller.getEpisodeInfo(episode: ep),
              toggleWatched: () => ep.isWatched
                  ? controller.removeWatched(ep)
                  : controller.setWatched(ep),
              animeTitle: showTitle,
            ));
      },
      childCount: episodes.length,
    ),
  );
}

class _EpisodeGridTile extends StatelessWidget {
  final WatchAnimeController controller;
  final Episode episode;

  const _EpisodeGridTile({required this.controller, required this.episode});

  @override
  Widget build(BuildContext context) {
    return Obx(() => EpisodeGridTile(
          episode: episode,
          playing: controller.currentPlayingEpisode.value?.id == episode.id,
          vip: viewerIsVip(),
          onTap: () => controller.getEpisodeInfo(episode: episode),
        ));
  }
}

/// Everything under the player, in one scroll view.
///
/// These used to be fixed rows above an Expanded episode list, which made the
/// page a zero-sum layout: every row added took its height out of the only
/// scrollable region, and the engagement card left the list about three rows
/// tall on a 360dp phone. Scrolling them together gives the list its height
/// back and stops the next addition costing anything at all.
///
/// Stateful only to bring the playing episode into view (spec bug 5): once per
/// page, the first time the list is shown as rows with something playing, and
/// after every sort. Never on an episode change -- pressing play scrolls the
/// page to the top (`scrollToTop`), and that stays as it is. The player is
/// outside this scroll view, so revealing a row can never scroll it away.
///
/// On a tablet there is one case where it is not revealed: the page has just
/// taken the rail's place (the tablet was turned upright, or the player left
/// fullscreen) and the rail left word of where its list was. The list then
/// opens on that row instead -- see [EpisodeListHandoffState].
class _WatchScrollBody extends StatefulWidget {
  final WatchAnimeController controller;
  const _WatchScrollBody({required this.controller});

  @override
  State<_WatchScrollBody> createState() => _WatchScrollBodyState();
}

class _WatchScrollBodyState extends State<_WatchScrollBody>
    with EpisodeListHandoffState<_WatchScrollBody> {
  /// On the jump field, the last thing above the episode rows: its bottom edge
  /// is where the list starts.
  final _jumpFieldKey = GlobalKey();
  bool _revealed = false;

  /// True once the rail's list position has been carried to this page. The
  /// once-per-page reveal must not then pull the list off that row.
  bool _carried = false;

  WatchAnimeController get controller => widget.controller;

  @override
  EpisodeListHandoff get listHandoff => controller.listHandoff;

  @override
  ScrollController get listScroll => controller.scrollController;

  /// Read from the jump field's sliver, not measured on screen the way
  /// [_revealPlaying] does it: the hand-off asks while this page is leaving
  /// the tree, and a box that has been detached cannot be asked where it is.
  @override
  double? get listLeadingExtent =>
      scrollExtentThrough(_jumpFieldKey.currentContext);

  /// The once-per-page reveal below. When the rail had no row to hand over
  /// (nobody scrolled it), the page opens by that reveal as it always has,
  /// instead of on the rail's first row.
  @override
  bool get revealsPlayingItself => true;

  @override
  void onListCarried() {
    _carried = true;
    // Covers the reveal that has not been asked for yet (it waits for the
    // servers); the check in build covers the one already queued.
    _revealed = true;
  }

  void _revealSoon() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealPlaying());
  }

  void _revealPlaying() {
    if (!mounted || controller.isGridMode.value) return;
    final scroll = controller.scrollController;
    if (!scroll.hasClients) return;
    // positions.last, not .position: see visibleScrollOffset.
    final position = scroll.positions.last;
    final current = controller.currentPlayingEpisode.value;
    if (current == null) return;
    final index =
        controller.filteredEpisodes.indexWhere((e) => e.id == current.id);
    if (index < 0) return;

    final box = _jumpFieldKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport is! RenderBox) return;
    final inViewport = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
    final listTop = position.pixels + inViewport + box.size.height;

    final target = listScrollTarget(
      listTop: listTop,
      index: index,
      rowHeight: kEpisodeRowHeight,
      viewport: position.viewportDimension,
      maxExtent: position.maxScrollExtent,
      pixels: position.pixels,
    );
    if (target == null) return;
    position.animateTo(
      target,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final loading = controller.isLoadingEpisodes.value;
      final episodes = controller.filteredEpisodes;
      // Only read until the reveal has happened, so this Obx stops
      // rebuilding the page on every episode or server change afterwards.
      if (!_revealed &&
          shouldRevealPlaying(
            revealed: _revealed,
            loading: loading,
            hasEpisodes: episodes.isNotEmpty,
            gridMode: controller.isGridMode.value,
            hasCurrent: controller.currentPlayingEpisode.value != null,
            infoReady: controller.currentPlayEpisodeInfo.value.status,
          )) {
        _revealed = true;
        // Not _revealSoon: the hand-off is decided after this frame too, and
        // was queued first (in initState), so by the time this runs it is
        // known whether a position was carried here. Never on a phone.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!_carried) _revealPlaying();
        });
      }
      return CustomScrollView(
        controller: controller.scrollController,
        slivers: [
          SliverToBoxAdapter(child: _NowPlaying(controller: controller)),
          SliverToBoxAdapter(child: _ServerButtons(controller: controller)),
          SliverToBoxAdapter(
              child: _EpisodeEngagementBar(controller: controller)),
          SliverToBoxAdapter(
            child:
                _EpisodeHeader(controller: controller, onSorted: _revealSoon),
          ),
          SliverToBoxAdapter(child: _SeasonSelector(controller: controller)),
          SliverToBoxAdapter(child: _EpisodeNavBar(controller: controller)),
          SliverToBoxAdapter(
            child: KeyedSubtree(
              key: _jumpFieldKey,
              child: _EpisodeJumpField(controller: controller),
            ),
          ),
          _episodeSliver(context, controller, loading, episodes),
          // The list ends against the gesture bar otherwise.
          SliverToBoxAdapter(
            child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 8),
          ),
        ],
      );
    });
  }
}

// ── Now playing ──────────────────────────────────────────────────────────────

/// The show, the season and episode playing, its catalogue, and the ad-free
/// countdown -- all fields the controller already had; the page simply never
/// said what was playing.
class _NowPlaying extends StatelessWidget {
  final WatchAnimeController controller;
  const _NowPlaying({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final season = controller.selectedSeason.value;
      final showTitle = controller.mainAnime.title;
      return NowPlayingBlock(
        title: showTitle,
        line: nowPlayingLine(
          seasonLabel: controller.seasonList.length > 1
              ? (season?.season ?? season?.title)
              : null,
          episode: controller.currentPlayingEpisode.value,
          showTitle: showTitle,
        ),
        language: catalogueOfItem(controller.shortAnimeDetail),
        trailing: const _AdFreeChip(),
      );
    });
  }
}

// ── Server buttons ───────────────────────────────────────────────────────────

/// Points at the server chips when playback has not obviously started.
///
/// The embeds are cross-origin iframes, so the app cannot see whether video is
/// playing -- no `timeupdate` ever reaches Dart, and a server that answers 200
/// and then sits there forever never trips `notePlayerLoadFailed` either. That
/// rules out retiring a stalled server automatically: with no positive signal,
/// a watchdog would retire every working server too. What it does not rule out
/// is telling the viewer where the fix is. The failure people actually hit was
/// staring at a spinner with no idea the chips above were the way out.
///
/// Deliberately advisory. It switches nothing and retires nothing, so someone
/// on a slow connection who is merely buffering loses nothing by ignoring it.
class _TryAnotherServerHint extends StatefulWidget {
  final WatchAnimeController controller;
  const _TryAnotherServerHint({required this.controller});

  @override
  State<_TryAnotherServerHint> createState() => _TryAnotherServerHintState();
}

class _TryAnotherServerHintState extends State<_TryAnotherServerHint>
    with WidgetsBindingObserver {
  /// Long enough that a slow first buffer is not called a failure, short
  /// enough that nobody sits through it twice before finding the chips.
  static const _grace = Duration(seconds: 15);

  Timer? _timer;
  Worker? _serverChanges;
  bool _show = false;

  @override
  void initState() {
    super.initState();
    _arm();
    // Every switch gets its own grace period: the second server can be just as
    // dead as the first, and the hint has to come back if it is.
    _serverChanges = ever(widget.controller.currentSelectedServer, (_) {
      _arm();
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addObserver(this);
  }

  /// The grace period only means anything while the page is actually on
  /// screen. A rewarded ad is a separate Activity laid over this one, so the
  /// first run of this timer burned its whole 15 seconds behind the ad and the
  /// hint was already up when the player got its first frame -- telling a
  /// viewer their server is broken before it had a chance to start.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _arm();
    if (mounted) setState(() {});
  }

  void _arm() {
    _timer?.cancel();
    _show = false;
    _timer = Timer(_grace, () {
      if (mounted) setState(() => _show = true);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _serverChanges?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_show) return const SizedBox.shrink();
    return const Padding(
      padding: EdgeInsets.fromLTRB(16, 2, 16, 0),
      child: Row(
        children: [
          Icon(Icons.arrow_upward_rounded,
              size: 14, color: KiroTokens.onSurfaceVariant),
          SizedBox(width: 6),
          Expanded(
            child: Text(
              'Still not playing? Tap another server above.',
              style: kKiroCaption,
            ),
          ),
        ],
      ),
    );
  }
}

/// `Ad-free 42:10` while a rewarded video's 45 minutes are running.
///
/// Without this the window is invisible, and a viewer who cannot tell they
/// have one will sit through another video for something they already own --
/// which is the opposite of what buying 45 minutes was meant to feel like.
/// Renders nothing when there is no window, and nothing for VIPs, who are
/// ad-free by subscription and would only be confused by a countdown.
class _AdFreeChip extends StatefulWidget {
  const _AdFreeChip();

  @override
  State<_AdFreeChip> createState() => _AdFreeChipState();
}

class _AdFreeChipState extends State<_AdFreeChip> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // One rebuild a second, and only while a window is actually running --
    // see the early return in build, which cancels it as soon as it lapses.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<AdsService>() || viewerIsVip()) {
      return const SizedBox.shrink();
    }
    final ads = Get.find<AdsService>();
    return Obx(() {
      final left = adFreeRemaining(ads.adFreeUntil.value, DateTime.now());
      if (left == Duration.zero) return const SizedBox.shrink();
      return Text(
        'Ad-free ${formatAdFreeRemaining(left)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontFamily: KiroTokens.bodyFont,
          color: AppColors.gold,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      );
    });
  }
}

class _ServerButtons extends StatelessWidget {
  final WatchAnimeController controller;
  const _ServerButtons({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final info = controller.currentPlayEpisodeInfo.value;
      if (!info.status) return const SizedBox.shrink();
      return FadeIn(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Sub or Dub as its own, named choice: the language lives in
            // which server plays, and a viewer should not have to know that.
            if (offersSubAndDub(info)) ...[
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 6),
                child: Text('Audio', style: kKiroCaption),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Obx(() {
                  controller.currentSelectedServer.value;
                  return AudioSwitch(
                    selected: controller.currentAudio,
                    onSelected: controller.selectAudio,
                  );
                }),
              ),
              const SizedBox(height: 6),
            ],
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text('Servers', style: kKiroCaption),
            ),
            Obx(() {
              final selectedId = controller.currentSelectedServer.value.id;
              return ServerPillRow(
                sub: info.subServers,
                dub: info.dubServers,
                raw: info.rawServers,
                isSelected: (s) => s.id == selectedId,
                onSelected: controller.onServerSelected,
              );
            }),
            // A Hindi title whose servers are all another language: said
            // once, here, instead of starting in Japanese without a word.
            if (controller.noHindiAudioNote case final note?)
              ServerRowNote(text: note),
            if (info.subServers.length +
                    info.dubServers.length +
                    info.rawServers.length >
                1)
              _TryAnotherServerHint(controller: controller),
          ],
        ),
      );
    });
  }
}

// ── Action card: download, party, rating, conversation ──────────────────────

/// The playing episode's actions, as one card under the servers.
///
/// A row of equal tiles (Download, Watch party), the download's explanation
/// when it matters, then the rating and the conversation for the episode.
/// Rate and Comments stay rows rather than tiles: the rating row already *is*
/// the rating control, and the ticker already opens the comments sheet, so a
/// tile for either would be a second door to the same room.
class _EpisodeEngagementBar extends StatelessWidget {
  final WatchAnimeController controller;

  /// True at the twoPane rail's own copy of this bar (see `_PlayerPane`).
  /// The party overlay already covers landscape/fullscreen there, so a
  /// party in progress renders no chat in the rail rather than a second
  /// copy of the chat competing with it; the portrait copy (false, default)
  /// is where `PartyChatPanel` actually mounts.
  final bool inRail;

  const _EpisodeEngagementBar({required this.controller, this.inRail = false});

  /// The bottom edge of the video, in screen coordinates.
  ///
  /// Read when the sheet opens rather than at build time: this is a measurement
  /// of the live layout, and a value captured earlier would describe the page
  /// as it was before the player had been laid out. Null when there is nothing
  /// to measure, which leaves the sheet at its default height rather than
  /// guessing at one.
  double? _playerBottom() {
    final box = controller.playerKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero).dy + box.size.height;
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final party = controller.party.value;
      final episode = controller.currentPlayingEpisode.value;
      // episodeLink, never Episode.id -- the backend fills `id` with the
      // episode's ORDER number, so '1' names the first episode of every anime
      // in the catalogue. Ratings have always keyed on the path; comments once
      // keyed on the order number and every title's episode 1 shared a thread.
      final target = episode == null ? '' : ratingTargetId(episode.episodeLink);
      final engagement = party == null && target.isNotEmpty;

      // Download sat under the server chips and showed whenever they did --
      // party or not -- so it keeps exactly that condition here.
      final showDownload = controller.downloadsSupported &&
          controller.currentPlayEpisodeInfo.value.status;
      // Start a party for the episode already on screen -- the room mounts
      // right here (attachParty), no re-navigation. Hidden with the feature
      // flag, in the rail (the overlay owns landscape), and whenever a party
      // is already live (the chat panel takes the card's place).
      final showParty = engagement && !inRail && watchPartyFeatureEnabled();

      final DownloadTileState? download =
          showDownload ? _downloadState() : null;

      // Report sits with the episode's other actions, right under the server
      // pills and their "Still not playing?" hint. It shows whenever there
      // is an episode to report, servers or not: one with no servers at all
      // is the one most worth hearing about. Both catalogues, and the
      // sideways rail too: there its copy of this card is the only one.
      final showReport = (episode?.episodeLink ?? '').trim().isNotEmpty;

      final tiles = <Widget>[
        if (download != null)
          WatchActionTile(
            icon: download.icon,
            label: download.label,
            iconColor: switch (download.tone) {
              DownloadTone.normal => KiroTokens.onSurface,
              DownloadTone.muted => KiroTokens.outline,
              DownloadTone.danger => KiroTokens.error,
            },
            active: download.active,
            progress: download.progress,
            onTap: controller.onDownloadBarTap,
          ),
        if (showParty)
          WatchActionTile(
            icon: Icons.groups_rounded,
            label: 'Watch party',
            onTap: () => CreatePartySheet.showForEpisode(
              context,
              anime: controller.shortAnimeDetail,
              episode: episode!,
              onCreated: controller.attachParty,
            ),
          ),
        if (showReport)
          WatchActionTile(
            icon: Icons.flag_outlined,
            label: 'Report',
            iconColor: KiroTokens.onSurfaceVariant,
            onTap: controller.openReportProblem,
          ),
      ];

      final label = episode?.order != null
          ? 'Episode ${episode!.order}'
          : controller.mainAnime.title;

      final card = (tiles.isEmpty && !engagement)
          ? null
          : Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: KiroSurfaceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (tiles.isNotEmpty)
                      Row(
                        children: [
                          for (final t in tiles) Expanded(child: t),
                        ],
                      ),
                    if (download?.caption != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: Text(download!.caption!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: kKiroCaption),
                      ),
                    if (engagement)
                      // Keyed on the target so switching episode rebuilds the
                      // state and refetches, rather than showing the previous
                      // episode's rating and conversation.
                      KeyedSubtree(
                        key: ValueKey(target),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (tiles.isNotEmpty)
                              const Divider(
                                  height: 1, color: KiroTokens.outlineVariant),
                            // Fixed height. The rating count arrives from a
                            // request after the card is already on screen,
                            // and letting it size the row would shove the
                            // episode list the moment it lands.
                            SizedBox(
                              height: 44,
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 16),
                                child: RatingControls(
                                  targetType: 'episode',
                                  targetId: target,
                                  compact: true,
                                  color: AppColors.gold,
                                ),
                              ),
                            ),
                            const Divider(
                                height: 1, color: KiroTokens.outlineVariant),
                            EpisodeCommentTicker(
                              targetId: target,
                              sheetTitle: '$label · comments',
                              titlePath: controller.shortAnimeDetail.detailUrl,
                              playhead: controller.playheadSecondsRx,
                              resolveSheetTop: _playerBottom,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            );

      final chat = party != null && !inRail;
      if (!chat) return card ?? const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (card != null) card,
          PartyChatPanel(controller: party),
        ],
      );
    });
  }

  /// Read inside the bar's Obx, so every source below repaints the tile.
  DownloadTileState _downloadState() {
    controller.currentSelectedServer.value;
    controller.downloads.items.length;
    final item = controller.currentEpisodeDownload;
    return downloadTileState(
      preparing: controller.preparingDownload.value,
      item: item,
      progress:
          item == null ? 0 : (controller.downloads.progress[item.key] ?? 0.0),
      downloadable: controller.currentServerDownloadable,
    );
  }
}

// ── Prev/Next episode nav + Filler / Auto skip ──────────────────────────────

class _EpisodeNavBar extends StatelessWidget {
  final WatchAnimeController controller;

  /// False in the sideways layout, where the filler switch lives in the
  /// episode rail with the other controls that act on the list.
  final bool showFiller;

  const _EpisodeNavBar({required this.controller, this.showFiller = true});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final prev = controller.previousPlayingEpisode.value;
      final next = controller.nextPlayingEpisode.value;
      if (!showFiller && prev == null && next == null) {
        return const SizedBox.shrink();
      }
      return EpisodeNavRow(
        prev: prev,
        next: next,
        onEpisode: (ep) => controller.getEpisodeInfo(episode: ep),
        toggles: showFiller ? _ListToggles(controller: controller) : null,
      );
    });
  }
}

/// The Filler and Auto skip switches, shared by the episode nav and the rail.
class _ListToggles extends StatelessWidget {
  final WatchAnimeController controller;
  const _ListToggles({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Obx(() => ListTogglePills(
          fillerOn: controller.showFiller.value,
          autoSkipOn: controller.autoSkip.value,
          onToggleFiller: controller.toggleFiller,
          onToggleAutoSkip: controller.toggleAutoSkip,
        ));
  }
}

// ── Season selector ──────────────────────────────────────────────────────────

class _SeasonSelector extends StatelessWidget {
  final WatchAnimeController controller;
  const _SeasonSelector({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (controller.seasonLoading.value || controller.seasonList.isEmpty) {
        return const SizedBox.shrink();
      }
      return SizedBox(
        height: 44,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: controller.seasonList.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) {
            final season = controller.seasonList[i];
            return Obx(() => KiroPill(
                  filled: true,
                  label: season.title ?? season.season ?? 'Season ${i + 1}',
                  selected:
                      controller.selectedSeason.value?.season == season.season,
                  onTap: () => controller.onSeasonSelected(season),
                ));
          },
        ),
      );
    });
  }
}

// ── Episode header (count, grid, sort) and jump field ───────────────────────

class _EpisodeHeader extends StatefulWidget {
  final WatchAnimeController controller;

  /// True in the sideways rail, which owns every control that acts on the list.
  final bool showFiller;

  /// Called after the list is re-sorted (the upright page uses it to bring
  /// the playing episode back into view).
  final VoidCallback? onSorted;

  const _EpisodeHeader({
    required this.controller,
    this.showFiller = false,
    this.onSorted,
  });

  @override
  State<_EpisodeHeader> createState() => _EpisodeHeaderState();
}

class _EpisodeHeaderState extends State<_EpisodeHeader> {
  bool _ascending = false;

  void _toggleSort() {
    setState(() => _ascending = !_ascending);
    final list = widget.controller.filteredEpisodes.toList()
      ..sort((a, b) => _ascending
          ? (a.order ?? 0).compareTo(b.order ?? 0)
          : (b.order ?? 0).compareTo(a.order ?? 0));
    widget.controller.filteredEpisodes.assignAll(list);
    widget.onSorted?.call();
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final total = widget.controller.filteredEpisodes.length;
      final episodeTotal = widget.controller.episodeList.length;
      final vip = viewerIsVip();
      final grid = widget.controller.isGridMode.value;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EpisodeListHeaderBar(
            count: widget.controller.searchController.text.isEmpty
                ? '$episodeTotal'
                : '$total / $episodeTotal',
            grid: grid,
            ascending: _ascending,
            onToggleGrid: () => widget.controller.isGridMode.toggle(),
            onToggleSort: _toggleSort,
          ),
          // Under the header rather than in it: next to the count, grid and
          // sort these overflow a 360 px phone (and the 280 px rail).
          if (vip || widget.showFiller)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  if (vip)
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Text(
                        'VIP · all unlocked',
                        style: kKiroCaption.copyWith(color: AppColors.gold),
                      ),
                    ),
                  if (widget.showFiller)
                    _ListToggles(controller: widget.controller),
                ],
              ),
            ),
        ],
      );
    });
  }
}

/// Jump to an episode by number. Split out of the header so the upright page
/// can place it directly above the rows (and measure where the rows start).
class _EpisodeJumpField extends StatelessWidget {
  final WatchAnimeController controller;
  const _EpisodeJumpField({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: KiroSearchField(
        height: 40,
        hint: 'Jump to episode…',
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        controller: controller.searchController,
        onChanged: (v) => controller.applyFilters(search: v),
      ),
    );
  }
}
