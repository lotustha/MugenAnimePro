import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/manga/manga_shared.dart';
import 'package:suraj_anime/app/modules/manga_reader/controllers/manga_reader_controller.dart';
import 'package:suraj_anime/app/modules/manga_reader/views/page_long_press.dart';
import 'package:suraj_anime/app/modules/manga_reader/views/zoomable_page.dart';
import 'package:suraj_anime/app/utils/responsive.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// Page width cap at 1× in the vertical strip on a tablet (scans are upscaled
/// past this, and full-bleed looks soft): a reading column, not the screen.
const double _kStripMaxWidthTablet = 720;

/// The cap anywhere else. A phone is held upright in the reader and is
/// narrower than either; this is what it had before tablets got their own.
const double _kStripMaxWidth = 820;

/// The manga reader. Layout and gestures; state lives in
/// [MangaReaderController] (tag = [chapterId]), except the vertical strip's
/// zoom engine, which is pure gesture/animation state.
class MangaReaderView extends StatefulWidget {
  const MangaReaderView({super.key, this.chapterId});

  /// The chapter (the controller's tag); defaults to the route's
  /// `Get.arguments`.
  final String? chapterId;

  @override
  State<MangaReaderView> createState() => _MangaReaderViewState();
}

class _MangaReaderViewState extends State<MangaReaderView>
    with SingleTickerProviderStateMixin {
  // Read once: Get.arguments follows whichever route is on top, and chapter
  // → chapter briefly has two readers alive.
  late final String _tag =
      widget.chapterId ?? MangaReaderContext.from(Get.arguments).chapterId;
  late final MangaReaderController c =
      Get.find<MangaReaderController>(tag: _tag);

  // ---- vertical strip zoom ------------------------------------------------
  // The whole strip zooms (Mihon/Webtoon behaviour): at 2× every page is laid
  // out twice as wide — and twice as tall — so the zoomed page fills the
  // screen and pushes its neighbours out, instead of growing inside its own
  // clipped box. For smoothness a pinch never relayouts per frame: it drives
  // a GPU transform ([_liveScale]/[_liveShift] about [_liveFocal]) and is
  // committed to layout ONCE on release, re-anchored in the same frame.
  static const double _minStrip = 1.0;
  static const double _maxStrip = 3.0;

  /// Committed layout zoom of the strip.
  double _stripScale = 1.0;

  /// Horizontal pan of the zoomed strip (0 … stripWidth − viewportWidth).
  final _hOffset = ValueNotifier<double>(0);

  /// In-flight gesture transform, applied on top of the committed layout.
  final _liveScale = ValueNotifier<double>(1);
  final _liveShift = ValueNotifier<Offset>(Offset.zero);
  Offset _liveFocal = Offset.zero;

  final Map<int, Offset> _pointers = {};
  double _pinchStartDist = 0;
  Offset _pinchStartMid = Offset.zero;
  Size _viewport = Size.zero;

  /// The strip's page width cap for this window. Kept here because the zoom
  /// maths below run from pointer events, where the context is not asked.
  double _stripCap = _kStripMaxWidth;

  // Created in initState, not lazily: a lazy one first touched by dispose()
  // would create its ticker on an unmounting element.
  late final AnimationController _zoomAnim;

  /// Fingers on the reader right now, in either mode, and whether a second
  /// one joined during this gesture — a long-press must never open the page
  /// sheet out of a pinch.
  int _activePointers = 0;
  bool _multiTouchSeen = false;

  @override
  void initState() {
    super.initState();
    _zoomAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    c.onResetZoom = _resetZoom;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    c.messenger = ScaffoldMessenger.maybeOf(context);
    _stripCap = context.isTabletUi ? _kStripMaxWidthTablet : _kStripMaxWidth;
    final size = MediaQuery.sizeOf(context);
    // 2×: the strip zooms, so the extra pixels get used. Still bounds a
    // pathologically large scan.
    c.decodeWidth =
        (size.width * MediaQuery.devicePixelRatioOf(context) * 2).round();
    // Volume keys are only ours while the reader is the top route.
    c.setRouteCurrent(ModalRoute.isCurrentOf(context) ?? true);
  }

  @override
  void dispose() {
    if (c.onResetZoom == _resetZoom) c.onResetZoom = null;
    _zoomAnim.dispose();
    _hOffset.dispose();
    _liveScale.dispose();
    _liveShift.dispose();
    super.dispose();
  }

  // ---- build ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return GetBuilder<MangaReaderController>(
      tag: _tag,
      builder: (c) {
        final imgs = c.pages;
        final hasData = imgs != null;
        final showChrome = c.overlay || !hasData;
        return Scaffold(
          // Pure black behind a manga page, and the bars over it are black
          // scrims with white on them: content, not page chrome.
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              Positioned.fill(child: _body(c)),
              if (c.useDimOverlay && c.brightness < 0.98)
                Positioned.fill(
                  child: IgnorePointer(
                    child: ColoredBox(
                      color: Colors.black.withValues(
                        alpha: ((1 - c.brightness) * 0.85).clamp(0, 0.85),
                      ),
                    ),
                  ),
                ),
              if (c.loadingNext) _loadingNextPill(),
              _topBar(showChrome),
              if (hasData) _bottomBar(showChrome),
            ],
          ),
        );
      },
    );
  }

  Widget _body(MangaReaderController c) {
    final imgs = c.pages;
    if (imgs == null) {
      if (c.failed) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.wifi_off_rounded,
                  color: KiroTokens.onSurfaceVariant, size: 36),
              const SizedBox(height: 10),
              const Text('Couldn’t load this chapter.',
                  style: TextStyle(color: KiroTokens.onSurface)),
              const SizedBox(height: 12),
              FilledButton(
                key: const ValueKey('reader-retry'),
                onPressed: c.loadPages,
                child: const Text('Retry'),
              ),
            ],
          ),
        );
      }
      return const Center(
        child: CircularProgressIndicator(color: KiroTokens.primary),
      );
    }
    if (imgs.isEmpty && c.next == null) {
      return const Center(
        child: Text('No pages', style: kKiroDialogAction),
      );
    }
    return LayoutBuilder(
      builder: (context, box) => Listener(
        // Counts fingers in both modes for the long-press guard; never
        // claims anything, so every other gesture is unaffected.
        behavior: HitTestBehavior.translucent,
        onPointerDown: _onReaderPointerDown,
        onPointerUp: _onReaderPointerEnd,
        onPointerCancel: _onReaderPointerEnd,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTapUp: (d) => c.onTap(d.localPosition.dx / box.maxWidth),
          child: c.mode == ReaderMode.vertical
              ? _buildVertical(imgs)
              : _buildPaged(imgs),
        ),
      ),
    );
  }

  Widget _loadingNextPill() => Positioned(
        left: 0,
        right: 0,
        bottom: 24,
        child: Center(
          child: Material(
            color: KiroTokens.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(24),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: KiroTokens.primary),
                  ),
                  SizedBox(width: 10),
                  Text('Loading next chapter…',
                      style: TextStyle(color: KiroTokens.onSurface)),
                ],
              ),
            ),
          ),
        ),
      );

  // ---- chrome --------------------------------------------------------------

  Widget _topBar(bool visible) {
    final chapterTitle = c.chapterTitle;
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 180),
          // The Kiro header: `surface-container-lowest/95` with a hairline.
          child: DecoratedBox(
            decoration: const BoxDecoration(
              color: KiroTokens.surfaceContainerLowest95,
              border:
                  Border(bottom: BorderSide(color: KiroTokens.outlineVariant)),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                    KiroTokens.pageMargin - 4, 8, KiroTokens.pageMargin - 4, 8),
                child: Row(
                  children: [
                    KiroPageIconButton(
                      icon: Icons.arrow_back_rounded,
                      tooltip: 'Back',
                      onPressed: () => Navigator.maybePop(context),
                    ),
                    const SizedBox(width: KiroTokens.gutterSm - 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            c.displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: KiroText.titleMd,
                          ),
                          if (chapterTitle.isNotEmpty)
                            Text(
                              chapterTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: kKiroCaption,
                            ),
                        ],
                      ),
                    ),
                    KiroPageIconButton(
                      tooltip: 'Reader settings',
                      icon: Icons.tune_rounded,
                      onPressed: _showSettings,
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

  Widget _bottomBar(bool visible) {
    final count = c.pageCount;
    final rtl = c.mode == ReaderMode.pagedRtl;
    final prev = c.prev;
    final next = c.next;
    final chapters = c.chapters;
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 180),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              color: KiroTokens.surfaceContainerLowest95,
              border: Border(top: BorderSide(color: KiroTokens.outlineVariant)),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(KiroTokens.gutterSm,
                    KiroTokens.gutterXs, KiroTokens.gutterSm, 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (count > 1)
                      Row(
                        children: [
                          Expanded(
                            // RTL reading: the slider runs the same way the
                            // pages do.
                            child: Directionality(
                              textDirection:
                                  rtl ? TextDirection.rtl : TextDirection.ltr,
                              child: Slider(
                                key: const ValueKey('reader-page-slider'),
                                value: c.page.clamp(0, count - 1).toDouble(),
                                min: 0,
                                max: (count - 1).toDouble(),
                                divisions: count - 1,
                                activeColor: KiroTokens.primary,
                                thumbColor: KiroTokens.primary,
                                inactiveColor:
                                    KiroTokens.surfaceContainerHighest,
                                label: '${c.page + 1}',
                                onChangeStart: (_) => c.sliderDragging = true,
                                onChangeEnd: (_) => c.sliderDragging = false,
                                onChanged: (v) => c.goToPage(v.round()),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${c.page + 1}/$count',
                            key: const ValueKey('reader-page-counter'),
                            style: KiroText.labelMd
                                .copyWith(fontFeatures: KiroText.tabular),
                          ),
                          const SizedBox(width: 8),
                        ],
                      )
                    else if (count == 1)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 6),
                        child: Text(
                          '1/1',
                          style: KiroText.labelMd,
                        ),
                      ),
                    Row(
                      children: [
                        _barButton(
                          icon: Icons.skip_previous_rounded,
                          label: 'Prev',
                          onTap:
                              prev == null ? null : () => c.openChapter(prev),
                        ),
                        _barButton(
                          icon: Icons.format_list_numbered,
                          label: 'Chapters',
                          onTap: chapters.isEmpty
                              ? null
                              : () => _showChapterPicker(chapters),
                        ),
                        _barButton(
                          icon: _modeIcon(c.mode),
                          label: 'Mode',
                          onTap: _showSettings,
                        ),
                        _barButton(
                          icon: Icons.skip_next_rounded,
                          label: 'Next',
                          onTap:
                              next == null ? null : () => c.openChapter(next),
                        ),
                      ],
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

  Widget _barButton({
    required IconData icon,
    required String label,
    VoidCallback? onTap,
  }) {
    final color = onTap == null ? KiroTokens.outline : KiroTokens.onSurface;
    return Expanded(
      child: Semantics(
        button: true,
        enabled: onTap != null,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: InkWell(
          borderRadius: KiroTokens.borderSm,
          highlightColor: KiroTokens.surfaceContainerHigh,
          splashColor: Colors.transparent,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(vertical: KiroTokens.gutterXs),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: color, size: 22),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KiroText.labelSm.copyWith(color: color),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static IconData _modeIcon(ReaderMode m) => switch (m) {
        ReaderMode.vertical => Icons.swap_vert,
        ReaderMode.pagedLtr => Icons.swipe_right_alt,
        ReaderMode.pagedRtl => Icons.swipe_left_alt,
      };

  // ---- sheets --------------------------------------------------------------

  Widget _groupLabel(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 16, 4),
        child: Text(t, style: kKiroGroupCaption),
      );

  void _showSettings() {
    KiroSheet.show<void>(
      context,
      title: 'Reader settings',
      child: StatefulBuilder(
        builder: (sheetCtx, setLocal) {
          void apply(VoidCallback f) {
            f();
            setLocal(() {});
          }

          Widget switchRow(String title, String subtitle, bool value,
                  ValueChanged<bool> set) =>
              KiroListRow(
                title: title,
                subtitle: subtitle,
                subtitleMaxLines: 4,
                trailing: KiroSwitch(
                    key: ValueKey('reader-switch-$title'),
                    value: value,
                    onChanged: (v) => apply(() => set(v))),
                onTap: () => apply(() => set(!value)),
              );

          return SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _groupLabel('Reading mode'),
                for (final m in ReaderMode.values)
                  KiroListRow(
                    icon: _modeIcon(m),
                    title: MangaReaderController.modeLabels[m]!,
                    trailing: m == c.mode
                        ? const Icon(Icons.check_rounded,
                            color: KiroTokens.primary, size: 22)
                        : null,
                    onTap: () => apply(() => c.setMode(m)),
                  ),
                const Divider(height: 1, color: KiroTokens.outlineVariant),
                switchRow(
                  'Fit width',
                  'Paged mode: fill the screen width and scroll tall pages',
                  c.fitWidth,
                  c.setFitWidth,
                ),
                switchRow(
                  'Auto-advance',
                  'Vertical mode: open the next chapter at the end',
                  c.autoAdvanceOn,
                  c.setAutoAdvance,
                ),
                // Takes effect once this sheet closes (the reader is the top
                // route again).
                if (c.volumeKeysSupported)
                  switchRow(
                    'Volume keys turn pages',
                    'Volume down = next, up = back. Vertical mode scrolls '
                        'about a screen.',
                    c.volumeKeysOn,
                    c.setVolumeKeys,
                  ),
                const Divider(height: 1, color: KiroTokens.outlineVariant),
                _groupLabel('Brightness'),
                Row(
                  children: [
                    const SizedBox(width: 16),
                    const Icon(Icons.brightness_low,
                        color: KiroTokens.onSurfaceVariant, size: 20),
                    Expanded(
                      child: Slider(
                        key: const ValueKey('reader-brightness'),
                        value: c.brightness,
                        min: 0.05,
                        max: 1,
                        // On the sheet, not over a page: tokens.
                        activeColor: KiroTokens.primary,
                        thumbColor: KiroTokens.primary,
                        inactiveColor: KiroTokens.surfaceContainerHighest,
                        onChanged: (v) => apply(() => c.setBrightness(v)),
                      ),
                    ),
                    const Icon(Icons.brightness_high,
                        color: KiroTokens.onSurfaceVariant, size: 20),
                    const SizedBox(width: 16),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showChapterPicker(List<MangaChapter> chapters) {
    if (chapters.isEmpty) return;
    final reads = c.reads;
    final display = orderedChapters(chapters).reversed.toList();
    final cur = display.indexWhere((ch) => ch.id == c.chapterId);
    const rowH = 56.0;
    final controller = ScrollController(
      initialScrollOffset: cur > 3 ? (cur - 3) * rowH : 0,
    );
    KiroSheet.show<void>(
      context,
      title: 'Chapters (${display.length})',
      child: Builder(
        builder: (sheetCtx) => SizedBox(
          height: MediaQuery.sizeOf(sheetCtx).height * 0.6,
          child: ListView.builder(
            controller: controller,
            itemExtent: rowH,
            itemCount: display.length,
            itemBuilder: (_, i) {
              final ch = display[i];
              final isCur = ch.id == c.chapterId;
              final read = reads?.chapterIds.contains(ch.id) ?? false;
              final row = KiroListRow(
                icon: isCur
                    ? Icons.play_circle_fill
                    : read
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                title: ch.title.isEmpty ? 'Chapter' : ch.title,
                titleColor: !isCur && read ? KiroTokens.onSurfaceVariant : null,
                trailing: isCur
                    ? const Icon(Icons.check_rounded,
                        color: KiroTokens.primary, size: 22)
                    : null,
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  if (!isCur) c.openChapter(ch);
                },
              );
              return isCur
                  ? ColoredBox(color: kKiroPrimarySoft, child: row)
                  : row;
            },
          ),
        ),
      ),
    ).whenComplete(controller.dispose);
  }

  // ---- page long-press actions -----------------------------------------------

  void _onReaderPointerDown(PointerDownEvent _) {
    _activePointers++;
    if (_activePointers > 1) _multiTouchSeen = true;
  }

  void _onReaderPointerEnd(PointerEvent _) {
    _activePointers = math.max(0, _activePointers - 1);
    if (_activePointers == 0) _multiTouchSeen = false;
  }

  /// Whether a still hold may become a long-press. Asked by the recognizer
  /// at its deadline, BEFORE it claims the pointers: a vetoed hold leaves
  /// them to the pinch/scroll recognizers.
  bool _longPressAllowed() =>
      !_multiTouchSeen &&
      _activePointers <= 1 &&
      !c.pinching &&
      !_zoomAnim.isAnimating;

  void _onPageLongPress(List<String> imgs, int index) {
    if (!_longPressAllowed()) return;
    if (index < 0 || index >= imgs.length) return;
    HapticFeedback.selectionClick();
    _showPageActions(imgs[index], index);
  }

  void _showPageActions(String src, int index) {
    final local = isLocalPageSource(src);
    KiroSheet.show<void>(
      context,
      title: 'Page ${index + 1}',
      child: Builder(builder: (sheetCtx) {
        Widget action(IconData icon, String label, VoidCallback run) =>
            KiroListRow(
              icon: icon,
              title: label,
              onTap: () {
                Navigator.of(sheetCtx).pop();
                run();
              },
            );
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            action(Icons.download_rounded, 'Save to gallery',
                () => c.savePage(src, index)),
            action(Icons.share_rounded, 'Share image',
                () => c.sharePage(src, index)),
            // A downloaded page is a file path, not a link.
            if (!local)
              action(Icons.link_rounded, 'Copy page link',
                  () => c.copyPageLink(src)),
            const SizedBox(height: 8),
          ],
        );
      }),
    );
  }

  // ---- strip zoom engine ----------------------------------------------------

  double _baseWidth(double vw) => math.min(vw, _stripCap);

  double _stripWidth(double vw, double scale) =>
      math.max(vw, _baseWidth(vw) * scale);

  double _maxHOffset(double vw, double scale) =>
      math.max(0, _stripWidth(vw, scale) - vw);

  /// Called by the controller on a mode switch (inside its own update, so
  /// no setState of its own).
  void _resetZoom() {
    _zoomAnim.stop();
    _stripScale = 1.0;
    _hOffset.value = 0;
    _liveScale.value = 1;
    _liveShift.value = Offset.zero;
    _pointers.clear();
  }

  void _setPinching(bool v) {
    if (c.pinching == v) return;
    setState(() => c.pinching = v);
  }

  void _onStripPointerDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.localPosition;
    if (_pointers.length == 2) {
      _zoomAnim.stop();
      final p = _pointers.values.toList();
      _pinchStartDist = (p[0] - p[1]).distance;
      _pinchStartMid = (p[0] + p[1]) / 2;
      _liveFocal = _pinchStartMid;
      // Lock the list's own scrolling while two fingers are down, so the
      // pinch isn't fighting a vertical drag.
      _setPinching(true);
    }
  }

  void _onStripPointerMove(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.localPosition;
    if (c.pinching && _pointers.length >= 2 && _pinchStartDist > 0) {
      final p = _pointers.values.take(2).toList();
      final dist = (p[0] - p[1]).distance;
      final mid = (p[0] + p[1]) / 2;
      // Allow a little rubber-band past the limits; clamped on commit.
      final target = (_stripScale * dist / _pinchStartDist)
          .clamp(_minStrip * 0.8, _maxStrip * 1.15);
      _liveScale.value = target / _stripScale;
      _liveShift.value = mid - _pinchStartMid;
      return;
    }
    // One finger while zoomed: pan sideways. Raw pointer deltas never enter
    // the gesture arena, so the list keeps the vertical axis and a diagonal
    // drag moves both ways at once.
    if (!c.pinching && _pointers.length == 1 && _stripScale > 1.01) {
      final max = _maxHOffset(_viewport.width, _stripScale);
      _hOffset.value = (_hOffset.value - e.delta.dx).clamp(0.0, max);
    }
  }

  void _onStripPointerUp(PointerEvent e) {
    _pointers.remove(e.pointer);
    if (c.pinching && _pointers.length < 2) {
      _commitZoom(_stripScale * _liveScale.value, _liveFocal, _liveShift.value);
      _setPinching(false);
    }
  }

  /// Bake the live transform into layout in ONE frame: new strip width, the
  /// matching horizontal offset, and the list re-anchored so the point under
  /// the fingers stays put.
  void _commitZoom(double target, Offset focal, Offset shift) {
    final vw = _viewport.width, vh = _viewport.height;
    var next = target.clamp(_minStrip, _maxStrip);
    if (next < 1.05) next = 1.0; // snap home
    final ratio = next / _stripScale;
    if (vw <= 0 || vh <= 0 || (ratio - 1).abs() < 0.002) {
      _liveScale.value = 1;
      _liveShift.value = Offset.zero;
      return;
    }

    final newH = ((_hOffset.value + focal.dx) * ratio - focal.dx - shift.dx)
        .clamp(0.0, _maxHOffset(vw, next));

    // Vertical anchor: the page under the focal point keeps the same content
    // point under the fingers after its height scales by [ratio].
    int? anchorIndex;
    double anchorAlign = 0;
    final fy = focal.dy / vh;
    for (final p in c.itemPositions.itemPositions.value) {
      if (p.itemLeadingEdge <= fy && fy < p.itemTrailingEdge) {
        final lead = p.itemLeadingEdge * vh;
        final newLead = focal.dy - (focal.dy - lead) * ratio + shift.dy;
        anchorIndex = p.index;
        anchorAlign = newLead / vh;
        break;
      }
    }

    setState(() => _stripScale = next);
    _hOffset.value = newH;
    _liveScale.value = 1;
    _liveShift.value = Offset.zero;
    if (anchorIndex != null && c.itemScroll.isAttached) {
      c.itemScroll.jumpTo(index: anchorIndex, alignment: anchorAlign);
    }
  }

  /// Double-tap: animate the GPU transform to 2× (or back to 1×) around the
  /// tap, then commit once.
  void _onStripDoubleTap(Offset at) {
    if (c.pinching) return;
    final target = _stripScale > 1.01 ? 1.0 : 2.0;
    final endLive = target / _stripScale;
    _liveFocal = at;
    _liveShift.value = Offset.zero;
    _zoomAnim.stop();
    final anim = CurvedAnimation(parent: _zoomAnim, curve: Curves.easeOutCubic);
    void tick() => _liveScale.value = 1 + (endLive - 1) * anim.value;
    anim.addListener(tick);
    _zoomAnim.forward(from: 0).whenCompleteOrCancel(() {
      anim.removeListener(tick);
      anim.dispose();
      if (mounted) _commitZoom(target, at, Offset.zero);
    });
  }

  // ---- vertical ---------------------------------------------------------------

  Widget _buildVertical(List<String> imgs) {
    return LayoutBuilder(
      builder: (context, box) {
        _viewport = box.biggest;
        c.viewportHeight = box.maxHeight;
        final vw = box.maxWidth;
        final pageW = _baseWidth(vw) * _stripScale;
        final stripW = _stripWidth(vw, _stripScale);
        final list = SizedBox(
          width: stripW,
          height: box.maxHeight,
          child: _buildVerticalList(imgs, pageW),
        );
        return Listener(
          // Opaque: pan/pinch tracking must see every pointer on the reader,
          // wherever the (possibly panned) strip happens to be under it.
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onStripPointerDown,
          onPointerMove: _onStripPointerMove,
          onPointerUp: _onStripPointerUp,
          onPointerCancel: _onStripPointerUp,
          child: GestureDetector(
            onDoubleTapDown: (d) => _onStripDoubleTap(d.localPosition),
            onDoubleTap: () {}, // required for onDoubleTapDown to fire
            // ORDER MATTERS for hit testing: the OverflowBox (viewport-sized)
            // sits OUTSIDE the transform. Its bounds check runs on untouched
            // screen coordinates, and only then does the transform map the
            // touch into the wide, panned strip.
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topLeft,
                minWidth: stripW,
                maxWidth: stripW,
                // Only the transform rebuilds per frame — the list itself is
                // the cached `child`, untouched until the zoom is committed.
                child: AnimatedBuilder(
                  animation:
                      Listenable.merge([_hOffset, _liveScale, _liveShift]),
                  child: list,
                  builder: (_, child) {
                    final s = _liveScale.value;
                    final f = _liveFocal;
                    final m = Matrix4.identity()
                      ..translateByDouble(_liveShift.value.dx + f.dx,
                          _liveShift.value.dy + f.dy, 0, 1)
                      ..scaleByDouble(s, s, 1, 1)
                      ..translateByDouble(-f.dx - _hOffset.value, -f.dy, 0, 1);
                    return Transform(transform: m, child: child);
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildVerticalList(List<String> imgs, double pageW) {
    final hasImgs = imgs.isNotEmpty;
    // Pages, then an end card (also the auto-advance trigger).
    final itemCount = (hasImgs ? imgs.length : 1) + 1;
    final initial = (c.resumeIndex ?? 0).clamp(0, itemCount - 1);
    return ScrollablePositionedList.builder(
      key: const ValueKey('reader-vertical'),
      itemScrollController: c.itemScroll,
      itemPositionsListener: c.itemPositions,
      scrollOffsetController: c.scrollOffset,
      initialScrollIndex:
          c.resumeApplied ? c.page.clamp(0, itemCount - 1) : initial,
      itemCount: itemCount,
      minCacheExtent: 3000,
      physics: c.pinching ? const NeverScrollableScrollPhysics() : null,
      itemBuilder: (_, i) {
        if (hasImgs && i < imgs.length) {
          final page = Center(
            child: RepaintBoundary(
              child: SizedBox(
                width: pageW,
                child: _pageImage(
                  imgs[i],
                  fit: BoxFit.fitWidth,
                  width: pageW,
                  placeholder: SizedBox(
                    height: 400 * _stripScale,
                    child: const Center(
                      child:
                          CircularProgressIndicator(color: KiroTokens.primary),
                    ),
                  ),
                  error: const SizedBox(
                    height: 300,
                    child: Center(
                      child: Icon(Icons.broken_image,
                          color: KiroTokens.onSurfaceVariant),
                    ),
                  ),
                ),
              ),
            ),
          );
          return PageLongPress(
            key: ValueKey('reader-page-$i'),
            canAccept: _longPressAllowed,
            onLongPress: () => _onPageLongPress(imgs, i),
            child: page,
          );
        }
        if (!hasImgs && i == 0) {
          return const Padding(
            padding: EdgeInsets.all(40),
            child: Center(
              child: Text('No pages', style: kKiroDialogAction),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(top: 24, bottom: 120),
          child: _buildEndCard(),
        );
      },
    );
  }

  // ---- paged ------------------------------------------------------------------

  Widget _buildPaged(List<String> imgs) {
    // The end card is a normal page item so `reverse:` handles the RTL index
    // math for it too. When a chapter has no pages it's the only page.
    final pageCount = imgs.length + 1;
    return PageView.builder(
      key: ValueKey('reader-paged-${c.mode.name}'),
      controller: c.pagedController(),
      scrollDirection: Axis.horizontal,
      reverse: c.mode == ReaderMode.pagedRtl,
      // A zoomed page owns horizontal drags (pan); unzoom to turn pages —
      // otherwise every attempt to pan flips the page away.
      physics: c.pagedZoomed ? const NeverScrollableScrollPhysics() : null,
      itemCount: pageCount,
      onPageChanged: c.onPagedPageChanged,
      itemBuilder: (_, i) {
        if (i >= imgs.length) return _buildEndCard();
        final image = _pageImage(
          imgs[i],
          fit: c.fitWidth ? BoxFit.fitWidth : BoxFit.contain,
          width: c.fitWidth ? double.infinity : null,
          placeholder: const SizedBox(
            height: 400,
            child: Center(
              child: CircularProgressIndicator(color: KiroTokens.primary),
            ),
          ),
          error: const Center(
            child: Icon(Icons.broken_image, color: KiroTokens.onSurfaceVariant),
          ),
        );
        void onZoom(bool z) {
          if (z != c.pagedZoomed) setState(() => c.pagedZoomed = z);
        }

        // Fit width: full width; a page taller than the screen scrolls
        // vertically (pan only claims drags once zoomed, so the scroll still
        // works). Otherwise the page fills the screen; zoomed, it pans edge
        // to edge.
        final page = ZoomablePage(
          key: ValueKey('page-$i'),
          onZoomChanged: onZoom,
          child: c.fitWidth
              ? SingleChildScrollView(child: image)
              : SizedBox.expand(child: Center(child: image)),
        );
        return PageLongPress(
          key: ValueKey('reader-page-$i'),
          canAccept: _longPressAllowed,
          onLongPress: () => _onPageLongPress(imgs, i),
          child: page,
        );
      },
    );
  }

  /// One page image; holds the placeholder's height until decoded so the
  /// strip doesn't collapse and jump.
  Widget _pageImage(
    String src, {
    required BoxFit fit,
    double? width,
    required Widget placeholder,
    required Widget error,
  }) {
    return Image(
      image: c.imageFor(src),
      fit: fit,
      width: width,
      // Re-layout at a new zoom must not flash a placeholder.
      gaplessPlayback: true,
      frameBuilder: (_, child, frame, sync) =>
          frame == null && !sync ? placeholder : child,
      errorBuilder: (_, __, ___) => error,
    );
  }

  Widget _buildEndCard() {
    final next = c.next;
    final chapterTitle = c.chapterTitle;
    return Center(
      key: const ValueKey('reader-end-card'),
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.check_circle_outline,
                size: 48, color: KiroTokens.onSurface),
            const SizedBox(height: 12),
            Text(
              chapterTitle.isEmpty
                  ? 'Chapter complete'
                  : '$chapterTitle — complete',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: KiroTokens.onSurface,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 20),
            if (next != null)
              FilledButton.icon(
                onPressed: () => c.openChapter(next),
                icon: const Icon(Icons.arrow_forward),
                label: Text('Next chapter — ${next.title}'),
              )
            else ...[
              const Text('No more chapters', style: kKiroDialogAction),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Back to details'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
