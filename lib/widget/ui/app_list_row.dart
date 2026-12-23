import 'package:flutter/material.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/ui/surface_card.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// A settings/list row: 56 tall (64 with a subtitle).
class AppListRow extends StatelessWidget {
  const AppListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.leading,
    this.trailing,
    this.chevron = false,
    this.onTap,
    this.titleColor,
    this.subtitleMaxLines = 1,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? leading;
  final Widget? trailing;
  final bool chevron;
  final VoidCallback? onTap;
  final Color? titleColor;

  /// Lines the subtitle may use. Above 1 the row grows past its min height.
  final int subtitleMaxLines;

  @override
  Widget build(BuildContext context) {
    final lead = leading ??
        (icon == null
            ? null
            : Icon(icon, size: 22, color: AppColors.textMuted));
    final hasSub = subtitle != null && subtitle!.isNotEmpty;
    final minH = hasSub ? 64.0 : 56.0;
    final grow = subtitleMaxLines > 1;
    final row = ConstrainedBox(
      constraints: grow
          ? BoxConstraints(minHeight: minH)
          : BoxConstraints.tightFor(height: minH),
      child: Padding(
        padding: EdgeInsets.symmetric(
            horizontal: 16, vertical: grow && hasSub ? 8 : 0),
        child: Row(
          children: [
            if (lead != null) ...[lead, const SizedBox(width: 14)],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: titleColor == null
                        ? kRowTitleStyle
                        : kRowTitleStyle.copyWith(color: titleColor),
                  ),
                  if (hasSub)
                    Text(
                      subtitle!,
                      maxLines: subtitleMaxLines,
                      overflow: TextOverflow.ellipsis,
                      style: kRowSubtitleStyle,
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            if (chevron) ...[
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right_rounded,
                  size: 22, color: AppColors.textMuted),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, child: row);
  }
}

/// Rows in one `surface` card with hairline dividers between them.
class AppListGroup extends StatelessWidget {
  const AppListGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: EdgeInsets.zero,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              const Divider(
                height: 1,
                thickness: 1,
                color: AppColors.border,
                indent: 52,
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// Off-white track with a dark thumb when on, as the primary action is.
class AppSwitch extends StatelessWidget {
  const AppSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Switch(
      value: value,
      onChanged: onChanged,
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? AppColors.action
            : AppColors.border,
      ),
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? AppColors.onAction
            : AppColors.textMuted,
      ),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    );
  }
}
