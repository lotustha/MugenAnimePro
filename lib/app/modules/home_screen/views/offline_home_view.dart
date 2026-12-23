import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/manga/manga_adult.dart';
import 'package:suraj_anime/app/data/manga/manga_downloads.dart';
import 'package:suraj_anime/app/data/manga/manga_local.dart';
import 'package:suraj_anime/app/data/manga/manga_shared.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/offline/offline_home_model.dart';
import 'package:suraj_anime/app/data/offline/offline_mode_policy.dart';
import 'package:suraj_anime/app/data/offline/offline_mode_service.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/modules/downloads/controllers/downloads_controller.dart'
    show confirmDeleteDownload;
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/adult_lock.dart';
import 'package:suraj_anime/app/utils/app_identity.dart';
import 'package:suraj_anime/app/views/views/adult_lock_guard.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/app/views/views/download_poster.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';

// The offline home, after the Stitch mock "Kiro — Offline Mode": a header
// with the mark and a search of downloaded titles, the connection status,
// filter chips with the storage used, "Downloaded anime" (one card per
// series, episodes with a remove button), "Saved manga", and its own
// three-tab bar. Nothing on it needs the internet: posters come from the
// image cache or are title tiles.

const _border = BorderSide(color: KiroTokens.outlineVariant);

/// Test seam: where a finished download opens from the offline home.
@visibleForTesting
void Function(DownloadItem item)? offlineHomePlayOverride;

/// Plays a finished download from the offline home. One of an 18+ title
/// stays closed while 18+ mode is off: said with the way to unlock, which
/// then plays it.
void playOfflineDownload(DownloadItem item) {
  if (downloadLocked(item)) {
    showAdultLockedNotice(onUnlocked: () => playOfflineDownload(item));
    return;
  }
  final open = offlineHomePlayOverride;
  if (open != null) return open(item);
  Get.toNamed(Routes.OFFLINE_PLAYER, arguments: item.key);
}

/// A tap on a download that is not finished, on the offline home, while
/// the network stands as [s]. Finishing it needs the network, which offline
/// is either missing or switched off; with one, a paused or failed download
/// is picked up again. One of an 18+ title stays where it is while 18+ mode
/// is off: said with the way to unlock, which then picks it up.
void finishOfflineDownload(
    OfflineModeState s, DownloadService downloads, DownloadItem item) {
  if (s.net == NetReach.down || (!s.manual && !s.backOnline)) {
    OfflineModeService.needsInternet(
        'Connect to the internet to finish this download.');
    return;
  }
  if (s.manual) {
    AppNotice.show(
      title: 'Offline mode is on',
      message: 'Turn it off to finish this download.',
      icon: Icons.cloud_off_outlined,
    );
    return;
  }
  if (item.status == DownloadStatus.paused ||
      item.status == DownloadStatus.failed) {
    if (downloadLocked(item)) {
      showAdultLockedNotice(onUnlocked: () => downloads.resume(item.key));
      return;
    }
    downloads.resume(item.key);
  }
}

/// `divide-outline-variant/60` and `surface-container-low/60`.
const Color _divider = Color(0x99434655);
const Color _panel = Color(0x99181C22);

TextStyle _tab(TextStyle s) => s.copyWith(fontFeatures: KiroText.tabular);

// ════════════════════════════════════════════════════════════ live shell

/// The whole offline home, fed live from the download services. The home
/// shell shows it in place of the online home while [mode] says offline.
class OfflineHome extends StatefulWidget {
  final OfflineModeService mode;
  const OfflineHome({super.key, required this.mode});

  @override
  State<OfflineHome> createState() => _OfflineHomeState();
}

class _OfflineHomeState extends State<OfflineHome> {
  final _search = TextEditingController();
  bool _searchOpen = false;
  String _query = '';

  /// The Anime chip (the All chip clears it). The Manga chip is the Saved
  /// Manga tab, so the bar and the chips always agree.
  bool _animeOnly = false;

  OfflineModeService get _mode => widget.mode;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    setState(() {
      _searchOpen = !_searchOpen;
      if (!_searchOpen) {
        _search.clear();
        _query = '';
      }
    });
  }

  void _selectFilter(OfflineFilter f) {
    switch (f) {
      case OfflineFilter.manga:
        _mode.offlineTab.value = OfflineModeService.tabManga;
      case OfflineFilter.all:
      case OfflineFilter.anime:
        setState(() => _animeOnly = f == OfflineFilter.anime);
        _mode.offlineTab.value = OfflineModeService.tabDownloads;
    }
  }

  void _selectTab(int i) {
    if (i == OfflineModeService.tabDownloads) {
      setState(() => _animeOnly = false);
    }
    _mode.offlineTab.value = i;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KiroTokens.surface,
      body: Column(
        children: [
          OfflineHeader(
            searchOpen: _searchOpen,
            onSearch: _toggleSearch,
            search: _searchOpen
                ? OfflineSearchField(
                    controller: _search,
                    onChanged: (v) => setState(() => _query = v),
                  )
                : null,
          ),
          Expanded(
            // The header already sits under the status bar.
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: Obx(() {
                final tab = _mode.offlineTab.value;
                if (tab == OfflineModeService.tabStorage) {
                  return _StorageLive(mode: _mode);
                }
                return _DownloadsLive(
                  mode: _mode,
                  query: _query,
                  filter: tab == OfflineModeService.tabManga
                      ? OfflineFilter.manga
                      : (_animeOnly ? OfflineFilter.anime : OfflineFilter.all),
                  onFilter: _selectFilter,
                );
              }),
            ),
          ),
        ],
      ),
      bottomNavigationBar: Obx(() => OfflineNavBar(
            index: _mode.offlineTab.value,
            onTap: _selectTab,
          )),
    );
  }
}

