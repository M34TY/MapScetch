import 'dart:ui';

import 'package:latlong2/latlong.dart' show LatLng;

import '../geo/circle.dart';
import '../spike/spike_data.dart' show kRefZoom, projectMercator;

enum ToolKind { pan, freehand, line, polygon, circle, box }

class StyleSpec {
  const StyleSpec({required this.color, required this.widthRef});
  final int color; // ARGB
  /// Stroke width in screen px at [kRefZoom] (world-anchored model).
  final double widthRef;
}

/// Immutable drawn feature. Geometry is WGS84; [refPath] is cached world-px.
sealed class Feature {
  Feature({required this.id, required this.layerId, required this.style});
  final String id;
  final String layerId;
  final StyleSpec style;

  bool get closed => false;
  List<LatLng> get ring;

  late final Path refPath = _build();
  late final Rect refBounds = refPath.getBounds();

  Path _build() {
    final path = Path();
    final pts = ring;
    if (pts.isEmpty) return path;
    var o = projectMercator(pts.first.latitude, pts.first.longitude, kRefZoom);
    path.moveTo(o.dx, o.dy);
    if (pts.length == 1) path.lineTo(o.dx + 0.01, o.dy);
    for (var i = 1; i < pts.length; i++) {
      o = projectMercator(pts[i].latitude, pts[i].longitude, kRefZoom);
      path.lineTo(o.dx, o.dy);
    }
    if (closed) path.close();
    return path;
  }
}

class FreehandFeature extends Feature {
  FreehandFeature({required super.id, required super.layerId, required super.style, required this.points});
  final List<LatLng> points;
  @override
  List<LatLng> get ring => points;
}

class LineFeature extends Feature {
  LineFeature({required super.id, required super.layerId, required super.style, required this.points});
  final List<LatLng> points;
  @override
  List<LatLng> get ring => points;
}

class PolygonFeature extends Feature {
  PolygonFeature({required super.id, required super.layerId, required super.style, required this.points});
  final List<LatLng> points;
  @override
  bool get closed => true;
  @override
  List<LatLng> get ring => points;
}

class CircleFeature extends Feature {
  CircleFeature({required super.id, required super.layerId, required super.style, required this.center, required this.radiusM});
  final LatLng center;
  final double radiusM;
  @override
  bool get closed => true;
  @override
  late final List<LatLng> ring = circleRing(center, radiusM);
}

/// Rotatable box: 4 corners stored explicitly (see tech plan §3).
class BoxFeature extends Feature {
  BoxFeature({required super.id, required super.layerId, required super.style, required this.corners});
  final List<LatLng> corners;
  @override
  bool get closed => true;
  @override
  List<LatLng> get ring => corners;
}

String newFeatureId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36);
