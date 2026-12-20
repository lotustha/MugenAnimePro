import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// Scroll distance over which a transparent header goes to solid.
const double kHeaderFadeDistance = 120;

/// 0 at the top of the page, 1 once [kHeaderFadeDistance] has scrolled by.
double headerSolidity(ScrollController scroll) {
  if (!scroll.hasClients || scroll.positions.length != 1) return 0;
  final offset = scroll.offset;
  if (!offset.isFinite) return 0;
  return (offset / kHeaderFadeDistance).clamp(0.0, 1.0);
}

/// The one app bar: solid page colour, no gradient, glass or elevation, a
/// left-aligned Poppins title, a back arrow when the route can pop.
///
/// It paints the strip under the status bar itself. With
/// [transparentUntilScroll] it is meant to sit in a `Stack` over the page and
/// goes from transparent (over a dark scrim) to solid as that controller
/// scrolls.
class PageAppBar extends StatelessWidget implements PreferredSizeWidget {
  const PageAppBar({
    super.key,
    required this.title,
    this.actions = const [],
    this.leading,
    this.showBack,
    this.caption,
    this.transparentUntilScroll,
    this.titleWidget,
  });

  final String title;

  /// Drawn where [title] would be, when given: for a title that changes as
  /// the page scrolls. It lays itself out in one line of the bar. Null (the
  /// default) is the plain [title].
  final Widget? titleWidget;
  final List<Widget> actions;
  final Widget? leading;
  final bool? showBack;
  final String? caption;
  final ScrollController? transparentUntilScroll;

  /// The background layer (status strip plus bar), for tests.
  static const backgroundKey = ValueKey('pageAppBarBackground');

  double get _barHeight => caption == null ? 56 : 72;

  @override
  Size get preferredSize => Size.fromHeight(_barHeight);

  @override
  Widget build(BuildContext context) {
    final canBack =
        showBack ?? (ModalRoute.of(context)?.canPop ?? false);
    final lead = leading ??
        (canBack
            ? IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back_rounded,
                    color: AppColors.text),
                onPressed: () => Navigator.maybePop(context),
              )
            : null);

    final row = SizedBox(
      height: _barHeight,
      child: Row(
        children: [
          if (lead != null) lead else const SizedBox(width: 16),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                titleWidget ??
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: kPageTitleStyle.copyWith(color: AppColors.text),
                    ),
                if (caption != null)
                  Text(
                    caption!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: kCaptionStyle,
                  ),
              ],
            ),
          ),
          IconButtonTheme(
            data: IconButtonThemeData(
              style: IconButton.styleFrom(
                foregroundColor: AppColors.text,
                iconSize: 24,
                fixedSize: const Size(48, 48),
                minimumSize: const Size(48, 48),
                padding: EdgeInsets.zero,
              ),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: actions),
          ),
          const SizedBox(width: 4),
        ],
      ),
    );

    final content = SafeArea(bottom: false, child: row);
    final scroll = transparentUntilScroll;
    final Widget body;
    if (scroll == null) {
      body = ColoredBox(color: AppColors.background, child: content);
    } else {
      body = AnimatedBuilder(
        animation: scroll,
        child: content,
        builder: (context, child) {
          final t = headerSolidity(scroll);
          return Stack(
            fit: StackFit.passthrough,
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: Opacity(
                    opacity: 1 - t,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          // A scrim over the art under the bar, not chrome:
                          // black 60% fading out.
                          colors: [Color(0x99000000), Color(0x00000000)],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    key: backgroundKey,
                    color: AppColors.background.withValues(alpha: t),
                  ),
                ),
              ),
              child!,
            ],
          );
        },
      );
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: kSystemBars,
      child: body,
    );
  }
}
