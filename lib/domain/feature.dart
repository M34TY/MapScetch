import 'dart:math';
import 'dart:ui';

import 'package:latlong2/latlong.dart' show LatLng;

import '../geo/circle.dart';
import '../geo/geodesy.dart';
import '../geo/mercator.dart';

enum ToolKind {
  pan, select, erase, erasePart,
  freehand, line, polygon, circle, box,
  measureLine, measureArea,
}

bool isVertexTool(ToolKind t) =>
    t == ToolKind.line || t == ToolKind.polygon || t == ToolKind.measureLine || t == ToolKind.measureArea;

int minVertices(ToolKind t) =>
    (t == ToolKind.polygon || t == ToolKind.measureArea) ? 3 : 2;

/// Reference zoom at which geometry is projected once.
const double kRefZoom = 15;

class StyleSpec {
  const StyleSpec({required this.color, required this.widthRef});
  final int color; // ARGB
  /// Stroke width in screen px at [kRefZoom] (world-anchored model).
  final double widthRef;
}

/// Point transform in world px at [kRefZoom].
typedef RefMap = Offset Function(Offset);

LatLng _map(LatLng p, RefMap m) =>
    mercatorUnproject(m(mercatorProject(p.latitude, p.longitude, kRefZoom)), kRefZoom);

/// Immutable drawn feature. Geometry is WGS84; [refPath] is cached world-px.
sealed class Feature {
  Feature({required this.id, required this.layerId, required this.style});
  final String id;
  final String layerId;
  final StyleSpec style;

  bool get closed => false;
  List<LatLng> get ring;

  /// Copy with every defining point passed through [map] and/or a new [style].
  Feature transformed({RefMap? map, StyleSpec? style});

  /// Same feature moved by [dRef] world px at [kRefZoom].
  Feature translated(Offset dRef) => transformed(map: (o) => o + dRef);

  /// Same feature rotated by [angle] rad (clockwise on screen) about [c].
  Feature rotated(double angle, Offset c) {
    final co = cos(angle), si = sin(angle);
    return transformed(map: (o) {
      final d = o - c;
      return Offset(c.dx + d.dx * co - d.dy * si, c.dy + d.dx * si + d.dy * co);
    });
  }

  Feature withStyle(StyleSpec s) => transformed(style: s);

  late final List<Offset> refPts = [
    for (final p in ring) mercatorProject(p.latitude, p.longitude, kRefZoom)
  ];

  /// Local origin (world px at [kRefZoom], full double precision).
  late final Offset refOrigin = refPts.isEmpty ? Offset.zero : refPts.first;

  /// Path relative to [refOrigin]. Small coordinates keep float32 (Skia)
  /// precise at any zoom; world-px paths (~8M px) lose >1px precision.
  late final Path localPath = _build();

  late final Rect refBounds = _bounds();

  Rect _bounds() {
    final pts = refPts;
    if (pts.isEmpty) return Rect.zero;
    var minX = pts.first.dx, maxX = minX, minY = pts.first.dy, maxY = minY;
    for (final p in pts) {
      if (p.dx < minX) minX = p.dx;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dy > maxY) maxY = p.dy;
    }
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  Path _build() {
    final path = Path();
    final pts = refPts;
    if (pts.isEmpty) return path;
    final o = refOrigin;
    path.moveTo(0, 0);
    if (pts.length == 1) path.lineTo(0.01, 0);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx - o.dx, pts[i].dy - o.dy);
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
  Feature transformed({RefMap? map, StyleSpec? style}) => FreehandFeature(
      id: id, layerId: layerId, style: style ?? this.style, 
      points: map == null ? points : [for (final p in points) _map(p, map)]);
}

class LineFeature extends Feature {
  LineFeature({required super.id, required super.layerId, required super.style, required this.points});
  final List<LatLng> points;
  @override
  List<LatLng> get ring => points;
  @override
  Feature transformed({RefMap? map, StyleSpec? style}) => LineFeature(
      id: id, layerId: layerId, style: style ?? this.style, 
      points: map == null ? points : [for (final p in points) _map(p, map)]);
}

class PolygonFeature extends Feature {
  PolygonFeature({required super.id, required super.layerId, required super.style, required this.points});
  final List<LatLng> points;
  @override
  bool get closed => true;
  @override
  List<LatLng> get ring => points;
  @override
  Feature transformed({RefMap? map, StyleSpec? style}) => PolygonFeature(
      id: id, layerId: layerId, style: style ?? this.style, 
      points: map == null ? points : [for (final p in points) _map(p, map)]);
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
  Feature transformed({RefMap? map, StyleSpec? style}) => CircleFeature(
      id: id, layerId: layerId, style: style ?? this.style, 
      center: map == null ? center : _map(center, map), radiusM: radiusM);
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
  Feature transformed({RefMap? map, StyleSpec? style}) => BoxFeature(
      id: id, layerId: layerId, style: style ?? this.style, 
      corners: map == null ? corners : [for (final p in corners) _map(p, map)]);
}

int _idSeq = 0;

/// Unique within the process even for ids made in the same microsecond.
String newFeatureId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${(_idSeq++).toRadixString(36)}';


/// Measurement (distance or area). Same geometry as line/polygon; labels are
/// rendered separately (see render/measure_labels.dart).
class MeasureFeature extends Feature {
  MeasureFeature({required super.id, required super.layerId, required super.style, required this.points, required this.area});
  final List<LatLng> points;
  final bool area;

  /// Cached geodesic values (labels are recomputed every frame).
  late final List<double> segments = [
    for (var i = 0; i < (area ? points.length : points.length - 1); i++)
      geodesicDistance(points[i], points[(i + 1) % points.length])
  ];
  late final double length = segments.fold(0.0, (a, b) => a + b);
  late final double areaM2 = area ? polygonArea(points) : 0;
  @override
  bool get closed => area;
  @override
  List<LatLng> get ring => points;
  @override
  Feature transformed({RefMap? map, StyleSpec? style}) => MeasureFeature(
      id: id, layerId: layerId, style: style ?? this.style, area: area,
      points: map == null ? points : [for (final p in points) _map(p, map)]);
}

Feature buildVertexFeature(ToolKind t,
    {required String id, required String layerId, required StyleSpec style, required List<LatLng> points}) {
  switch (t) {
    case ToolKind.polygon:
      return PolygonFeature(id: id, layerId: layerId, style: style, points: points);
    case ToolKind.measureLine:
      return MeasureFeature(id: id, layerId: layerId, style: style, points: points, area: false);
    case ToolKind.measureArea:
      return MeasureFeature(id: id, layerId: layerId, style: style, points: points, area: true);
    default:
      return LineFeature(id: id, layerId: layerId, style: style, points: points);
  }
}
