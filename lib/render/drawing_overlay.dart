import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';

import '../domain/feature.dart';

/// Renders features with ONE canvas transform (no per-vertex reprojection).
class DrawingOverlay extends StatelessWidget {
  const DrawingOverlay({
    super.key,
    required this.features,
    required this.hidden,
    this.selectedId,
  });
  final List<Feature> features;
  final String? selectedId;

  /// Feature id temporarily hidden (while being dragged as a draft).
  final ValueListenable<String?> hidden;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    return MobileLayerTransformer(
      child: RepaintBoundary(
        child: ValueListenableBuilder<String?>(
          valueListenable: hidden,
          builder: (context, h, child) => CustomPaint(
            size: Size.infinite,
            painter: FeaturePainter(camera, features, hiddenId: h, selectedId: selectedId),
          ),
        ),
      ),
    );
  }
}

/// Draft (in-progress) shape; repaints on notifier only.
class DraftOverlay extends StatelessWidget {
  const DraftOverlay({super.key, required this.draft});
  final ValueNotifier<Feature?> draft;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    return MobileLayerTransformer(
      child: RepaintBoundary(
        child: ValueListenableBuilder<Feature?>(
          valueListenable: draft,
          builder: (context, f, child) => CustomPaint(
            size: Size.infinite,
            painter: FeaturePainter(camera, f == null ? const [] : [f]),
          ),
        ),
      ),
    );
  }
}

class FeaturePainter extends CustomPainter {
  FeaturePainter(this.camera, this.features, {this.hiddenId, this.selectedId});
  final MapCamera camera;
  final List<Feature> features;
  final String? hiddenId;
  final String? selectedId;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = pow(2, camera.zoom - kRefZoom).toDouble();
    final origin = camera.pixelOrigin;
    final view = camera.size; // rotated bounding box (layer canvas size)
    final visible = Rect.fromLTWH(
        origin.dx / scale, origin.dy / scale, view.width / scale, view.height / scale);

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..style = PaintingStyle.fill;
    final halo = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0x8800BFA5);
    for (final f in features) {
      if (f.id == hiddenId) continue;
      if (!visible.overlaps(f.refBounds.inflate(64 / scale))) continue;
      final screenW = (f.style.widthRef * scale).clamp(1.0, 1024.0);
      // Offset computed in doubles (large numbers cancel), drawn with small
      // local coordinates -> no float32 precision loss when zoomed in.
      final dx = f.refOrigin.dx * scale - origin.dx;
      final dy = f.refOrigin.dy * scale - origin.dy;
      canvas.save();
      canvas.translate(dx, dy);
      canvas.scale(scale);
      if (f.closed) {
        fill.color = Color(f.style.color).withValues(alpha: 0.18);
        canvas.drawPath(f.localPath, fill);
      }
      if (f.id == selectedId) {
        halo.strokeWidth = (screenW + 10) / scale;
        canvas.drawPath(f.localPath, halo);
      }
      stroke
        ..color = Color(f.style.color)
        ..strokeWidth = screenW / scale;
      canvas.drawPath(f.localPath, stroke);
      if (f is MeasureFeature) {
        final dot = Paint()..color = Color(f.style.color);
        final ring = Paint()..color = const Color(0xFFFFFFFF);
        final o = f.refOrigin;
        for (final p in f.refPts) {
          final c = Offset(p.dx - o.dx, p.dy - o.dy);
          canvas.drawCircle(c, 6 / scale, ring);
          canvas.drawCircle(c, 4 / scale, dot);
        }
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(FeaturePainter old) =>
      old.camera != camera ||
      !identical(old.features, features) ||
      old.hiddenId != hiddenId ||
      old.selectedId != selectedId ||
      features.length < 2;
}
