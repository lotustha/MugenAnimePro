import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shimmer/shimmer.dart';
import 'package:suraj_anime/app/data/comment_service.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/manga/manga_shared.dart';
import 'package:suraj_anime/app/modules/manga_detail/controllers/manga_detail_controller.dart';
import 'package:suraj_anime/app/modules/manga_detail/views/chapter_list.dart';
import 'package:suraj_anime/app/modules/manga_detail/views/manga_comments_sheet.dart';
import 'package:suraj_anime/app/modules/manga_detail/views/readlist_sheet.dart';
import 'package:suraj_anime/app/modules/manga_shared/manga_widgets.dart';
import 'package:suraj_anime/app/modules/settings/bindings/settings_binding.dart';
import 'package:suraj_anime/app/modules/settings/views/settings_view.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/app_identity.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';
import 'package:suraj_anime/widget/ui/meta_line.dart';
import 'package:suraj_anime/widget/ui/section_header.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_fade_swap.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// Test seam: what the 18+ banner's tap does (Settings by default).
VoidCallback? mangaOpenAdultSettingsOverride;

/// Play Store listing, the app's only public link (there are no deep links).
const _storeUrl =
    'https://play.google.com/store/apps/details?id=com.mugenstream.pro';

/// The text shared for a manga title: its name and where to get the app.
String mangaShareText(String title) => 'Read $title on $kAppName: $_storeUrl';

/// Width of the tablet's start pane: the cover, the title and the actions.
/// Wider than the anime page's 300: it also holds the row of three actions
/// and the ten stars of the readlist score, which a narrower pane shrinks.
const double _kStartPaneWidth = 360;

/// Narrowest window the two panes are used in: under it the chapter list
/// beside a 360 start pane would be narrower than it is on a small phone.
/// A tablet window narrower than this (a small tablet held upright) keeps
/// the one column, which at that width is a comfortable one.
const double _kTwoPaneMinWidth = 720;

/// Whether the page is the tablet's two panes. By the device, not the
/// window's width alone: a phone turned sideways is 832 wide and keeps the
/// phone page.
bool _twoPanes(BuildContext context) =>
    context.isTabletUi && context.screenWidth >= _kTwoPaneMinWidth;

/// The side gutter of the one-column page: the 16 a phone has always had,
/// however it is held, and the tablet gutter on a tablet too narrow for two
/// panes, where the rail under the list already has it.
double _columnGutter(BuildContext context) =>
    context.isTabletUi ? pageGutter(context) : 16;

/// Tallest the cover gets in the start pane, however wide the pane is.
const double _kPaneCoverMaxHeight = 450;

/// Shortest the cover is cut to before the start pane scrolls instead.
const double _kPaneCoverMinHeight = 160;

/// The cover, for tests: beside the title in the one column, over it in
/// the start pane.
const _kCoverKey = ValueKey('manga-detail-cover');

/// `MANGA_DETAIL`. Laid out like the anime detail — banner art, poster +
/// identity, read CTAs, synopsis, genres, then the chapter list — so the two
/// catalogues read as one app. On a tablet with room for both halves, like
/// the anime detail's two panes: the cover, the title and the actions stay
/// at the start while the genres, the synopsis and the chapter list scroll
/// beside them.
class MangaDetailView extends StatefulWidget {
  /// The title to show; defaults to the route's `Get.arguments`.
  final String? slug;
  const MangaDetailView({super.key, this.slug});

  @override
  State<MangaDetailView> createState() => _MangaDetailViewState();
}

class _MangaDetailViewState extends State<MangaDetailView> {
  // Read once: Get.arguments follows whichever route is on top, and a page
  // under another detail must keep its own controller.
  late final String _slug = widget.slug ?? mangaDetailSlugFrom(Get.arguments);
  late final MangaDetailController c =
      Get.find<MangaDetailController>(tag: _slug);

  // The page's scroll view and the chapter list in it are each one element
  // under either layout. A window can change from one to the other (a small
  // tablet is turned, a split screen is dragged narrower): the scroll view
  // then moves with its offset, and the list with its filter text, its sort
  // and its range, instead of starting over.
  final _scrollKey = GlobalKey();
  final _chaptersKey = GlobalKey();

  Worker? _threadWorker;