/// Which downloads read "Watched": the ones played to the end.
///
/// Not the watch history. Both players add an episode to it the moment it
/// starts (it is the "last played" record resume and Continue read), so an
/// episode opened online and left after 35 seconds read as watched here.
bool Function(DownloadItem) offlineWatchedLookup() {
  if (!Get.isRegistered<DownloadService>()) return (_) => false;
  final downloads = Get.find<DownloadService>();
  return (item) => downloads.watchedToEnd(item.key);
}

List<MangaDlTitle> _storedManga() => Get.isRegistered<MangaDownloads>()
    ? Get.find<MangaDownloads>().titles()
    : const [];

/// [buildOfflineHome] from what the viewer is shown, so a title the 18+ lock
/// hides is in no section, search or count. Only the storage figures count
/// everything on the device. Read in an Obx it follows the downloads, the
/// manga index and the lock.
OfflineHomeModel _shownModel(
  DownloadService downloads, {
  required WatchSpotOf spotOf,
  required WatchedOf watchedOf,
  String query = '',
}) {
  followMangaAdultLock();
  final stored = _storedManga();
  return buildOfflineHome(
    items: downloads.shownItems,
    manga: mangaShown(stored, (t) => t.slug),
    storedItems: downloads.items,
    storedManga: stored,
    spotOf: spotOf,
    watchedOf: watchedOf,
    query: query,
  );
}

/// How many downloads [_shownModel] leaves out: episodes and chapters.
int _hiddenDownloads(DownloadService downloads) =>
    downloads.hiddenCount + hiddenMangaChapters();

class _DownloadsLive extends StatelessWidget {
  final OfflineModeService mode;
  final String query;
  final OfflineFilter filter;
  final ValueChanged<OfflineFilter> onFilter;

  const _DownloadsLive({
    required this.mode,
    required this.query,
    required this.filter,
    required this.onFilter,
  });

  @override
  Widget build(BuildContext context) {
    final downloads = Get.find<DownloadService>();
    return Obx(() {
      // Items for the lists, the rev for "14m left" after playback, the
      // manga index through titles().
      downloads.watchProgressRev.value;
      final model = _shownModel(
        downloads,
        spotOf: downloads.watchPosition,
        watchedOf: offlineWatchedLookup(),
        query: query,
      );
      return OfflineDownloadsBody(
        model: model,
        hiddenCount: _hiddenDownloads(downloads),
        filter: filter,
        query: query,
        banner: OfflineStatusLive(mode: mode),
        onFilter: onFilter,
        onPlay: playOfflineDownload,
        onUnfinished: (item) =>
            finishOfflineDownload(mode.state.value, downloads, item),
        onRemove: (item) => confirmDeleteDownload(item, downloads: downloads),
        onOpenManga: _openManga,
      );
    });
  }

  static void _openManga(OfflineManga m) {
    final local =
        Get.isRegistered<MangaLocal>() ? Get.find<MangaLocal>() : null;
    final position = local?.localPosition(m.slug);
    final target = mangaOpenTarget(
      m.title,
      positionChapterId: position?.chapterId,
      positionPage: position?.page,
      lastChapterId: local?.lastChapter(m.slug),
    );
    if (target == null) return;
    // Always a saved chapter (mangaOpenTarget): free, like every download.
    openMangaReader(
      downloaded: true,
      chapterId: target.chapterId,
      title: m.name,
      chapterTitle: target.chapterTitle,
      slug: m.slug,
      pageIndex: target.page,
      thumbnail: m.thumbnail.isEmpty ? null : m.thumbnail,
    );
  }
}

class _StorageLive extends StatelessWidget {
  final OfflineModeService mode;
  const _StorageLive({required this.mode});

  @override
  Widget build(BuildContext context) {
    final downloads = Get.find<DownloadService>();
    return Obx(() {
      final model = _shownModel(
        downloads,
        spotOf: (_) => null,
        watchedOf: (_) => false,
      );
      return OfflineStorageTab(
        model: model,
        hiddenCount: _hiddenDownloads(downloads),
        manual: mode.state.value.manual,
        onManual: mode.setManual,
        onManage: () => Get.toNamed(Routes.DOWNLOADS),
      );
    });
  }
}

/// The status card, live: "You're offline · Retry", "Offline mode is on ·
/// Go online", or -- when the network comes back -- "Back online · Go to
/// home".
class OfflineStatusLive extends StatelessWidget {
  final OfflineModeService mode;
  const OfflineStatusLive({super.key, required this.mode});

  @override
  Widget build(BuildContext context) {
    return Obx(() => OfflineStatusBanner(
          bar: barFor(mode.state.value) ?? OfflineBar.offline,
          onRetry: _retry,
          onGoOnline: () => mode.setManual(false),
          onGoHome: mode.goOnline,
        ));
  }

