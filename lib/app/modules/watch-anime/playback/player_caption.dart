import 'dart:math' as math;

import 'package:flutter/material.dart';

const _kCaptionInk = Color(0xE6000000);

/// Room the control bar takes at the bottom of either player while it shows.
const double kCaptionControlsClearance = 104;

/// A little more room under the line than the twentieth alone, which the
/// owner found sat too low on the phone.
const double kCaptionRaise = 5;

/// How long a caption takes to move when the controls come or go.
const Duration kCaptionMove = Duration(milliseconds: 200);

/// Where a caption sits on a [screen] showing a [video] of that size drawn
/// with [fit]: as streaming services place it, just inside the bottom of the
/// picture (a twentieth of its height up), not a fixed distance from the
/// bottom of the screen; and clear of the control bar while [controlsVisible].
/// The sides keep a margin inside the picture so a long line wraps over it
/// rather than running to the screen edge.
///
/// Returns the padding to put around a bottom-centred caption. Unknown sizes
/// fall back to the picture filling the screen.
EdgeInsets captionInsets({
  required Size screen,
  required Size video,
  required BoxFit fit,
  required bool controlsVisible,
  double controlsClearance = kCaptionControlsClearance,
}) {
  if (screen.isEmpty) return const EdgeInsets.fromLTRB(24, 0, 24, 24);
  final source = video.isEmpty ? screen : video;
  final drawn = applyBoxFit(fit, source, screen).destination;
  final rect = Alignment.center.inscribe(drawn, Offset.zero & screen);
  // What of the picture is on screen (cover/fill can draw past the edges).
  final shown = rect.intersect(Offset.zero & screen);
  final pic = shown.isEmpty ? Offset.zero & screen : shown;

  final lift = pic.height * 0.05;
  var bottom =
      (screen.height - pic.bottom) + math.max(12.0, lift) + kCaptionRaise;
  if (controlsVisible) bottom = math.max(bottom, controlsClearance);

  final side = pic.width * 0.08;
  final left = math.max(16.0, pic.left + side);
  final right = math.max(16.0, (screen.width - pic.right) + side);
  return EdgeInsets.fromLTRB(left, 0, right, bottom);
}

/// A caption [child] placed by [captionInsets] in the space this widget is
/// given, moving smoothly when [controlsVisible] changes.
class PlacedCaption extends StatelessWidget {
  const PlacedCaption({
    super.key,
    required this.video,
    required this.fit,
    required this.controlsVisible,
    required this.child,
  });

  final Size video;
  final BoxFit fit;
  final bool controlsVisible;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) => AnimatedPadding(
          duration: kCaptionMove,
          curve: Curves.easeOutCubic,
          padding: captionInsets(
            screen: c.biggest,
            video: video,
            fit: fit,
            controlsVisible: controlsVisible,
          ),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: IgnorePointer(child: child),
          ),
        ),
      );
}

/// What keeps bare white captions readable on a white frame: a copy of the
/// text 1.5 px towards each corner, which reads as an outline, and one soft
/// shadow under it.
const _kCaptionOutline = <Shadow>[
  Shadow(offset: Offset(-1.5, -1.5), blurRadius: 1, color: _kCaptionInk),
  Shadow(offset: Offset(1.5, -1.5), blurRadius: 1, color: _kCaptionInk),
  Shadow(offset: Offset(-1.5, 1.5), blurRadius: 1, color: _kCaptionInk),
  Shadow(offset: Offset(1.5, 1.5), blurRadius: 1, color: _kCaptionInk),
  Shadow(offset: Offset(0, 1), blurRadius: 3, color: _kCaptionInk),
];

/// A caption as every player in the app draws it: bare white text with a
/// black outline, or plain white text on a black 70% box when the viewer has
/// turned the [background] on.
class PlayerCaptionText extends StatelessWidget {
  const PlayerCaptionText(
    this.text, {
    super.key,
    required this.fontSize,
    required this.background,
  });

  final String text;
  final double fontSize;
  final bool background;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: Colors.white,
        fontSize: fontSize,
        // Heavier only where there is no box to carry the text. Mulish ships
        // 400 and 700, so w600 draws bold: right for an outline, too much on
        // the box.
        fontWeight: background ? FontWeight.normal : FontWeight.w600,
        height: 1.25,
        shadows: background ? null : _kCaptionOutline,
      ),
    );
    if (!background) return label;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xB3000000),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: label,
      ),
    );
  }
}
