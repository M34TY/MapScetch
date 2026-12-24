import 'dart:convert';

import 'package:latlong2/latlong.dart' show LatLng;

import '../domain/feature.dart';
import '../state/state.dart';
import 'feature_codec.dart';

String _hex(int argb) => '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// RFC 7946 export of the whole project (hidden layers included; layer
/// visibility is a property). Circles become polygons + `radius_m`; colours
/// use the common simplestyle names so other map tools show them.
String projectToGeoJson(ProjectState s) {
  List<double> pos(LatLng p) => [
        double.parse(p.longitude.toStringAsFixed(8)),
        double.parse(p.latitude.toStringAsFixed(8)),
      ];

  Map<String, Object?> geometry(Feature f) {
    var pts = f.ring;
    if (!f.closed) {
      return {'type': 'LineString', 'coordinates': [for (final p in pts) pos(p)]};
    }
    // exterior rings are counter-clockwise and explicitly closed
    var a = 0.0;
    for (var i = 0; i < pts.length; i++) {
      final p = pts[i], q = pts[(i + 1) % pts.length];
      a += p.longitude * q.latitude - q.longitude * p.latitude;
    }
    if (a < 0) pts = pts.reversed.toList();
    return {
      'type': 'Polygon',
      'coordinates': [
        [for (final p in pts) pos(p), pos(pts.first)]
      ],
    };
  }

  return const JsonEncoder.withIndent(' ').convert({
    'type': 'FeatureCollection',
    'name': s.projectName,
    'features': [
      for (final l in s.layers)
        for (final f in s.features)
          if (f.layerId == l.id && f.ring.length >= (f.closed ? 3 : 2))
            {
              'type': 'Feature',
              'id': f.id,
              'geometry': geometry(f),
              'properties': {
                'layer': l.name,
                'layer_visible': l.visible,
                'kind': featureType(f),
                'stroke': _hex(f.style.color),
                if (f.closed) ...{'fill': _hex(f.style.color), 'fill-opacity': 0.18},
                if (f is CircleFeature) ...{
                  'center': pos(f.center),
                  'radius_m': double.parse(f.radiusM.toStringAsFixed(3)),
                },
                if (f is MeasureFeature) ...{
                  'length_m': double.parse(f.length.toStringAsFixed(3)),
                  if (f.area) 'area_m2': double.parse(f.areaM2.toStringAsFixed(3)),
                },
              },
            },
    ],
  });
}
