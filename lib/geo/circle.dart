import 'dart:math';

import 'package:latlong2/latlong.dart' show LatLng;

const _earthR = 6371008.8;

/// Ground circle as ring of [n] points (spherical direct problem).
/// NOTE: Phase 3 replaces this with Karney (WGS84) for measure accuracy.
List<LatLng> circleRing(LatLng c, double radiusM, {int n = 96}) {
  final d = radiusM / _earthR;
  final lat1 = c.latitudeInRad, lon1 = c.longitudeInRad;
  final out = <LatLng>[];
  for (var i = 0; i < n; i++) {
    final b = 2 * pi * i / n;
    final lat2 =
        asin(sin(lat1) * cos(d) + cos(lat1) * sin(d) * cos(b));
    final lon2 = lon1 +
        atan2(sin(b) * sin(d) * cos(lat1), cos(d) - sin(lat1) * sin(lat2));
    out.add(LatLng(lat2 * 180 / pi, ((lon2 * 180 / pi + 540) % 360) - 180));
  }
  return out;
}
