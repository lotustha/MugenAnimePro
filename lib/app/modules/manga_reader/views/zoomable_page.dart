import 'package:flutter/material.dart';

/// A paged-reader page that can be pinch-zoomed AND dragged around while
/// zoomed.
///
/// Pan is enabled only while actually zoomed in: at 1× the pager (or the
/// fit-width page's own vertical scroll) keeps its drags, past 1× the viewer
/// takes them so the reader can explore the page. Double-tap toggles between
/// fit and 2.5× around the tapped point.
class ZoomablePage extends StatefulWidget {
  final Widget child;

  /// Fires when the page crosses between fit and zoomed, so the pager can
  /// stop turning pages while the reader explores this one.
  final ValueChanged<bool>? onZoomChanged;
  const ZoomablePage({super.key, required this.child, this.onZoomChanged});

  @override
  State<ZoomablePage> createState() => _ZoomablePageState();
}

class _ZoomablePageState extends State<ZoomablePage> {
  static const _doubleTapScale = 2.5;

  final _ctrl = TransformationController();
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_onTransform);
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onTransform);
    _ctrl.dispose();
    super.dispose();
  }

  void _onTransform() {
    // getMaxScaleOnAxis() is the uniform scale for our scale-only transforms.
    final z = _ctrl.value.getMaxScaleOnAxis() > 1.02;
    if (z != _zoomed) {
      setState(() => _zoomed = z);
      widget.onZoomChanged?.call(z);
    }
  }

  void _toggleZoom(TapDownDetails d) {
    if (_zoomed) {
      _ctrl.value = Matrix4.identity();
      return;
    }
    // Zoom toward the tapped point, not the page centre.
    const s = _doubleTapScale;
    final p = d.localPosition;
    _ctrl.value = Matrix4.identity()
      ..translateByDouble(-p.dx * (s - 1), -p.dy * (s - 1), 0, 1)
      ..scaleByDouble(s, s, s, 1);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTapDown: _toggleZoom,
      onDoubleTap: () {}, // required for onDoubleTapDown to fire
      child: InteractiveViewer(
        transformationController: _ctrl,
        maxScale: 4,
        // Only claim drags once zoomed — otherwise the pager can't turn.
        panEnabled: _zoomed,
        child: widget.child,
      ),
    );
  }
}
