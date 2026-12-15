import 'package:flutter/material.dart';
import 'package:suraj_anime/theme/app_color.dart';

TextStyle _text(bool compact) => TextStyle(
      fontFamily: 'Mulish',
      fontWeight: FontWeight.w600,
      fontSize: compact ? 13 : 15,
    );

ButtonStyle _style({
  required Color bg,
  required Color fg,
  Color? disabledBg,
  Color? disabledFg,
  required bool expand,
  required bool compact,
}) {
  final h = compact ? 36.0 : 48.0;
  return FilledButton.styleFrom(
    backgroundColor: bg,
    foregroundColor: fg,
    disabledBackgroundColor: disabledBg,
    disabledForegroundColor: disabledFg,
    minimumSize: expand ? Size.fromHeight(h) : Size(0, h),
    padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 20),
    shape: const StadiumBorder(),
    textStyle: _text(compact),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );
}

Widget _label(String label) =>
    Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);

/// Off-white pill, dark text: the one primary action of a screen.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.iconSize = 22,
    this.expand = true,
    this.compact = false,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final double iconSize;
  final bool expand;
  final bool compact;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final style = _style(
      bg: AppColors.action,
      fg: AppColors.onAction,
      disabledBg: AppColors.action.withValues(alpha: 0.38),
      disabledFg: AppColors.onAction.withValues(alpha: 0.54),
      expand: expand,
      compact: compact,
    );
    final onTap = loading ? null : onPressed;
    if (loading) {
      return FilledButton.icon(
        onPressed: onTap,
        style: style,
        icon: const SizedBox(
          width: 20,
          height: 20,
          // No track: the theme's is a dark ring, and a dark arc on it
          // does not look like it is moving.
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: AppColors.onAction,
            backgroundColor: Colors.transparent,
          ),
        ),
        label: _label(label),
      );
    }
    if (icon == null) {
      return FilledButton(onPressed: onTap, style: style, child: _label(label));
    }
    return FilledButton.icon(
      onPressed: onTap,
      style: style,
      icon: Icon(icon, size: iconSize),
      label: _label(label),
    );
  }
}

/// Faint off-white pill, off-white text: the secondary action next to a
/// primary one.
///
/// While [loading] it is disabled and shows a light spinner where its icon
/// was, the same shape [PrimaryButton] has.
class SecondaryButton extends StatelessWidget {
  const SecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.iconSize = 22,
    this.expand = true,
    this.compact = false,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final double iconSize;
  final bool expand;
  final bool compact;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final style = _style(
      bg: AppColors.actionSoft,
      fg: AppColors.text,
      expand: expand,
      compact: compact,
    );
    if (loading) {
      // Disabled while it runs, as PrimaryButton is: the spinner takes the
      // icon's place.
      return FilledButton.icon(
        onPressed: null,
        style: style,
        icon: const SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.text),
        ),
        label: _label(label),
      );
    }
    if (icon == null) {
      return FilledButton(
          onPressed: onPressed, style: style, child: _label(label));
    }
    return FilledButton.icon(
      onPressed: onPressed,
      style: style,
      icon: Icon(icon, size: iconSize),
      label: _label(label),
    );
  }
}
