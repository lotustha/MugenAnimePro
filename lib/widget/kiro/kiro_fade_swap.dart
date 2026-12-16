import 'package:flutter/material.dart';

/// Shows [placeholder] until [ready], then cross-fades to [child] instead of
/// snapping. With [animateSize] the height eases to the new content, so the
/// page below slides rather than jumps.
///
/// Only opacity and (optionally) one size animation: cheap enough for a
/// low-end phone. With the system's "remove animations" setting on, it swaps
/// at once.
class KiroFadeSwap extends StatelessWidget {
  const KiroFadeSwap({
    super.key,
    required this.ready,
    required this.placeholder,
    required this.child,
    this.animateSize = false,
    this.alignment = AlignmentDirectional.topStart,
  });

  final bool ready;
  final Widget placeholder;
  final Widget child;
  final bool animateSize;
  final AlignmentGeometry alignment;

  static const duration = Duration(milliseconds: 220);

  @override
  Widget build(BuildContext context) {
    final shown = ready ? child : placeholder;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return shown;
    Widget out = AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(
        alignment: alignment,
        children: [...previous, if (current != null) current],
      ),
      child: KeyedSubtree(key: ValueKey<bool>(ready), child: shown),
    );
    if (animateSize) {
      out = AnimatedSize(
        duration: duration,
        curve: Curves.easeOutCubic,
        alignment: alignment.resolve(
            Directionality.maybeOf(context) ?? TextDirection.ltr),
        child: out,
      );
    }
    return out;
  }
}