  Future<void> _retry() async {
    final online = await mode.retry();
    if (online) return;
    AppNotice.show(
      title: 'Still offline',
      message: 'Your downloads and saved manga work without internet.',
      icon: Icons.cloud_off_outlined,
    );
  }
}

// ════════════════════════════════════════════════════════════════ header

/// `header`: the mark and the name, the search button; the search field
/// under them while it is open.
class OfflineHeader extends StatelessWidget {
  final bool searchOpen;
  final VoidCallback onSearch;
  final Widget? search;

  const OfflineHeader({
    super.key,
    required this.searchOpen,
    required this.onSearch,
    this.search,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: KiroTokens.surfaceContainerLowest95,
        border: Border(bottom: _border),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: KiroTokens.pageMargin, vertical: KiroTokens.gutterMd),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const _HeaderMark(),
                  const SizedBox(width: KiroTokens.gutterSm),
                  const Text(kAppName, style: KiroText.headlineMd),
                  const Spacer(),
                  _IconSquare(
                    icon: searchOpen ? Icons.close : Icons.search,
                    label: searchOpen
                        ? 'Close search'
                        : 'Search downloaded titles',
                    onTap: onSearch,
                  ),
                ],
              ),
              if (search != null) ...[
                const SizedBox(height: KiroTokens.gutterMd),
                search!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// `button-icon`: 36 square, `surface-container`, hairline border.
class _IconSquare extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _IconSquare(
      {required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: KiroTokens.surfaceContainer,
        shape: const RoundedRectangleBorder(
            borderRadius: KiroTokens.borderSm, side: _border),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          highlightColor: KiroTokens.surfaceContainerHigh,
          splashColor: Colors.transparent,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Icon(icon, size: 20, color: KiroTokens.onSurface),
          ),
        ),
      ),
    );
  }
}

/// The search of downloaded titles, under the header row.
class OfflineSearchField extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  const OfflineSearchField(
      {super.key, required this.controller, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    const outline = OutlineInputBorder(
        borderRadius: KiroTokens.borderSm, borderSide: _border);
    return SizedBox(
      height: 40,
      child: TextField(
        key: const ValueKey('offline-search'),
        controller: controller,
        autofocus: true,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        style: KiroText.bodyMd,
        cursorColor: KiroTokens.tertiary,
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: KiroTokens.surfaceContainer,
          hintText: 'Search downloaded titles',
          hintStyle:
              KiroText.bodyMd.copyWith(color: KiroTokens.onSurfaceVariant),
          prefixIcon: const Icon(Icons.search,
              size: 18, color: KiroTokens.onSurfaceVariant),
          contentPadding: const EdgeInsets.symmetric(
              horizontal: KiroTokens.gutterMd, vertical: 10),
          border: outline,
          enabledBorder: outline,
          focusedBorder: const OutlineInputBorder(
            borderRadius: KiroTokens.borderSm,
            borderSide: BorderSide(color: KiroTokens.tertiary, width: 2),
          ),
        ),
      ),
    );
  }
}

/// The mock's 28 x 20 header mark: the blue half sun, the light horizon
/// and the K, from its SVG (view box 28 x 20).
class _HeaderMark extends StatelessWidget {
  const _HeaderMark();

  @override
  Widget build(BuildContext context) {
    return const ExcludeSemantics(
      child: SizedBox(
        width: 28,
        height: 20,
        child: CustomPaint(painter: _HeaderMarkPainter()),
      ),
    );
  }
}

class _HeaderMarkPainter extends CustomPainter {
  const _HeaderMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 28;
    // M2 17 C2 10.37 7.37 5 14 5 C20.63 5 26 10.37 26 17 (filled, closed).
    final sun = Path()
      ..moveTo(2 * s, 17 * s)
      ..cubicTo(2 * s, 10.3726 * s, 7.37258 * s, 5 * s, 14 * s, 5 * s)
      ..cubicTo(20.6274 * s, 5 * s, 26 * s, 10.3726 * s, 26 * s, 17 * s)
      ..close();
    canvas.drawPath(sun, Paint()..color = KiroTokens.primaryContainer);
    // M1 17.5 H27, 1.5 wide, round caps.
    canvas.drawLine(
      Offset(1 * s, 17.5 * s),
      Offset(27 * s, 17.5 * s),
      Paint()
        ..color = KiroTokens.tertiary
        ..strokeWidth = 1.5 * s
        ..strokeCap = StrokeCap.round,
    );
    // The M (the mark's polygon at this size).
    final k = Path()
      ..moveTo(11.188 * s, 14.5 * s)
      ..lineTo(11.188 * s, 9.5 * s)
      ..lineTo(12.562 * s, 9.5 * s)
      ..lineTo(14 * s, 11.875 * s)
      ..lineTo(15.438 * s, 9.5 * s)
      ..lineTo(16.812 * s, 9.5 * s)
      ..lineTo(16.812 * s, 14.5 * s)
      ..lineTo(15.5 * s, 14.5 * s)
      ..lineTo(15.5 * s, 11.75 * s)
      ..lineTo(14.344 * s, 13.625 * s)
      ..lineTo(13.656 * s, 13.625 * s)
      ..lineTo(12.5 * s, 11.75 * s)
      ..lineTo(12.5 * s, 14.5 * s)
      ..close();
    canvas.drawPath(k, Paint()..color = KiroTokens.onPrimaryContainer);
  }

  @override
  bool shouldRepaint(_HeaderMarkPainter oldDelegate) => false;
}