  @override
  void initState() {
    super.initState();
    // Opened from a reply notification: the thread is shown when the
    // controller says it may be (the title has loaded and is not closed to
    // this viewer), never straight from the tap.
    if (widget.slug != null || !mangaDetailOpensComments(Get.arguments)) return;
    _threadWorker =
        ever<bool>(c.commentsToOpen, (_) => _showRequestedThread());
    // Asked after the first frame: a title that has already loaded answers
    // at once, and a sheet cannot be opened from inside initState.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      c.openCommentsWhenAllowed();
      _showRequestedThread();
    });
  }

  @override
  void dispose() {
    _threadWorker?.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // This page's standing in the stack changed (see below): a thread
    // released while another page covered this one opens now.
    if (_threadWorker == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _showRequestedThread());
  }

  /// Whether another page covers this one. A sheet or a dialog of this page
  /// does not: the page is still the one on screen under it, and a thread
  /// held back for it would open by itself when the viewer closed what they
  /// were reading. Reading the route here makes this page hear when its
  /// standing changes ([didChangeDependencies]).
  ///
  /// GetX names the top page as its current route whatever is drawn over
  /// that page.
  bool get _underAnotherPage {
    final route = ModalRoute.of(context);
    if (route == null || route.isCurrent) return false;
    return Get.currentRoute != route.settings.name;
  }

  /// Opens the thread the controller released, once, over this page and
  /// only while it is the page on screen. Released while another page
  /// covers this one, it stays asked for until this page is back on top.
  void _showRequestedThread() {
    if (!mounted || !c.commentsToOpen.value) return;
    final m = c.detail.value;
    if (m == null) {
      c.commentsToOpen.value = false;
      return;
    }
    if (_underAnotherPage) return;
    c.commentsToOpen.value = false;
    // The sheet talks to the comment service the moment it builds; a push
    // can land before that is registered.
    if (!Get.isRegistered<CommentService>()) return;
    unawaited(showMangaComments(context, slug: c.slug, title: m.title));
  }

  @override
  Widget build(BuildContext context) {
    return KiroPage(child: Obx(() {
      final m = c.detail.value;
      final waiting = m == null && c.loading.value;
      // The page fades in over its skeleton instead of snapping.
      return KiroFadeSwap(
        ready: !waiting,
        placeholder: Scaffold(
            backgroundColor: KiroTokens.background,
            body: _MangaDetailSkeleton(seed: MangaSeed.of(c.routeSlug))),
        child: waiting ? const SizedBox.shrink() : _loaded(m),
      );
    }));
  }

  Widget _loaded(MangaDetail? m) {
    {
      if (m == null) {
        return Scaffold(
          backgroundColor: KiroTokens.background,
          appBar: const KiroPageAppBar(title: ''),
          body: c.unavailable.value
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  // A reading column on a tablet, not a line across it.
                  child:
                      CenteredColumn(child: MangaNoChapters(unavailable: true)))
              : MangaErrorRetry(
                  message: 'Couldn’t load this manga.', onRetry: c.load),
        );
      }
      return _MangaDetailBody(
          c: c, m: m, scrollKey: _scrollKey, chaptersKey: _chaptersKey);
    }
  }
}

/// Where the reader would open: the chapter and the page in it.
typedef _Resume = ({MangaChapter chapter, int pageIndex});

class _MangaDetailBody extends StatelessWidget {
  final MangaDetailController c;
  final MangaDetail m;

  /// The keys of the scroll view and of the chapter list in it, the same
  /// under either layout (see [_MangaDetailViewState._scrollKey]).
  final Key scrollKey;
  final Key chaptersKey;
  _MangaDetailBody({
    required this.c,
    required this.m,
    required this.scrollKey,
    required this.chaptersKey,
  });

  // Sorted once per loaded detail: this widget is made again only when the
  // detail is, while the Obx below runs for every arrival of the reads, the
  // readlist and the resume point.
  late final List<MangaChapter> ordered = orderedChapters(m.chapters);

  void _share() => SharePlus.instance
      .share(ShareParams(text: mangaShareText(m.title), subject: m.title));

  void _browseGenre(String g) =>
      Get.toNamed(Routes.MANGA_BROWSE, arguments: {'genre': g});

  void _comments(BuildContext context) =>
      showMangaComments(context, slug: c.slug, title: m.title);

  // An Obx of its own: the parent's only tracks what its builder reads, and
  // this reads the resume point, reads and readlist.
  @override
  Widget build(BuildContext context) => Obx(() => _build(context));

