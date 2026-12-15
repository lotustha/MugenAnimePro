import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

import '../controllers/onboarding_controller.dart';
import 'onboarding_art.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// How long the art of a slide takes to ease in once the slide is current.
const Duration kOnboardingArtEnter = Duration(milliseconds: 240);
const Duration _kArtExit = Duration(milliseconds: 160);
const Duration _kStateChange = Duration(milliseconds: 120);

/// The design's "surface enter" and "surface exit" curves.
const Cubic _kEnterCurve = Cubic(0.2, 0, 0, 1);
const Cubic _kExitCurve = Cubic(0.3, 0, 1, 1);

/// How far below its place the art starts.
const double _kArtRise = 12;

/// Text and buttons stop growing with the window here.
const double _kMaxContentWidth = 560;

/// The art of a slide on an upright tablet: about this tall, not whatever
/// the page has left over.
const double _kTabletArtHeight = 320;

/// The tallest the art gets beside the copy on a tablet held sideways.
const double _kSideArtHeight = 420;

/// Three slides: art drawn in the app above a headline and one line of body,
/// with Skip top right, page dots, and one primary button that reads
/// "Get started" on the last slide.
///
/// The art gives way first on a short screen or at a large text size; if the
/// copy alone is taller than the slide, it scrolls.
///
/// On a tablet the same pieces are held together instead of spread down the
/// page: upright they are one stack in the middle of it, sideways the art is
/// in the left half and the copy, the dots and the button in the right half.
class OnboardingView extends GetView<OnboardingController> {
  const OnboardingView({super.key});

  static const Key skipKey = ValueKey<String>('onboarding-skip');
  static Key dotKey(int index) => ValueKey<String>('onboarding-dot-$index');

  /// The fade that eases the art of slide [index] in.
  static Key artKey(int index) => ValueKey<String>('onboarding-art-$index');

  @override
  Widget build(BuildContext context) => _Onboarding(controller: controller);
}

class _Onboarding extends StatefulWidget {
  const _Onboarding({required this.controller});

  final OnboardingController controller;