// ════════════════════════════════════════════════════════════ status card

/// "Offline connection status": the icon square, the two lines and the
/// action. Apart from the service, so tests can draw each state.
class OfflineStatusBanner extends StatefulWidget {
  final OfflineBar bar;
  final Future<void> Function() onRetry;
  final VoidCallback onGoOnline;
  final VoidCallback onGoHome;

  const OfflineStatusBanner({
    super.key,
    required this.bar,
    required this.onRetry,
    required this.onGoOnline,
    required this.onGoHome,
  });

  @override
  State<OfflineStatusBanner> createState() => _OfflineStatusBannerState();
}

class _OfflineStatusBannerState extends State<OfflineStatusBanner> {
  bool _checking = false;

  Future<void> _retry() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      await widget.onRetry();
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (IconData icon, String title, String body, IconData actionIcon,
        String action, VoidCallback onTap) = switch (widget.bar) {
      OfflineBar.offline => (
          Icons.cloud_off_outlined,
          "You're offline",
          'Showing saved episodes and manga.',
          Icons.refresh,
          _checking ? 'Checking...' : 'Retry',
          _retry,
        ),
      OfflineBar.manual => (
          Icons.cloud_off_outlined,
          'Offline mode is on',
          'Showing saved episodes and manga.',
          Icons.wifi,
          'Go online',
          widget.onGoOnline,
        ),
      OfflineBar.backOnline => (
          Icons.wifi,
          'Back online',
          'Everything is available again.',
          Icons.arrow_forward,
          'Go to home',
          widget.onGoHome,
        ),
    };
    return Semantics(
      container: true,
      label: 'Offline connection status',
      child: Container(
        padding: const EdgeInsets.all(KiroTokens.gutterMd),
        decoration: BoxDecoration(
          color: KiroTokens.surfaceContainer,
          borderRadius: KiroTokens.borderMd,
          border: Border.fromBorderSide(_border),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: KiroTokens.surfaceContainerHigh,
                borderRadius: KiroTokens.borderSm,
                border: Border.fromBorderSide(_border),
              ),
              child: Icon(icon, size: 20, color: KiroTokens.tertiary),
            ),
            const SizedBox(width: KiroTokens.gutterMd),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KiroText.titleMd
                        .copyWith(fontFamily: KiroTokens.displayFont),
                  ),
                  const SizedBox(height: KiroTokens.gutterXs),
                  Text(
                    body,
                    style: KiroText.bodySm
                        .copyWith(color: KiroTokens.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(width: KiroTokens.gutterMd),
            _SecondaryButton(
              key: const ValueKey('offline-status-action'),
              icon: actionIcon,
              label: action,
              onTap: onTap,
            ),
          ],
        ),
      ),
    );
  }
}

/// `button-secondary`.
class _SecondaryButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _SecondaryButton(
      {super.key, required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: KiroTokens.surfaceContainerHigh,
      shape: const RoundedRectangleBorder(
          borderRadius: KiroTokens.borderSm, side: _border),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        highlightColor: KiroTokens.surfaceContainerHighest,
        splashColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: KiroTokens.gutterMd, vertical: KiroTokens.gutterSm),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: KiroTokens.onSurface),
              const SizedBox(width: KiroTokens.gutterXs),
              Text(label, style: KiroText.labelMd),
            ],
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════ downloads tab

/// The Downloads (and Saved Manga) tab, drawn from an [OfflineHomeModel]:
/// the status card, the chips and the storage used, "Downloaded anime",
/// "Saved manga". Lazy: the series cards and manga rows are built as they
/// scroll in.
class OfflineDownloadsBody extends StatelessWidget {
  final OfflineHomeModel model;
  final OfflineFilter filter;
  final String query;
  final Widget banner;
  final ValueChanged<OfflineFilter> onFilter;
  final ValueChanged<DownloadItem> onPlay;
  final ValueChanged<DownloadItem> onUnfinished;
  final ValueChanged<DownloadItem> onRemove;
  final ValueChanged<OfflineManga> onOpenManga;

  /// How many downloads the 18+ lock keeps out of [model]. Said in one line
  /// at the end: offline there is no other way to the phone's lock.
  final int hiddenCount;

  const OfflineDownloadsBody({
    super.key,
    required this.model,
    required this.filter,
    required this.banner,
    required this.onFilter,
    required this.onPlay,
    required this.onUnfinished,
    required this.onRemove,
    required this.onOpenManga,
    this.query = '',
    this.hiddenCount = 0,
  });

  static const _gapSection = SliverToBoxAdapter(
      child: SizedBox(height: KiroTokens.gutterXl));
  static const _gapHeader =
      SliverToBoxAdapter(child: SizedBox(height: KiroTokens.gutterMd));