  Widget _build(BuildContext context) {
    final resume = c.resume;
    final readIds = c.reads.value?.chapterIds ?? const <String>{};
    final readStatus = c.readlistEntry?.status;
    DateTime? latestDate;
    for (final ch in m.chapters) {
      final d = ch.date;
      if (d != null && (latestDate == null || d.isAfter(latestDate))) {
        latestDate = d;
      }
    }

    if (_twoPanes(context)) {
      return _buildTwoPane(
        context,
        resume: resume,
        readIds: readIds,
        readStatus: readStatus,
        latestDate: latestDate,
      );
    }

    final side = _columnGutter(context);
    return Scaffold(
      backgroundColor: KiroTokens.background,
      body: CustomScrollView(
        key: scrollKey,
        slivers: [
          // ---- Hero ----
          SliverAppBar(
            expandedHeight: 250,
            pinned: true,
            backgroundColor: KiroTokens.surfaceContainerLowest95,
            foregroundColor: KiroTokens.onSurface,
            surfaceTintColor: Colors.transparent,
            leadingWidth: 60,
            leading: Padding(
              padding: const EdgeInsets.only(left: KiroTokens.pageMargin - 4),
              child: Center(
                child: KiroPageIconButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: 'Back',
                  onPressed: () => Navigator.maybePop(context),
                ),
              ),
            ),
            actions: [
              KiroPageIconButton(
                tooltip: 'Share',
                icon: Icons.share_outlined,
                onPressed: _share,
              ),
              const SizedBox(width: KiroTokens.pageMargin - 4),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  if (m.thumbnail.isNotEmpty)
                    ColorFiltered(
                      // Darkens the cover art: black, not a surface token.
                      colorFilter: ColorFilter.mode(
                          Colors.black.withValues(alpha: 0.4),
                          BlendMode.darken),
                      // Covers are portrait; anchor high so the art's
                      // subject, not the middle of the page, fills the
                      // banner.
                      child: MangaCover(
                          url: m.thumbnail,
                          memCacheWidth: 1200,
                          alignment: const Alignment(0, -0.4)),
                    ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [KiroTokens.background, Colors.transparent],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Everything above the chapter rows. With chapters, the list
          // below carries the page's bottom padding instead.
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
                side, 16, side, m.chapters.isEmpty ? 24 : 0),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                // ---- Poster + identity ----
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      key: _kCoverKey,
                      borderRadius: KiroTokens.borderSm,
                      child: SizedBox(
                        width: 110,
                        height: 165,
                        child: MangaCover(url: m.thumbnail, memCacheWidth: 500),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(child: _identity(latestDate)),
                  ],
                ),
                const SizedBox(height: 18),

                // ---- Adult (18+) warning, as on the anime detail page ----
                if (m.isAdult) ...[
                  _adultBanner(),
                  const SizedBox(height: 18),
                ],

                // ---- Read CTAs: resume (or start at the first chapter) +
                // the latest one ----
                if (ordered.isNotEmpty) _readButtons(resume),

                // ---- Readlist / comments / share ----
                const SizedBox(height: 12),
                _actions(context, readStatus),

                // ---- Score + new-chapter alerts (readlist titles only) ----
                ReadlistExtras(c: c),

                // ---- Synopsis ----
                if (m.description.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  _Synopsis(text: m.description),
                ],

                // ---- Genres (tap → browse that genre) ----
                if (m.genres.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  _genres(),
                ],

                // ---- Chapters ----
                const SizedBox(height: 22),
                if (m.chapters.isEmpty)
                  MangaNoChapters(reason: m.unavailableReason),
              ]),
            ),
          ),
          // A sliver of its own, so its rows are built only near the screen.
          if (m.chapters.isNotEmpty)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, 0, side, 24),
              sliver: _chapterList(resume, readIds),
            ),
          // ---- You may also like (the rail pads itself) ----
          SliverToBoxAdapter(child: _AlsoLikeRail(c: c)),
          const SliverToBoxAdapter(child: SizedBox(height: 72)),
        ],
      ),
    );
  }

  /// The tablet page, under a plain app bar (the banner is a phone device):
  /// the cover, the title, the Read buttons, the Readlist / Comments / Share
  /// row and the readlist extras stay in a start pane; the genres, the
  /// synopsis, the chapter list and "You may also like" scroll beside them.
  ///
  /// The end pane is the phone's scroll view without what moved to the start
  /// pane. Upright and sideways are this one tree, so turning the tablet
  /// rebuilds it in place and keeps the offset and the chapter filter.
  Widget _buildTwoPane(
    BuildContext context, {
    required _Resume? resume,
    required Set<String> readIds,
    required String? readStatus,
    required DateTime? latestDate,
  }) {
    final gutter = pageGutter(context);
    return Scaffold(
      backgroundColor: KiroTokens.background,
      appBar: KiroPageAppBar(
        title: '',
        actions: [
          KiroPageIconButton(
            tooltip: 'Share',
            icon: Icons.share_outlined,
            onPressed: _share,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: TwoPane(
          startWidth: _kStartPaneWidth,
          // The end pane pads itself: its rail runs to the hairline.
          gap: 0,
          start: _StartPane(
            // Anchored high, as the phone's banner is: when the cover is cut
            // short its subject, not the middle of the page, is what shows.
            cover: MangaCover(
                url: m.thumbnail,
                memCacheWidth: 800,
                alignment: const Alignment(0, -0.4)),
            children: [
              _identity(latestDate, pane: true),
              const SizedBox(height: 18),
              if (ordered.isNotEmpty) _readButtons(resume),
              const SizedBox(height: 12),
              _actions(context, readStatus),
              ReadlistExtras(c: c),
            ],
          ),
          end: LayoutBuilder(builder: (context, box) {
            // What is read starts at the gutter and is no wider than a
            // reading column: sideways the pane is 800 wide, twice a
            // comfortable line. The rest of the pane is left empty at the
            // far side, and the rail under the list runs across all of it.
            final far =
                math.max(gutter, box.maxWidth - gutter - kColumnMaxWidth);
            return CustomScrollView(
              key: scrollKey,
              slivers: [
                // Level with the cover. With chapters, the list below
                // carries the page's bottom padding instead.
                SliverPadding(
                  padding: EdgeInsetsDirectional.fromSTEB(
                      gutter, 8, far, m.chapters.isEmpty ? 24 : 0),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      if (m.isAdult) ...[
                        _adultBanner(),
                        const SizedBox(height: 16),
                      ],
                      // ---- Genres (tap → browse that genre) ----
                      if (m.genres.isNotEmpty) ...[
                        _genres(pane: true),
                        const SizedBox(height: 8),
                      ],
                      // ---- Synopsis ----
                      if (m.description.isNotEmpty) ...[
                        _Synopsis(text: m.description),
                        const SizedBox(height: 22),
                      ],
                      // ---- Chapters ----
                      if (m.chapters.isEmpty)
                        MangaNoChapters(reason: m.unavailableReason),
                    ]),
                  ),
                ),
                if (m.chapters.isNotEmpty)
                  SliverPadding(
                    padding: EdgeInsetsDirectional.fromSTEB(gutter, 0, far, 24),
                    sliver: _chapterList(resume, readIds),
                  ),
                // ---- You may also like (the rail pads itself) ----
                SliverToBoxAdapter(child: _AlsoLikeRail(c: c)),
                const SliverToBoxAdapter(child: SizedBox(height: 72)),
              ],
            );
          }),
        ),
      ),
    );
  }

  /// Title, alternative title, status and the facts line. With [pane], for
  /// the tablet's start pane, where they are under the cover, not beside it.
  Widget _identity(DateTime? latestDate, {bool pane = false}) {
    final status = KiroPill(label: m.status, filled: true, onTap: null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(m.title,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: KiroText.headlineLg),
        if (m.altTitle.isNotEmpty && m.altTitle != m.title)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(m.altTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: kKiroCaption),
          ),
        if (m.status.isNotEmpty) ...[
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: pane ? _hug(status) : status,
          ),
        ],
        const SizedBox(height: 4),
        MetaLine([
          (m.type?.isNotEmpty ?? false) ? titleCaseWord(m.type!) : 'Manga',
          if (m.year != null && m.year! > 0) '${m.year}',
          if (m.chapters.isNotEmpty)
            m.chapters.length == 1
                ? '1 chapter'
                : '${m.chapters.length} chapters',
          if (latestDate != null) 'Updated ${mangaShortDate(latestDate)}',
        ], maxLines: 2),
      ],
    );
  }

  /// Resume (or start at the first chapter) and the latest chapter. Only
  /// for a title with chapters.
  Widget _readButtons(_Resume? resume) {
    return _ReadButtons(
      primary: resume?.chapter ?? ordered.first,
      resumed: resume != null,
      resumePage: resume?.pageIndex ?? 0,
      latest: ordered.last,
      onRead: (ch, page) => c.read(ch, pageIndex: page),
    );
  }

  /// Readlist / Comments / Share.
  Widget _actions(BuildContext context, String? readStatus) {
    return Row(
      children: [
        Expanded(
          child: _ActionButton(
            key: const ValueKey('manga-readlist-button'),
            icon: readStatus == null
                ? Icons.bookmark_add_outlined
                : readStatusIcon(readStatus),
            label:
                readStatus == null ? 'Readlist' : readStatusLabel(readStatus),
            onTap: () => showReadlistSheet(context, c),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ActionButton(
            key: const ValueKey('manga-comments-button'),
            icon: Icons.forum_outlined,
            label: 'Comments',
            onTap: () => _comments(context),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ActionButton(
            icon: Icons.share_outlined,
            label: 'Share',
            onTap: _share,
          ),
        ),
      ],
    );
  }

  /// The 18+ warning; a tap opens Settings at the 18+ switch.
  Widget _adultBanner() => AdultTitleBanner(
        key: const ValueKey('manga-adult-banner'),
        onTap: () {
          final open = mangaOpenAdultSettingsOverride;
          if (open != null) return open();
          Get.to(() => const SettingsView(focusAdultMode: true),
              binding: SettingsBinding());
        },
      );

  /// The genre pills side by side, each as wide as its label, wrapping when
  /// they run out of room: centred under the phone's centred column, from
  /// the start of the tablet's reading column with [pane].
  Widget _genres({bool pane = false}) {
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: pane ? WrapAlignment.start : WrapAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final g in m.genres)
            _hug(
                KiroPill(label: g, filled: true, onTap: () => _browseGenre(g))),
        ],
      ),
    );
  }

  /// [pill] no wider than its label. A [KiroPill] centres itself in the
  /// width it is given, which in a column is the whole line: on the phone
  /// that is how the status sits, and it stays. Genres always hug, so
  /// several sit side by side instead of one per line.
  Widget _hug(Widget pill) => IntrinsicWidth(child: pill);

  Widget _chapterList(_Resume? resume, Set<String> readIds) {
    return MangaChapterSection(
      key: chaptersKey,
      chapters: ordered,
      lastReadId: resume?.chapter.id,
      readIds: readIds,
      onRead: (ch) => c.read(ch,
          pageIndex: ch.id == resume?.chapter.id ? resume!.pageIndex : 0),
      downloads: c.downloads,
      onDownload: (ch) => c.download([ch]),
      onDownloadAll: c.downloadAll,
      downloadAllLocked: c.downloadAllLocked,
    );
  }
}

