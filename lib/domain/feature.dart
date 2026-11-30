import 'dart:ui';

import 'package:latlong2/latlong.dart' show LatLng;

import '../geo/circle.dart';
import '../geo/mercator.dart';

enum ToolKind { pan, select, erase, freehand, line, polygon, circle, box }

/// Reference zoom at which geometry is projected once.
const double kRefZoom = 15;

class StyleSpec {
  const StyleSpec({required this.color, required this.widthRef});
  final int color; // ARGB
  /// Stroke width in screen px at [kRefZoom] (world-anchored model).
  final double widthRef;
}

LatLng _shift(LatLng p, Offset dRef) {
  final o = mercatorProject(p.latitude, p.longitude, kRefZoom) + dRef;
  return mercatorUnproject(o, kRefZoom);
}

/// Immutable drawn feature. Geometry is WGS84; [refPath] is cached world-px.
sealed class Feature {
  Feature({required this.id, required this.layerId, required this.style});
  final String id;
  final String layerId;
  final StyleSpec style;

  bool get closed => false;
  List<LatLng> get ring;

  /// Same feature moved by [dRef] world px at [kRefZoom].
  Feature translated(Offset dRef);

  late final List<Offset> refPts = [
    for (final p in ring) mercatorProject(p.latitude, p.longitude, kRefZoom)
  ];
  late final Path refPath = _build();
  late final Rect refBounds = refPath.getBounds();

  Path _build() {
    final path = Path();
    final pts = refPts;
    if (pts.isEmpty) return path;
    path.moveTo(pts.first.dx, pts.first.dy);
    if (pts.length == 1) path.lineTo(pts.first.dx + 0.01, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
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
  @override
  Feature translated(Offset d) => FreehandFeature(
      id: id, layerId: layerId, style: style, points: [for (final p in points) _shift(p, d)]);
}

class LineFeature extends Feature {
  LineFeature({required super.id, required super.layerId, required super.style, required this.points});
  final List<LatLng> points;
  @override
  List<LatLng> get ring => points;
  @override
  Feature translated(Offset d) => LineFeature(
      id: id, layerId: layerId, style: style, points: [for (final p in points) _shift(p, d)]);
}

class PolygonFeature extends Feature {
  PolygonFeature({required super.id, required super.layerId, required super.style, required this.points});
  final List<LatLng> points;
  @override
  bool get closed => true;
  @override
  List<LatLng> get ring => points;
  @override
  Feature translated(Offset d) => PolygonFeature(
      id: id, layerId: layerId, style: style, points: [for (final p in points) _shift(p, d)]);
}

class CircleFeature extends Feature {
  CircleFeature({required super.id, required super.layerId, required super.style, required this.center, required this.radiusM});
  final LatLng center;
  final double radiusM;
  @override
  bool get closed => true;
  @override
  late final List<LatLng> ring = circleRing(center, radiusM);
  @override
  Feature translated(Offset d) => CircleFeature(
      id: id, layerId: layerId, style: style, center: _shift(center, d), radiusM: radiusM);
}

/// Rotatable box: 4 corners stored explicitly (see tech plan §3).
class BoxFeature extends Feature {
  BoxFeature({required super.id, required super.layerId, required super.style, required this.corners});
  final List<LatLng> corners;
  @override
  bool get closed => true;
  @override
  List<LatLng> get ring => corners;
  @override
  Feature translated(Offset d) => BoxFeature(
      id: id, layerId: layerId, style: style, corners: [for (final p in corners) _shift(p, d)]);
}

String newFeatureId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36);