  @override
  Widget build(BuildContext context) {
    final slivers = <Widget>[
      SliverToBoxAdapter(child: banner),
      _gapSection,
    ];
    if (!model.hasAnything) {
      slivers.add(SliverToBoxAdapter(
        child: OfflineEmptyCard(
          key: const ValueKey('offline-empty'),
          icon: Icons.download_for_offline_outlined,
          title: hiddenCount > 0 ? 'Nothing to show here' : 'No downloads yet',
          body: 'Episodes and manga chapters you download show up here '
              'and open without internet.',
        ),
      ));
    } else {
      slivers.add(SliverToBoxAdapter(
        child: _ChipsRow(
            filter: filter, used: model.usedLabel, onFilter: onFilter),
      ));
      final showAnime = model.showsAnime(filter) &&
          (model.series.isNotEmpty || filter == OfflineFilter.anime);
      final showManga = model.showsManga(filter) &&
          (model.manga.isNotEmpty || filter == OfflineFilter.manga);
      if (!showAnime && !showManga) {
        slivers
          ..add(_gapSection)
          ..add(SliverToBoxAdapter(child: _noMatch(query)));
      }
      if (showAnime) {
        slivers
          ..add(_gapSection)
          ..add(SliverToBoxAdapter(
            child: _SectionHeader(
              title: 'Downloaded anime',
              count: model.animeCountLabel,
              countColor: KiroTokens.tertiary,
            ),
          ))
          ..add(_gapHeader);
        if (model.series.isEmpty) {
          slivers.add(SliverToBoxAdapter(
            child: query.trim().isNotEmpty
                ? _noMatch(query)
                : const OfflineEmptyCard(
                    icon: Icons.movie_outlined,
                    title: 'No downloaded anime',
                    body: 'Episodes you download play here without '
                        'internet.',
                  ),
          ));
        } else {
          slivers.add(SliverList.separated(
            itemCount: model.series.length,
            separatorBuilder: (_, __) =>
                const SizedBox(height: KiroTokens.gutterMd),
            itemBuilder: (_, i) {
              final s = model.series[i];
              return OfflineSeriesCard(
                key: ValueKey('offline-series-${s.id}'),
                series: s,
                initiallyExpanded: i == 0,
                onPlay: onPlay,
                onUnfinished: onUnfinished,
                onRemove: onRemove,
              );
            },
          ));
        }
      }
      if (showManga) {
        final rows = (model.manga.length + 1) ~/ 2;
        slivers
          ..add(_gapSection)
          ..add(SliverToBoxAdapter(
            child: _SectionHeader(
              title: 'Saved manga',
              count: model.mangaCountLabel,
              countColor: KiroTokens.onSurfaceVariant,
            ),
          ))
          ..add(_gapHeader);
        if (model.manga.isEmpty) {
          slivers.add(SliverToBoxAdapter(
            child: query.trim().isNotEmpty
                ? _noMatch(query)
                : const OfflineEmptyCard(
                    icon: Icons.menu_book_outlined,
                    title: 'No saved manga',
                    body: 'Chapters you download open here without '
                        'internet.',
                  ),
          ));
        } else {
          slivers.add(SliverList.separated(
            itemCount: rows,
            separatorBuilder: (_, __) =>
                const SizedBox(height: KiroTokens.gutterMd),
            itemBuilder: (_, r) {
              final a = model.manga[r * 2];
              final b =
                  r * 2 + 1 < model.manga.length ? model.manga[r * 2 + 1] : null;
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                        child: OfflineMangaTile(
                            manga: a, onTap: () => onOpenManga(a))),
                    const SizedBox(width: KiroTokens.gutterMd),
                    Expanded(
                      child: b == null
                          ? const SizedBox.shrink()
                          : OfflineMangaTile(
                              manga: b, onTap: () => onOpenManga(b)),
                    ),
                  ],
                ),
              );
            },
          ));
        }
      }
    }
    if (hiddenCount > 0) {
      slivers
        ..add(_gapSection)
        ..add(SliverToBoxAdapter(child: AdultHiddenNote(count: hiddenCount)));
    }
    return CustomScrollView(
      key: const PageStorageKey('offline-downloads'),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(KiroTokens.pageMargin,
              KiroTokens.gutterMd, KiroTokens.pageMargin, KiroTokens.gutterXl),
          sliver: SliverMainAxisGroup(slivers: slivers),
        ),
      ],
    );
  }

  static Widget _noMatch(String query) => OfflineEmptyCard(
        key: const ValueKey('offline-no-match'),
        icon: Icons.search_off,
        title: 'Nothing matches',
        body: query.trim().isEmpty
            ? 'Try another filter.'
            : 'No downloaded title matches “${query.trim()}”.',
      );
}

class _ChipsRow extends StatelessWidget {
  final OfflineFilter filter;
  final String used;
  final ValueChanged<OfflineFilter> onFilter;
  const _ChipsRow(
      {required this.filter, required this.used, required this.onFilter});

  static const _labels = {
    OfflineFilter.all: 'All',
    OfflineFilter.anime: 'Anime',
    OfflineFilter.manga: 'Manga',
  };

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final f in OfflineFilter.values) ...[
                  if (f != OfflineFilter.all)
                    const SizedBox(width: KiroTokens.gutterSm),
                  OfflineFilterChip(
                    label: _labels[f]!,
                    selected: f == filter,
                    onTap: () => onFilter(f),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(width: KiroTokens.gutterSm),
        Text(
          used,
          style: _tab(
              KiroText.labelSm.copyWith(color: KiroTokens.onSurfaceVariant)),
        ),
      ],
    );
  }
}

