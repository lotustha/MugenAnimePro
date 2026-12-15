import 'package:flutter/material.dart';
import 'package:suraj_anime/theme/app_color.dart';

/// The outlined pill of the Home language row; reused by "View all". The
/// selected pill is the off-white action fill with dark text.
/// [filled] gives the at-rest pill a `surface` fill instead of an outline; a
/// null [onTap] makes it a display-only pill.
class FilterPill extends StatelessWidget {
  const FilterPill({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.trailing,
    this.leading,
    this.filled = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool selected;
  final IconData? trailing;
  final IconData? leading;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.onAction : AppColors.text;
    final Color fill = selected
        ? AppColors.action
        : (filled ? AppColors.surface : Colors.transparent);
    final Color border = selected
        ? AppColors.action
        : (filled ? Colors.transparent : AppColors.border);
    final pill = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      height: 34,
      padding: EdgeInsets.only(
        left: leading == null ? 16 : 12,
        right: trailing == null ? 16 : 10,
      ),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[
            Icon(leading, size: 16, color: fg),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Mulish',
              color: fg,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 2),
            Icon(trailing, size: 18, color: fg),
          ],
        ],
      ),
    );
    if (onTap == null) {
      return SizedBox(height: 44, child: Center(child: pill));
    }
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        // 44 px tall tap target around a 34 px pill.
        child: SizedBox(height: 44, child: Center(child: pill)),
      ),
    );
  }
}