  @override
  State<_Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<_Onboarding> {
  /// Holds the pages across the three layouts. Turning a tablet (or taking
  /// its window under 600 in split screen) moves them, on the slide they
  /// were showing, instead of building new ones that would start again at
  /// the first slide while the dots and the button stay on the old one.
  final GlobalKey _pagesKey = GlobalKey(debugLabel: 'onboarding pages');

  OnboardingController get controller => widget.controller;

  @override
  Widget build(BuildContext context) {
    final double gutter = pageGutter(context);
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);

    return KiroPage(
      child: Scaffold(
        backgroundColor: KiroTokens.background,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top right of the window, however wide it is.
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  // The label, not the button's padding, sits on the gutter.
                  padding: EdgeInsets.only(top: 4, right: gutter - 12),
                  child: TextButton(
                    key: OnboardingView.skipKey,
                    onPressed: controller.completeOnboarding,
                    style: TextButton.styleFrom(
                      foregroundColor: KiroTokens.onSurfaceVariant,
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    child: Text(
                      'Skip',
                      style: KiroText.labelMd
                          .copyWith(color: KiroTokens.onSurfaceVariant),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: switch (context.layoutSize) {
                  WindowSize.expanded =>
                    _sideBySide(gutter: gutter, reduceMotion: reduceMotion),
                  WindowSize.medium => _stacked(
                      gutter: gutter, reduceMotion: reduceMotion, held: true),
                  WindowSize.compact => _stacked(
                      gutter: gutter, reduceMotion: reduceMotion, held: false),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The slides. [whole] slides carry their copy under the art; otherwise a
  /// slide is the art alone and the copy is shown beside the pages.
  Widget _pages({required double gutter, required bool whole}) {
    return PageView.builder(
      key: _pagesKey,
      controller: controller.pageController,
      onPageChanged: controller.onPageChanged,
      itemCount: controller.onboardingPages.length,
      itemBuilder: (context, index) =>
          whole ? _slide(index, gutter: gutter) : _art(index),
    );
  }

  Widget _dots({required double gutter, required bool reduceMotion}) {
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 24, gutter, 0),
      child: Obx(
        () => _PageDots(
          count: controller.onboardingPages.length,
          current: controller.currentPage.value,
          reduceMotion: reduceMotion,
        ),
      ),
    );
  }

  Widget _button({
    required double gutter,
    required bool reduceMotion,
    double bottom = 32,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 24, gutter, bottom),
      child: Obx(() {
        final bool last = controller.currentPage.value >=
            controller.onboardingPages.length - 1;
        return KiroPrimaryButton(
          height: 48,
          label: last ? 'Get started' : 'Next',
          onPressed: () => _next(reduceMotion: reduceMotion),
        );
      }),
    );
  }

  /// One column: the slides, the dots, the button.
  ///
  /// On a phone the slides take all the height the dots and the button
  /// leave. [held] (an upright tablet) keeps the stack together in the
  /// middle of the page: the slides are as tall as their art and the tallest
  /// copy, and no taller.
  Widget _stacked({
    required double gutter,
    required bool reduceMotion,
    required bool held,
  }) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _kMaxContentWidth),
        child: LayoutBuilder(
          builder: (context, box) => Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (held)
                // Up to the height below, less on a short window: the art
                // still gives way first.
                Flexible(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      // 8 above the copy, as in the slide.
                      maxHeight: _kTabletArtHeight +
                          8 +
                          _tallestCopy(context, box.maxWidth - 2 * gutter),
                    ),
                    child: _pages(gutter: gutter, whole: true),
                  ),
                )
              else
                Expanded(child: _pages(gutter: gutter, whole: true)),
              _dots(gutter: gutter, reduceMotion: reduceMotion),
              _button(gutter: gutter, reduceMotion: reduceMotion),
            ],
          ),
        ),
      ),
    );
  }

  /// A tablet held sideways: the art in the left half, and in the right half
  /// the copy of the current slide, the dots and the button. Each half is at
  /// most the width of the column, and both are centred on one line.
  Widget _sideBySide({required double gutter, required bool reduceMotion}) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 2 * _kMaxContentWidth),
        child: Row(
          children: [
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: _kSideArtHeight),
                  child: _pages(gutter: gutter, whole: false),
                ),
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                // Centred while it fits; taller than the window (large
                // text) it scrolls.
                builder: (context, box) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: gutter),
                            child: ConstrainedBox(
                              // The room of the tallest copy, so the dots
                              // and the button do not move as slides with
                              // a shorter headline come and go.
                              constraints: BoxConstraints(
                                minHeight: _tallestCopy(
                                    context, box.maxWidth - 2 * gutter),
                              ),
                              child: Obx(() => _switchingCopy(
                                    controller.currentPage.value,
                                    reduceMotion: reduceMotion,
                                  )),
                            ),
                          ),
                          _dots(gutter: gutter, reduceMotion: reduceMotion),
                          _button(
                              gutter: gutter,
                              reduceMotion: reduceMotion,
                              bottom: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The next slide, or out of onboarding from the last one.
  void _next({required bool reduceMotion}) {
    final int page = controller.currentPage.value;
    // A second tap while a slide is still arriving is the same tap again,
    // not a request to skip the slide nobody has seen yet.
    final pages = controller.pageController;
    if (pages.hasClients && ((pages.page ?? page) - page).abs() > 0.01) return;
    if (page >= controller.onboardingPages.length - 1) {
      controller.completeOnboarding();
      return;
    }
    if (reduceMotion) {
      controller.pageController.jumpToPage(page + 1);
    } else {
      controller.pageController.animateToPage(
        page + 1,
        duration: kOnboardingArtEnter,
        curve: _kEnterCurve,
      );
    }
  }

  TextStyle get _bodyStyle =>
      KiroText.bodyMd.copyWith(color: KiroTokens.onSurfaceVariant);

  /// The art of slide [index], easing in when the slide is the current one.
  Widget _art(int index) {
    return Obx(
      () => _ArtEntrance(
        fadeKey: OnboardingView.artKey(index),
        current: controller.currentPage.value == index,
        child: OnboardingArt(slide: index),
      ),
    );
  }

  /// The headline and the body of slide [index].
  Widget _copy(int index) {
    final Map<String, String> page = controller.onboardingPages[index];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(page['title']!, style: KiroText.displayLgMobile),
        ),
        const SizedBox(height: 8),
        Text(page['description']!, style: _bodyStyle),
      ],
    );
  }

  /// The copy beside the pages: the current slide's, changing with a short
  /// fade (at once when the system asks for no animations).
  Widget _switchingCopy(int index, {required bool reduceMotion}) {
    final Widget copy = _copy(index);
    if (reduceMotion) return copy;
    return AnimatedSwitcher(
      duration: _kStateChange,
      // Both from the top left: a shorter headline does not start lower.
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topLeft,
        children: [...previous, if (current != null) current],
      ),
      child: KeyedSubtree(key: ValueKey<int>(index), child: copy),
    );
  }

  /// How tall the tallest slide's copy is at [width], at the text size in
  /// use: what the layouts that hold the copy in a fixed place leave for it.
  double _tallestCopy(BuildContext context, double width) {
    if (!width.isFinite || width <= 0) return 0;
    final TextStyle base = DefaultTextStyle.of(context).style;
    final TextScaler scaler = MediaQuery.textScalerOf(context);
    final TextDirection direction = Directionality.of(context);
    // What Text itself adds when the system asks for bold text.
    final TextStyle? bold = MediaQuery.boldTextOf(context)
        ? const TextStyle(fontWeight: FontWeight.bold)
        : null;
    double lines(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: base.merge(style).merge(bold)),
        textDirection: direction,
        textScaler: scaler,
      )..layout(maxWidth: width);
      final double height = painter.height;
      painter.dispose();
      return height;
    }

    double tallest = 0;
    for (final page in controller.onboardingPages) {
      final double height = lines(page['title']!, KiroText.displayLgMobile) +
          8 +
          lines(page['description']!, _bodyStyle);
      if (height > tallest) tallest = height;
    }
    return tallest;
  }

  Widget _slide(int index, {required double gutter}) {
    return LayoutBuilder(
      builder: (context, box) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Whatever the copy leaves: the art shrinks first.
          Expanded(child: _art(index)),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: box.maxHeight),
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 0),
              child: _copy(index),
            ),
          ),
        ],
      ),
    );
  }
}

