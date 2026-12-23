import 'package:flutter/material.dart';

/// An icon button that sits on a picture: a white icon on a 40 dp
/// black-45% circle, inside a 48×48 tap target.
///
/// For full-bleed pages, where the kit's app bar would cover what the page
/// is showing. The circle keeps the icon readable over any picture.
class OverlayIconButton extends StatelessWidget {
  const OverlayIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  static const double _target = 48;
  static const double _circle = 40;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      // Its own sizes, whatever the theme asks of icon buttons.
      style: IconButton.styleFrom(
        fixedSize: const Size.square(_target),
        minimumSize: const Size.square(_target),
        maximumSize: const Size.square(_target),
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      icon: SizedBox.square(
        dimension: _circle,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.45),
            shape: BoxShape.circle,
          ),
          // Its own colour: on a picture a dimmed, disabled icon would
          // only be harder to see.
          child: Icon(icon, size: 22, color: Colors.white),
        ),
      ),
    );
  }
}
