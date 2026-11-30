import 'dart:convert';

import 'package:latlong2/latlong.dart' show LatLng;

import '../domain/feature.dart';

String featureType(Feature f) => switch (f) {
      FreehandFeature() => 'freehand',
      LineFeature() => 'line',
      PolygonFeature() => 'polygon',
      CircleFeature() => 'circle',
      BoxFeature() => 'box',
      MeasureFeature(area: false) => 'measure_line',
      MeasureFeature() => 'measure_area',
    };

List<List<double>> _enc(List<LatLng> pts) =>
    [for (final p in pts) [p.latitude, p.longitude]];

List<LatLng> _dec(dynamic l) =>
    [for (final p in (l as List)) LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble())];

String encodeGeom(Feature f) => jsonEncode(switch (f) {
      FreehandFeature() => {'p': _enc(f.points)},
      LineFeature() => {'p': _enc(f.points)},
      PolygonFeature() => {'p': _enc(f.points)},
      BoxFeature() => {'p': _enc(f.corners)},
      MeasureFeature() => {'p': _enc(f.points)},
      CircleFeature() => {
          'c': [f.center.latitude, f.center.longitude],
          'r': f.radiusM,
        },
    });

String encodeStyle(StyleSpec s) => jsonEncode({'color': s.color, 'w': s.widthRef});

StyleSpec decodeStyle(String json) {
  final m = jsonDecode(json) as Map<String, dynamic>;
  return StyleSpec(color: (m['color'] as num).toInt(), widthRef: (m['w'] as num).toDouble());
}

/// (minLat, minLon, maxLat, maxLon) for spatial queries / diagnostics.
(double, double, double, double) featureBbox(Feature f) {
  final pts = f.ring;
  var a = pts.first.latitude, b = pts.first.longitude, c = a, d = b;
  for (final p in pts) {
    if (p.latitude < a) a = p.latitude;
    if (p.latitude > c) c = p.latitude;
    if (p.longitude < b) b = p.longitude;
    if (p.longitude > d) d = p.longitude;
  }
  return (a, b, c, d);
}

Feature decodeFeature({
  required String id,
  required String layerId,
  required String type,
  required String geom,
  required String style,
}) {
  final g = jsonDecode(geom) as Map<String, dynamic>;
  final st = decodeStyle(style);
  switch (type) {
    case 'freehand':
      return FreehandFeature(id: id, layerId: layerId, style: st, points: _dec(g['p']));
    case 'line':
      return LineFeature(id: id, layerId: layerId, style: st, points: _dec(g['p']));
    case 'polygon':
      return PolygonFeature(id: id, layerId: layerId, style: st, points: _dec(g['p']));
    case 'box':
      return BoxFeature(id: id, layerId: layerId, style: st, corners: _dec(g['p']));
    case 'measure_line':
      return MeasureFeature(id: id, layerId: layerId, style: st, points: _dec(g['p']), area: false);
    case 'measure_area':
      return MeasureFeature(id: id, layerId: layerId, style: st, points: _dec(g['p']), area: true);
    case 'circle':
      final c = g['c'] as List;
      return CircleFeature(
          id: id, layerId: layerId, style: st,
          center: LatLng((c[0] as num).toDouble(), (c[1] as num).toDouble()),
          radiusM: (g['r'] as num).toDouble());
  }
  throw FormatException('Unknown feature type: $type');
}