/// The tablet's start pane: the cover over the title and its actions.
///
/// One sliver that is at least as tall as the pane. While everything fits,
/// the cover takes the height the rest leaves and nothing scrolls; once it
/// does not fit with the cover at its shortest (split screen, the keyboard,
/// large text), the pane scrolls instead of overflowing.
///
/// The sliver measures its child before laying it out, so nothing in
/// [children] may be a `LayoutBuilder`.
class _StartPane extends StatelessWidget {
  final Widget cover;
  final List<Widget> children;
  const _StartPane({required this.cover, required this.children});

  @override
  Widget build(BuildContext context) {
    final gutter = pageGutter(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    return LayoutBuilder(builder: (context, box) {
      // The pane's width, 2:3 when there is room.
      final tallest = math.max(
        _kPaneCoverMinHeight,
        math.min(_kPaneCoverMaxHeight, (box.maxWidth - gutter * 2) * 1.5),
      );
      return CustomScrollView(
        // Not the route's primary scroll view: that is the end pane's.
        primary: false,
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(gutter, 8, gutter, bottom + 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flexible(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: _kPaneCoverMinHeight,
                        maxHeight: tallest,
                      ),
                      // It takes what the column has left, so it must not
                      // ask for a height of its own: the stack's only child
                      // is positioned, which makes the stack as tall as it
                      // is allowed and leaves the loaded cover's size out
                      // of the pane's measured height.
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: ClipRRect(
                              key: _kCoverKey,
                              borderRadius: BorderRadius.circular(12),
                              child: cover,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ...children,
                ],
              ),
            ),
          ),
        ],
      );
    });
  }
}

