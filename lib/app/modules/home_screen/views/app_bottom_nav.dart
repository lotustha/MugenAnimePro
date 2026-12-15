import 'package:flutter/material.dart';
import 'package:suraj_anime/app/modules/home_screen/home_tabs.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// The redesign's bottom bar (`surface-container-lowest`, a hairline on top,
/// 8 dp padding): up to five destinations, one for each
/// of the enabled [tabs] (Home, Manga, News, Wallpapers, My List), in that
/// order. [currentIndex] and [onTap] count along [tabs], so with Wallpapers
/// off My List is item 3. A [currentIndex] past the last destination (the
/// Settings page) selects nothing.
class AppBottomNav extends StatelessWidget {
  const AppBottomNav({
    super.key,
    required this.currentIndex,
    required this.onTap,
    this.tabs = HomeTab.values,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;

  /// The destinations, left to right. The shell passes the tabs the server
  /// config leaves on.
  final List<HomeTab> tabs;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;
    return SizedBox(
      height: kBottomNavHeight + inset,
      child: Material(
        color: KiroTokens.surfaceContainerLowest,
        shape: const Border(
            top: BorderSide(color: KiroTokens.outlineVariant, width: 1)),
        child: Padding(
          padding: EdgeInsets.only(
            left: KiroTokens.gutterSm,
            right: KiroTokens.gutterSm,
            top: KiroTokens.gutterSm,
            bottom: KiroTokens.gutterSm + inset,
          ),
          child: Row(
            children: [
              for (final (i, item) in tabs.map(homeDestinationOf).indexed)
                Expanded(
                  child: _NavItem(
                    label: item.label,
                    icon: i == currentIndex ? item.active : item.icon,
                    selected: i == currentIndex,
                    onTap: () => onTap(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color =
        selected ? KiroTokens.primary : KiroTokens.onSurfaceVariant;
    // The label below does not grow with the system text size, so a long
    // press shows it in a tooltip, which does. The tooltip stays out of the
    // semantics: the item already says its label, once.
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: InkResponse(
          onTap: onTap,
          containedInkWell: true,
          highlightShape: BoxShape.rectangle,
          // The mock's item: 22 px icon, label-sm, and a 20 x 2 bar under
          // the selected one, 4 apart.
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 22, color: color),
              const SizedBox(height: KiroTokens.gutterXs),
              _label(color),
              const SizedBox(height: KiroTokens.gutterXs),
              selected
                  ? Container(
                      key: const ValueKey('navMarker'),
                      width: 20,
                      height: 2,
                      decoration: const BoxDecoration(
                        color: KiroTokens.primaryContainer,
                        borderRadius: BorderRadius.all(Radius.circular(1)),
                      ),
                    )
                  : const SizedBox(height: 2),
            ],
          ),
        ),
      ),
    );
  }

  /// One line, never cut and never wider than the cell.
  ///
  /// With five items a cell is 68.8 dp on a 360 dp phone (the bar keeps 8
  /// at each side). So the label has the whole cell (no side padding) and
  /// its text scale is held at 1.0, as Flutter's own `BottomNavigationBar`
  /// does. All the labels are then one size at every system text size. The
  /// [FittedBox] is the guard for narrower phones: "Wallpapers" is drawn a
  /// little smaller instead of being cut to "Wallpap…".
  Widget _label(Color color) {
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.0,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: KiroText.labelSm.copyWith(color: color),
        ),
      ),
    );
  }
}
