import 'dart:math';
import 'dart:ui';

import 'package:latlong2/latlong.dart' show LatLng;

const double _tile = 256.0;

/// Spherical Mercator world pixels at [zoom].
Offset mercatorProject(double lat, double lon, double zoom) {
  final scale = _tile * pow(2, zoom);
  final x = (lon + 180) / 360 * scale;
  final s = sin(lat * pi / 180).clamp(-0.9999, 0.9999);
  final y = (0.5 - log((1 + s) / (1 - s)) / (4 * pi)) * scale;
  return Offset(x, y);
}

LatLng mercatorUnproject(Offset p, double zoom) {
  final scale = _tile * pow(2, zoom);
  final lon = p.dx / scale * 360 - 180;
  final n = pi - 2 * pi * p.dy / scale;
  final lat = 180 / pi * atan(0.5 * (exp(n) - exp(-n)));
  return LatLng(lat, lon);
}
