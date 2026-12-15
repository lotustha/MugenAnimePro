import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/search/bindings/search_binding.dart';
import 'package:suraj_anime/app/modules/search/views/search_view.dart';
import 'package:suraj_anime/app/utils/app_identity.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/app/views/views/vip_badge.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';

/// Test seam: replaces the search page push.
@visibleForTesting
VoidCallback? openSearchOverride;

void openHomeSearch() {
  final override = openSearchOverride;
  if (override != null) return override();
  Get.to(
    () => SearchViewPage(),
    binding: SearchBinding(),
    fullscreenDialog: true,
    transition: Transition.rightToLeftWithFade,
  );
}

/// Home's sticky header, as the mock draws it: `surface-container-lowest/95`
/// with a hairline under it, the logo and "Kiro" (headline-md) at the left,
/// a 36 x 36 search button at the right.
///
/// On a tablet the logo and the name are in the shell's rail, so the header
/// keeps only the VIP badge and search.
class KiroHomeHeader extends StatelessWidget implements PreferredSizeWidget {
  const KiroHomeHeader({super.key});

  /// 12 + 36 + 12 of the mock, plus its 1 px border.
  static const double height = 61;

  @override
  Size get preferredSize => const Size.fromHeight(height);

  @override
  Widget build(BuildContext context) {
    final tablet = context.isTabletUi;
    return KiroHeaderBar(
      // Everything but search in one Expanded, so search is pushed flush
      // right (the mock's `justify-between`). A Flexible name next to a
      // Spacer would split the free width between them and leave search
      // mid-row.
      leading: Row(
        children: [
          if (!tablet) ...[
            const KiroLogo(),
            const SizedBox(width: KiroTokens.gutterSm),
            const Flexible(
              child: Text(
                kAppName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KiroText.headlineMd,
              ),
            ),
          ],
          const VipBadge(),
        ],
      ),
      actions: const [
        KiroIconButton(
          icon: Icons.search,
          tooltip: 'Search anime and manga',
          onPressed: openHomeSearch,
        ),
      ],
    );
  }
}

/// The sticky header's bar, for any page drawn in the mock's language:
/// `surface-container-lowest/95` with a hairline under it, [leading] filling
/// the row from the 16 dp margin, then [actions] (usually
/// [KiroIconButton]s) flush right. [KiroHomeHeader.height] tall under the
/// status bar.
class KiroHeaderBar extends StatelessWidget {
  const KiroHeaderBar(
      {super.key, required this.leading, this.actions = const []});

  final Widget leading;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: KiroTokens.surfaceContainerLowest95,
          border: Border(
            bottom: BorderSide(color: KiroTokens.outlineVariant),
          ),
        ),
        child: Padding(
          // The search button's 44 dp hit box overhangs its 36 dp face by 4
          // on each side; the paddings give those 4 back so the face sits
          // where the mock has it (16 from the edge, 12 from the top).
          padding: EdgeInsets.fromLTRB(
              KiroTokens.pageMargin, top + 8, KiroTokens.pageMargin - 4, 8 + 1),
          child: SizedBox(
            height: 44,
            child: Row(
              children: [
                Expanded(child: leading),
                ...actions,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The mock's 36 x 36 icon button (`button-icon`): radius 6,
/// `surface-container` with a hairline, a 20 px icon, in a 44 dp hit box.
///
/// [faceSize] and [fill] give the detail page's 44 x 44 download square
/// (`surface-container-high`); [toggled] reports an on/off button (the
/// notification bell) to accessibility.
class KiroIconButton extends StatelessWidget {
  const KiroIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.faceSize = 36,
    this.fill = KiroTokens.surfaceContainer,
    this.iconColor = KiroTokens.onSurface,
    this.toggled,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final double faceSize;
  final Color fill;
  final Color iconColor;
  final bool? toggled;

  @override
  Widget build(BuildContext context) {
    final box = faceSize < 44 ? 44.0 : faceSize;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        toggled: toggled,
        label: tooltip,
        excludeSemantics: true,
        child: SizedBox(
          width: box,
          height: box,
          child: Center(
            child: Material(
              color: fill,
              shape: const RoundedRectangleBorder(
                borderRadius: KiroTokens.borderSm,
                side: BorderSide(color: KiroTokens.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onPressed,
                highlightColor: fill == KiroTokens.surfaceContainer
                    ? KiroTokens.surfaceContainerHigh
                    : KiroTokens.surfaceContainerHighest,
                splashColor: Colors.transparent,
                child: SizedBox(
                  width: faceSize,
                  height: faceSize,
                  child: Icon(icon, size: 20, color: iconColor),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The header's logo: the mock's 28 x 20 SVG (a `primary-container` half sun
/// on a `tertiary` horizon with the K in `on-primary-container`), painted.
class KiroLogo extends StatelessWidget {
  const KiroLogo({super.key});

  @override
  Widget build(BuildContext context) {
    return const ExcludeSemantics(
      child: SizedBox(
        width: 28,
        height: 20,
        child: CustomPaint(painter: _KiroLogoPainter()),
      ),
    );
  }
}

class _KiroLogoPainter extends CustomPainter {
  const _KiroLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 28, size.height / 20);
    // M2 17 C2 10.3726 7.37258 5 14 5 C20.6274 5 26 10.3726 26 17
    final sun = Path()
      ..moveTo(2, 17)
      ..cubicTo(2, 10.3726, 7.37258, 5, 14, 5)
      ..cubicTo(20.6274, 5, 26, 10.3726, 26, 17)
      ..close();
    canvas.drawPath(sun, Paint()..color = KiroTokens.primaryContainer);
    // M1 17.5 H27, 1.5 wide, round caps.
    canvas.drawLine(
      const Offset(1, 17.5),
      const Offset(27, 17.5),
      Paint()
        ..color = KiroTokens.tertiary
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round,
    );
    // The M (the mark's polygon at this size).
    final k = Path()
      ..moveTo(11.188, 14.5)
      ..lineTo(11.188, 9.5)
      ..lineTo(12.562, 9.5)
      ..lineTo(14, 11.875)
      ..lineTo(15.438, 9.5)
      ..lineTo(16.812, 9.5)
      ..lineTo(16.812, 14.5)
      ..lineTo(15.5, 14.5)
      ..lineTo(15.5, 11.75)
      ..lineTo(14.344, 13.625)
      ..lineTo(13.656, 13.625)
      ..lineTo(12.5, 11.75)
      ..lineTo(12.5, 14.5)
      ..close();
    canvas.drawPath(k, Paint()..color = KiroTokens.onPrimaryContainer);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _KiroLogoPainter oldDelegate) => false;
}