/// A short pill for the current slide and a dot for each of the others.
class _PageDots extends StatelessWidget {
  const _PageDots({
    required this.count,
    required this.current,
    required this.reduceMotion,
  });

  final int count;
  final int current;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: 'Slide ${current + 1} of $count',
      child: Row(
        children: [
          for (var i = 0; i < count; i++)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              // The shape changes at once; only the colour is animated.
              child: SizedBox(
                key: OnboardingView.dotKey(i),
                width: i == current ? 24 : 6,
                height: 6,
                child: AnimatedContainer(
                  duration: reduceMotion ? Duration.zero : _kStateChange,
                  decoration: BoxDecoration(
                    color: i == current
                        ? KiroTokens.onSurface
                        : KiroTokens.outlineVariant,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Eases its child in (opacity and a small rise) when its slide becomes the
/// current one, and fades it out when the slide stops being current. With
/// animations disabled the child is simply shown.
class _ArtEntrance extends StatefulWidget {
  const _ArtEntrance({
    required this.fadeKey,
    required this.current,
    required this.child,
  });

  final Key fadeKey;
  final bool current;
  final Widget child;

  @override
  State<_ArtEntrance> createState() => _ArtEntranceState();
}

class _ArtEntranceState extends State<_ArtEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: kOnboardingArtEnter,
    reverseDuration: _kArtExit,
  );
  late final CurvedAnimation _shown = CurvedAnimation(
    parent: _controller,
    curve: _kEnterCurve,
    reverseCurve: _kExitCurve,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_ArtEntrance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.current != widget.current) _sync();
  }

  void _sync() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (widget.current) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _shown.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      key: widget.fadeKey,
      opacity: _shown,
      child: AnimatedBuilder(
        animation: _shown,
        builder: (context, child) => Transform.translate(
          offset: Offset(0, (1 - _shown.value) * _kArtRise),
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}