class _ReadButtons extends StatelessWidget {
  final MangaChapter primary;
  final bool resumed;
  final int resumePage;
  final MangaChapter latest;
  final void Function(MangaChapter ch, int pageIndex) onRead;
  const _ReadButtons({
    required this.primary,
    required this.resumed,
    required this.resumePage,
    required this.latest,
    required this.onRead,
  });

  @override
  Widget build(BuildContext context) {
    final readBtn = KiroPrimaryButton(
      onPressed: () => onRead(primary, resumePage),
      icon: resumed ? Icons.play_arrow : Icons.auto_stories,
      label: !resumed
          ? 'Start reading · ${chapterShortLabel(primary)}'
          : resumePage > 0
              ? 'Continue · ${chapterShortLabel(primary)} · p ${resumePage + 1}'
              : 'Continue · ${chapterShortLabel(primary)}',
    );
    // Only worth a second button when it goes somewhere else.
    final latestBtn = latest.id == primary.id
        ? null
        : KiroSecondaryButton(
            onPressed: () => onRead(latest, 0),
            icon: Icons.fiber_new_outlined,
            iconSize: 18,
            label: 'Latest · ${chapterShortLabel(latest)}',
          );
    // Side by side in a wide window of the one-column page. In the tablet's
    // start pane they are one over the other: it is too narrow for two
    // labels.
    if (!_twoPanes(context) && context.isTabletLayout && latestBtn != null) {
      return Row(
        children: [
          Expanded(flex: 3, child: readBtn),
          const SizedBox(width: 10),
          Expanded(flex: 2, child: latestBtn),
        ],
      );
    }
    return Column(
      children: [
        SizedBox(width: double.infinity, child: readBtn),
        if (latestBtn != null) ...[
          const SizedBox(height: 10),
          SizedBox(width: double.infinity, child: latestBtn),
        ],
      ],
    );
  }
}

