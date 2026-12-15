import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/theme/app_color.dart';

import 'player_format.dart';

/// Seek bar: played / buffered / rest, intro and outro marks, a thicker track
/// and a time bubble while dragging. A drag seeks once, on release.
class PlayerScrubber extends StatefulWidget {
  const PlayerScrubber({
    super.key,
    required this.position,
    required this.duration,
    required this.buffered,
    this.intro,
    this.outro,
    required this.onSeek,
    this.onInteract,
  });

  final Duration position;
  final Duration duration;
  final Duration buffered;
  final SkipRange? intro;
  final SkipRange? outro;
  final ValueChanged<Duration> onSeek;
  final VoidCallback? onInteract;

  @override
  State<PlayerScrubber> createState() => _PlayerScrubberState();
}

class _PlayerScrubberState extends State<PlayerScrubber> {
  /// Fraction (0…1) under the finger while dragging.
  double? _drag;

  double _fractionAt(double dx, double width) =>
      width <= 0 ? 0 : (dx / width).clamp(0.0, 1.0);

  Duration _timeOf(double fraction) => Duration(
      milliseconds: (fraction * widget.duration.inMilliseconds).round());

  /// The time pill over the thumb, as wide as its text (`1:02:03` needs
  /// more than `03:12`), its left edge kept inside the bar.
  Widget _bubble(BuildContext context, double played, double width) {
    final label = formatPlayerTime(_timeOf(played));
    // Measured with the style the Text will actually get (the inherited
    // one merged in), so the pill is exactly as wide as what is drawn.
    final style = DefaultTextStyle.of(context).style.merge(_kBubbleStyle);
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final pill = painter.width + _kBubblePadding.horizontal;
    painter.dispose();
    final maxLeft = width - pill > 0 ? width - pill : 0.0;
    return Positioned(
      left: (played * width - pill / 2).clamp(0.0, maxLeft),
      top: -30,
      child: Container(
        padding: _kBubblePadding,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(label, maxLines: 1, softWrap: false, style: style),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.duration.inMilliseconds;
    if (total <= 0) return const SizedBox(height: 32);
    final marks = scrubberMarks(
        intro: widget.intro, outro: widget.outro, duration: widget.duration);
    return LayoutBuilder(builder: (context, c) {
      final width = c.maxWidth;
      final dragging = _drag != null;
      final played =
          (_drag ?? widget.position.inMilliseconds / total).clamp(0.0, 1.0);
      final buffered = (widget.buffered.inMilliseconds / total).clamp(0.0, 1.0);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          widget.onInteract?.call();
          widget.onSeek(_timeOf(_fractionAt(d.localPosition.dx, width)));
        },
        onHorizontalDragStart: (d) {
          widget.onInteract?.call();
          setState(() => _drag = _fractionAt(d.localPosition.dx, width));
        },
        onHorizontalDragUpdate: (d) {
          widget.onInteract?.call();
          setState(() => _drag = _fractionAt(d.localPosition.dx, width));
        },
        onHorizontalDragEnd: (_) {
          final f = _drag;
          setState(() => _drag = null);
          if (f != null) widget.onSeek(_timeOf(f));
        },
        onHorizontalDragCancel: () {
          if (_drag != null) setState(() => _drag = null);
        },
        child: SizedBox(
          height: 32,
          width: double.infinity,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _ScrubberPainter(
                    played: played,
                    buffered: buffered,
                    marks: marks,
                    dragging: dragging,
                  ),
                ),
              ),
              if (dragging) _bubble(context, played, width),
            ],
          ),
        ),
      );
    });
  }
}

const _kBubbleStyle = TextStyle(
  fontFamily: 'Mulish',
  fontSize: 13,
  fontWeight: FontWeight.w600,
  color: Colors.white,
);

const _kBubblePadding = EdgeInsets.symmetric(horizontal: 10, vertical: 4);

class _ScrubberPainter extends CustomPainter {
  _ScrubberPainter({
    required this.played,
    required this.buffered,
    required this.marks,
    required this.dragging,
  });

  final double played;
  final double buffered;
  final List<(double, double)> marks;
  final bool dragging;

  @override
  void paint(Canvas canvas, Size size) {
    final h = dragging ? 5.0 : 3.0;
    final r = dragging ? 8.0 : 6.0;
    final cy = size.height / 2;
    final w = size.width;
    RRect bar(double from, double to) => RRect.fromLTRBR(
        from * w, cy - h / 2, to * w, cy + h / 2, Radius.circular(h / 2));

    // Over the video: a white track, buffer and thumb. The played part is
    // the accent, and the skip ranges a soft tint of it.
    canvas.drawRRect(bar(0, 1), Paint()..color = Colors.white24);
    canvas.drawRRect(bar(0, buffered), Paint()..color = Colors.white38);
    canvas.drawRRect(bar(0, played), Paint()..color = AppColors.brand);
    final markPaint = Paint()..color = AppColors.hiAnimeSecondary;
    for (final m in marks) {
      canvas.drawRect(
          Rect.fromLTRB(m.$1 * w, cy - h / 2, m.$2 * w, cy + h / 2), markPaint);
    }
    final tx = (played * w).clamp(r, w - r > r ? w - r : r);
    canvas.drawCircle(Offset(tx, cy), r, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_ScrubberPainter o) =>
      o.played != played ||
      o.buffered != buffered ||
      o.dragging != dragging ||
      !listEquals(o.marks, marks);
}