/// `chip-filter-selected` / `chip-action`: inverse fill when selected,
/// `surface-container` with a hairline otherwise.
class OfflineFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const OfflineFilterChip(
      {super.key,
      required this.label,
      required this.selected,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? KiroTokens.inverseSurface
            : KiroTokens.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: KiroTokens.borderSm,
          side: selected ? BorderSide.none : _border,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          highlightColor: KiroTokens.surfaceContainerHigh,
          splashColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: KiroTokens.gutterMd,
                vertical: KiroTokens.gutterSm),
            child: Text(
              label,
              style: KiroText.labelMd.copyWith(
                color: selected
                    ? KiroTokens.inverseOnSurface
                    : KiroTokens.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String count;
  final Color countColor;
  const _SectionHeader(
      {required this.title, required this.count, required this.countColor});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(
          child: Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: KiroText.sectionTitle),
        ),
        Text(count, style: _tab(KiroText.labelSm.copyWith(color: countColor))),
      ],
    );
  }
}

/// One series: the header (cover, title, badge, count, chevron) that opens
/// and closes it, and its episodes.
class OfflineSeriesCard extends StatefulWidget {
  final OfflineSeries series;
  final bool initiallyExpanded;
  final ValueChanged<DownloadItem> onPlay;
  final ValueChanged<DownloadItem> onUnfinished;
  final ValueChanged<DownloadItem> onRemove;

  const OfflineSeriesCard({
    super.key,
    required this.series,
    required this.initiallyExpanded,
    required this.onPlay,
    required this.onUnfinished,
    required this.onRemove,
  });

  @override
  State<OfflineSeriesCard> createState() => _OfflineSeriesCardState();
}