/// "You may also like": a genre search on this title's top two genres
/// (shared with the manga home's session cache), minus the title itself.
/// Hidden when there's too little to show; a failed search shows a small
/// "Retry" line instead of vanishing for good.
class _AlsoLikeRail extends StatelessWidget {
  final MangaDetailController c;
  const _AlsoLikeRail({required this.c});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (c.alsoLikeFailed.value) {
        // The gutter the rail has when it loads.
        final side = _columnGutter(context);
        return Padding(
          key: const ValueKey('manga-also-like-retry'),
          padding: EdgeInsets.fromLTRB(side, 8, side, 0),
          child: Row(children: [
            const Expanded(
              child: Text('Couldn’t load suggestions.', style: kKiroCaption),
            ),
            TextButton(onPressed: c.loadAlsoLike, child: const Text('Retry')),
          ]),
        );
      }
      final items = c.alsoLike;
      if (items.isEmpty) return const SizedBox.shrink();
      return KeyedSubtree(
        key: const ValueKey('manga-also-like'),
        child: MangaRail(title: 'You may also like', items: items),
      );
    });
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _ActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: KiroTokens.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: KiroTokens.onSurface),
              const SizedBox(height: 4),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontFamily: KiroTokens.bodyFont,
                      color: KiroTokens.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Collapsible synopsis: four lines, then "More".
class _Synopsis extends StatefulWidget {
  final String text;
  const _Synopsis({required this.text});

  @override
  State<_Synopsis> createState() => _SynopsisState();
}

class _SynopsisState extends State<_Synopsis> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final style = KiroText.bodyMd.copyWith(height: 1.45);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'Synopsis'),
        LayoutBuilder(builder: (context, box) {
          final tp = TextPainter(
            text: TextSpan(text: widget.text, style: style),
            maxLines: 4,
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout(maxWidth: box.maxWidth);
          final overflows = tp.didExceedMaxLines;
          return GestureDetector(
            onTap: overflows ? () => setState(() => _open = !_open) : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  alignment: Alignment.topCenter,
                  child: Text(widget.text,
                      key: const ValueKey('manga-synopsis'),
                      style: style,
                      maxLines: _open ? null : 4,
                      overflow:
                          _open ? TextOverflow.visible : TextOverflow.ellipsis),
                ),
                if (overflows)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(_open ? 'Less' : 'More',
                        style: const TextStyle(
                            fontFamily: KiroTokens.bodyFont,
                            color: KiroTokens.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5)),
                  ),
              ],
            ),
          );
        }),
      ],
    );
  }
}

