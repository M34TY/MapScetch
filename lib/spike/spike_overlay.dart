import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../domain/feature.dart' show kRefZoom;
import 'spike_data.dart';

/// Phase 0 overlay: all geometry pre-projected at [kRefZoom]; per frame we
/// apply ONE canvas transform (translate+scale). No per-vertex reprojection.
class SpikeOverlay extends StatelessWidget {
  const SpikeOverlay({
    super.key,
    required this.features,
    required this.widthRefPx,
    required this.cull,
  });

  final List<SpikeFeature> features;
  final double widthRefPx;
  final bool cull;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    return MobileLayerTransformer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _SpikePainter(camera, features, widthRefPx, cull),
        ),
      ),
    );
  }
}

class _SpikePainter extends CustomPainter {
  _SpikePainter(this.camera, this.features, this.widthRefPx, this.cull);

  final MapCamera camera;
  final List<SpikeFeature> features;
  final double widthRefPx;
  final bool cull;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = pow(2, camera.zoom - kRefZoom).toDouble();
    final origin = camera.pixelOrigin;
    // Visible rect in reference-zoom world px.
    final view = camera.nonRotatedSize;
    final visible = Rect.fromLTWH(
      origin.dx / scale,
      origin.dy / scale,
      view.width / scale,
      view.height / scale,
    );

    // Width model: widthRef * 2^(zoom-ref), clamped to [1, 64] screen px.
    final screenW = (widthRefPx * scale).clamp(1.0, 64.0);

    canvas.save();
    canvas.translate(-origin.dx, -origin.dy);
    canvas.scale(scale);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = screenW / scale;
    for (final f in features) {
      if (cull && !visible.overlaps(f.bounds)) continue;
      paint.color = f.color;
      canvas.drawPath(f.path, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SpikePainter old) =>
      old.camera != camera ||
      old.features != features ||
      old.widthRefPx != widthRefPx ||
      old.cull != cull;
}