class _OfflineSeriesCardState extends State<OfflineSeriesCard> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final s = widget.series;
    return Container(
      decoration: BoxDecoration(
        color: KiroTokens.surfaceContainer,
        borderRadius: KiroTokens.borderMd,
        border: Border.fromBorderSide(_border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              highlightColor: KiroTokens.surfaceContainerHigh,
              splashColor: Colors.transparent,
              child: Semantics(
                expanded: _expanded,
                child: Padding(
                  padding: const EdgeInsets.all(KiroTokens.gutterMd),
                  child: Row(
                    children: [
                      _Thumb(
                        url: s.posterUrl,
                        title: s.title,
                        width: 64,
                        height: 48,
                      ),
                      const SizedBox(width: KiroTokens.gutterMd),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    s.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: KiroText.titleMd,
                                  ),
                                ),
                                const SizedBox(width: KiroTokens.gutterXs),
                                _Badge(badge: s.badge),
                              ],
                            ),
                            const SizedBox(height: KiroTokens.gutterXs),
                            Text(
                              s.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _tab(KiroText.bodySm.copyWith(
                                  color: KiroTokens.onSurfaceVariant)),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: KiroTokens.gutterMd),
                      Icon(
                        _expanded ? Icons.expand_less : Icons.expand_more,
                        size: 20,
                        color: KiroTokens.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_expanded)
            DecoratedBox(
              decoration: const BoxDecoration(
                color: _panel,
                border: Border(top: _border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < s.episodes.length; i++) ...[
                    if (i > 0) const Divider(height: 1, color: _divider),
                    _EpisodeRow(
                      key: ValueKey('offline-ep-${s.episodes[i].item.key}'),
                      series: s.title,
                      episode: s.episodes[i],
                      onPlay: widget.onPlay,
                      onUnfinished: widget.onUnfinished,
                      onRemove: widget.onRemove,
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

class _Badge extends StatelessWidget {
  final OfflineBadge badge;
  const _Badge({required this.badge});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: KiroTokens.surfaceContainerHigh,
        borderRadius: KiroTokens.borderXs,
        border: Border.fromBorderSide(_border),
      ),
      child: Text(
        badge.label,
        style: KiroText.labelSm.copyWith(
          color: badge == OfflineBadge.dub
              ? KiroTokens.onSurface
              : KiroTokens.tertiary,
        ),
      ),
    );
  }
}

class _EpisodeRow extends StatelessWidget {
  final String series;
  final OfflineEpisode episode;
  final ValueChanged<DownloadItem> onPlay;
  final ValueChanged<DownloadItem> onUnfinished;
  final ValueChanged<DownloadItem> onRemove;

  const _EpisodeRow({
    super.key,
    required this.series,
    required this.episode,
    required this.onPlay,
    required this.onUnfinished,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final e = episode;
    // The play square: blue while there is something left to watch, quiet
    // once watched, a download glyph while the file is not finished.
    final bool loud = e.playable && !e.watched;
    final epLabel = e.title.split(' · ').first;
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: KiroTokens.gutterMd, vertical: KiroTokens.gutterSm),
      child: Row(
        children: [
          Expanded(
            child: Material(
              type: MaterialType.transparency,
              borderRadius: KiroTokens.borderXs,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () =>
                    e.playable ? onPlay(e.item) : onUnfinished(e.item),
                splashColor: Colors.transparent,
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: loud
                            ? KiroTokens.primaryContainer
                            : KiroTokens.surfaceContainerHigh,
                        borderRadius: KiroTokens.borderSm,
                        border: loud ? null : Border.fromBorderSide(_border),
                      ),
                      child: Icon(
                        e.playable ? Icons.play_arrow : Icons.downloading,
                        size: 16,
                        color: loud
                            ? KiroTokens.onPrimaryContainer
                            : (e.playable
                                ? KiroTokens.onSurface
                                : KiroTokens.onSurfaceVariant),
                      ),
                    ),
                    const SizedBox(width: KiroTokens.gutterMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            e.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _tab(KiroText.bodyMd),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            e.status,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _tab(KiroText.bodySm.copyWith(
                                color: KiroTokens.onSurfaceVariant)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: KiroTokens.gutterMd),
          Semantics(
            button: true,
            label: 'Remove $series $epLabel',
            excludeSemantics: true,
            child: Material(
              type: MaterialType.transparency,
              borderRadius: KiroTokens.borderXs,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('offline-remove-${e.item.key}'),
                onTap: () => onRemove(e.item),
                highlightColor: KiroTokens.surfaceContainerHigh,
                splashColor: Colors.transparent,
                child: const SizedBox(
                  width: 32,
                  height: 32,
                  child: Icon(Icons.delete_outline,
                      size: 18, color: KiroTokens.onSurfaceVariant),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A cover in its box: rounded 4, hairline border, from the cache only.
class _Thumb extends StatelessWidget {
  final String url;
  final String title;
  final double width;
  final double height;
  final Alignment alignment;
  const _Thumb({
    required this.url,
    required this.title,
    required this.width,
    required this.height,
    this.alignment = Alignment.center,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: KiroTokens.borderXs,
        border: Border.fromBorderSide(_border),
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(3)),
        child: DownloadPoster(
          url: url,
          title: title,
          width: width - 2,
          height: height - 2,
          alignment: alignment,
        ),
      ),
    );
  }
}

/// One saved manga title: cover, title, chapter range, size. Opens the
/// reader on its saved pages.
class OfflineMangaTile extends StatelessWidget {
  final OfflineManga manga;
  final VoidCallback onTap;
  const OfflineMangaTile({super.key, required this.manga, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      key: ValueKey('offline-manga-${manga.slug}'),
      color: KiroTokens.surfaceContainer,
      shape: const RoundedRectangleBorder(
          borderRadius: KiroTokens.borderMd, side: _border),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        highlightColor: KiroTokens.surfaceContainerHigh,
        splashColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.all(KiroTokens.gutterSm),
          child: Row(
            children: [
              _Thumb(
                url: manga.thumbnail,
                title: manga.name,
                width: 48,
                height: 64,
                alignment: Alignment.topCenter,
              ),
              const SizedBox(width: KiroTokens.gutterSm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(manga.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KiroText.titleMd),
                    const SizedBox(height: KiroTokens.gutterXs),
                    Text(manga.chapters,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _tab(KiroText.bodySm
                            .copyWith(color: KiroTokens.onSurfaceVariant))),
                    const SizedBox(height: KiroTokens.gutterXs),
                    Text(manga.size,
                        style: _tab(KiroText.labelSm
                            .copyWith(color: KiroTokens.tertiary))),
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

/// A section with nothing in it, in the status card's shape.
class OfflineEmptyCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  const OfflineEmptyCard(
      {super.key, required this.icon, required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(KiroTokens.gutterMd),
      decoration: BoxDecoration(
        color: KiroTokens.surfaceContainer,
        borderRadius: KiroTokens.borderMd,
        border: Border.fromBorderSide(_border),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: KiroTokens.surfaceContainerHigh,
              borderRadius: KiroTokens.borderSm,
              border: Border.fromBorderSide(_border),
            ),
            child: Icon(icon, size: 20, color: KiroTokens.onSurfaceVariant),
          ),
          const SizedBox(width: KiroTokens.gutterMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: KiroText.titleMd),
                const SizedBox(height: KiroTokens.gutterXs),
                Text(body,
                    style: KiroText.bodySm
                        .copyWith(color: KiroTokens.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════ storage tab

/// The Storage tab: what the downloads take, the Offline mode switch and the
/// way to the full Downloads page. The mock names the tab but draws no page
/// for it; this is built from the mock's own cards and rows.
class OfflineStorageTab extends StatelessWidget {
  final OfflineHomeModel model;
  final bool manual;
  final ValueChanged<bool> onManual;
  final VoidCallback onManage;

  /// How many downloads the 18+ lock keeps out of the counts here. The bytes
  /// include them, so the line that says so stands under the figures.
  final int hiddenCount;

  const OfflineStorageTab({
    super.key,
    required this.model,
    required this.manual,
    required this.onManual,
    required this.onManage,
    this.hiddenCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    final eps = model.episodeCount;
    final chapters = model.manga.fold(0, (s, m) => s + m.title.saved);
    final muted = KiroText.bodySm.copyWith(color: KiroTokens.onSurfaceVariant);
    return ListView(
      padding: const EdgeInsets.fromLTRB(KiroTokens.pageMargin,
          KiroTokens.gutterMd, KiroTokens.pageMargin, KiroTokens.gutterXl),
      children: [
        _SectionHeader(
          title: 'Storage',
          count: model.usedLabel,
          countColor: KiroTokens.tertiary,
        ),
        const SizedBox(height: KiroTokens.gutterMd),
        _Card(children: [
          _StorageRow(
            icon: Icons.movie_outlined,
            title: 'Anime episodes',
            subtitle: '$eps ${eps == 1 ? 'episode' : 'episodes'} · '
                '${model.series.length} series',
            trailing: offlineBytes(model.animeBytes),
            mutedStyle: muted,
          ),
          _StorageRow(
            icon: Icons.menu_book_outlined,
            title: 'Manga chapters',
            subtitle: '$chapters ${chapters == 1 ? 'chapter' : 'chapters'} · '
                '${model.manga.length} series',
            trailing: offlineBytes(model.mangaBytes),
            mutedStyle: muted,
          ),
        ]),
        if (hiddenCount > 0) ...[
          const SizedBox(height: KiroTokens.gutterMd),
          AdultHiddenNote(count: hiddenCount),
        ],
        const SizedBox(height: KiroTokens.gutterXl),
        _Card(children: [
          InkWell(
            key: const ValueKey('offline-mode-switch-row'),
            onTap: () => onManual(!manual),
            child: Padding(
              padding: const EdgeInsets.all(KiroTokens.gutterMd),
              child: Row(
                children: [
                  const _IconBox(icon: Icons.cloud_off_outlined),
                  const SizedBox(width: KiroTokens.gutterMd),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Offline mode', style: KiroText.titleMd),
                        const SizedBox(height: KiroTokens.gutterXs),
                        Text('Watch downloads only, no data used',
                            style: muted),
                      ],
                    ),
                  ),
                  Switch(
                    value: manual,
                    onChanged: onManual,
                    activeTrackColor: KiroTokens.primaryContainer,
                    activeThumbColor: KiroTokens.onPrimaryContainer,
                    inactiveTrackColor: KiroTokens.surfaceContainerHigh,
                    inactiveThumbColor: KiroTokens.outline,
                    trackOutlineColor:
                        const WidgetStatePropertyAll(KiroTokens.outlineVariant),
                  ),
                ],
              ),
            ),
          ),
          InkWell(
            key: const ValueKey('offline-manage-downloads'),
            onTap: onManage,
            child: Padding(
              padding: const EdgeInsets.all(KiroTokens.gutterMd),
              child: Row(
                children: [
                  const _IconBox(icon: Icons.download_done),
                  const SizedBox(width: KiroTokens.gutterMd),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Manage downloads',
                            style: KiroText.titleMd),
                        const SizedBox(height: KiroTokens.gutterXs),
                        Text('Every episode and chapter on this phone',
                            style: muted),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right,
                      size: 20, color: KiroTokens.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ]),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  final List<Widget> children;
  const _Card({required this.children});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: KiroTokens.surfaceContainer,
      shape: const RoundedRectangleBorder(
          borderRadius: KiroTokens.borderMd, side: _border),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: _divider),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _IconBox extends StatelessWidget {
  final IconData icon;
  const _IconBox({required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: KiroTokens.surfaceContainerHigh,
        borderRadius: KiroTokens.borderSm,
        border: Border.fromBorderSide(_border),
      ),
      child: Icon(icon, size: 20, color: KiroTokens.tertiary),
    );
  }
}

class _StorageRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String trailing;
  final TextStyle mutedStyle;
  const _StorageRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.mutedStyle,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(KiroTokens.gutterMd),
      child: Row(
        children: [
          _IconBox(icon: icon),
          const SizedBox(width: KiroTokens.gutterMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: KiroText.titleMd),
                const SizedBox(height: KiroTokens.gutterXs),
                Text(subtitle, style: _tab(mutedStyle)),
              ],
            ),
          ),
          Text(trailing,
              style: _tab(KiroText.labelSm.copyWith(color: KiroTokens.tertiary))),
        ],
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════ bottom bar

/// "Offline navigation": Downloads, Saved Manga, Storage.
class OfflineNavBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onTap;
  const OfflineNavBar({super.key, required this.index, required this.onTap});

  static const _items = [
    (label: 'Downloads', icon: Icons.download_done_outlined, active: Icons.download_done),
    (label: 'Saved Manga', icon: Icons.menu_book_outlined, active: Icons.menu_book),
    (label: 'Storage', icon: Icons.sd_storage_outlined, active: Icons.sd_storage),
  ];

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: 'Offline navigation',
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: KiroTokens.surfaceContainerLowest,
          border: Border(top: _border),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: KiroTokens.gutterMd, vertical: KiroTokens.gutterSm),
            child: Row(
              children: [
                for (var i = 0; i < _items.length; i++)
                  Expanded(
                    child: _NavItem(
                      label: _items[i].label,
                      icon: i == index ? _items[i].active : _items[i].icon,
                      selected: i == index,
                      onTap: () => onTap(i),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  const _NavItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color =
        selected ? KiroTokens.primary : KiroTokens.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: KiroTokens.borderXs,
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: KiroTokens.gutterXs),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 22, color: color),
              const SizedBox(height: KiroTokens.gutterXs),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KiroText.labelSm.copyWith(color: color)),
              const SizedBox(height: KiroTokens.gutterXs),
              Container(
                width: 20,
                height: 2,
                decoration: BoxDecoration(
                  color: selected
                      ? KiroTokens.primaryContainer
                      : Colors.transparent,
                  borderRadius: const BorderRadius.all(Radius.circular(1)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