class _MangaDetailSkeleton extends StatelessWidget {
  const _MangaDetailSkeleton({this.seed});

  /// The tapped card's title and cover: drawn for real, where the page will
  /// draw them, so only the unknown parts are placeholders.
  final ({String title, String thumbnail})? seed;

  @override
  Widget build(BuildContext context) {
    Widget box(double? w, double h, {double radius = 6}) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: KiroTokens.surfaceContainer,
            borderRadius: BorderRadius.circular(radius),
          ),
        );
    if (_twoPanes(context)) {
      // The two panes the page will have, under the space of its app bar.
      // Lists that cannot scroll: a window too short cuts them off instead
      // of overflowing.
      final gutter = pageGutter(context);
      final top = MediaQuery.paddingOf(context).top + 56 + 8;
      return Shimmer.fromColors(
        baseColor: KiroTokens.surfaceContainer,
        highlightColor: KiroTokens.surfaceContainerHigh,
        child: TwoPane(
          startWidth: _kStartPaneWidth,
          gap: 0,
          start: ListView(
            primary: false,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(gutter, top, gutter, 0),
            children: [
              box(null, 320, radius: 12),
              const SizedBox(height: 16),
              box(null, 22),
              const SizedBox(height: 10),
              Align(alignment: Alignment.centerLeft, child: box(150, 12)),
              const SizedBox(height: 18),
              box(null, 48, radius: 24),
              const SizedBox(height: 10),
              box(null, 48, radius: 24),
            ],
          ),
          end: ListView(
            primary: false,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(gutter, top, gutter, 0),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: kColumnMaxWidth),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < 8; i++) ...[
                        box(null, 56, radius: 12),
                        const SizedBox(height: 8),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    // The phone page's own geometry: the hero under the status bar, the
    // back button where the app bar puts it, the cover and title beside.
    final top = MediaQuery.paddingOf(context).top;
    final side = _columnGutter(context);
    final title = seed?.title ?? '';
    final thumb = seed?.thumbnail ?? '';
    return Stack(
      children: [
        ListView(
          key: const ValueKey('manga-detail-skeleton'),
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          children: [
            SizedBox(
              height: top + 250,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (thumb.isNotEmpty)
                    ColorFiltered(
                      colorFilter: ColorFilter.mode(
                          Colors.black.withValues(alpha: 0.4),
                          BlendMode.darken),
                      child: MangaCover(
                          url: thumb,
                          memCacheWidth: 1200,
                          alignment: const Alignment(0, -0.4)),
                    )
                  else
                    const ColoredBox(color: KiroTokens.surfaceContainerLow),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [KiroTokens.background, Colors.transparent],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(side, 16, side, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: KiroTokens.borderSm,
                        child: SizedBox(
                          width: 110,
                          height: 165,
                          child: thumb.isNotEmpty
                              ? MangaCover(url: thumb, memCacheWidth: 500)
                              : box(110, 165, radius: 12),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (title.isNotEmpty)
                              Text(title,
                                  maxLines: 4,
                                  overflow: TextOverflow.ellipsis,
                                  style: KiroText.headlineLg)
                            else ...[
                              box(null, 20),
                              const SizedBox(height: 8),
                              box(140, 20),
                            ],
                            const SizedBox(height: 10),
                            box(76, 28, radius: 999),
                            const SizedBox(height: 10),
                            box(150, 12),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  box(null, 44, radius: 10),
                  const SizedBox(height: 10),
                  box(null, 44, radius: 10),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      for (var i = 0; i < 3; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(child: box(null, 56, radius: 10)),
                      ],
                    ],
                  ),
                  const SizedBox(height: 22),
                  box(96, 18),
                  const SizedBox(height: 10),
                  for (final f in const [1.0, 1.0, 0.92, 0.6]) ...[
                    FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: f,
                        child: box(null, 12)),
                    const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
          ],
        ),
        Positioned(
          top: top,
          left: KiroTokens.pageMargin - 4,
          height: kToolbarHeight,
          child: Center(
            child: KiroPageIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Back',
              onPressed: () => Navigator.maybePop(context),
            ),
          ),
        ),
      ],
    );
  }
}
