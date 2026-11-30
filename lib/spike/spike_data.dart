import 'dart:math';
import 'dart:ui';

import 'package:latlong2/latlong.dart' show LatLng;

/// Reference zoom at which geometry is projected once.
const double kRefZoom = 15;

const _tileSize = 256.0;

/// Spherical Mercator world pixels at [zoom].
Offset projectMercator(double lat, double lon, double zoom) {
  final scale = _tileSize * pow(2, zoom);
  final x = (lon + 180) / 360 * scale;
  final s = sin(lat * pi / 180).clamp(-0.9999, 0.9999);
  final y = (0.5 - log((1 + s) / (1 - s)) / (4 * pi)) * scale;
  return Offset(x, y);
}

class SpikeFeature {
  SpikeFeature(this.path, this.bounds, this.color);
  final Path path; // world px at kRefZoom
  final Rect bounds;
  final Color color;
}

/// Random-walk polylines around [center]; [vertexTotal] vertices overall.
List<SpikeFeature> generateSpikeFeatures({
  required LatLng center,
  required int vertexTotal,
  int verticesPerFeature = 100,
  int seed = 42,
}) {
  final rnd = Random(seed);
  final count = vertexTotal ~/ verticesPerFeature;
  const palette = [
    Color(0xFFE53935),
    Color(0xFF1E88E5),
    Color(0xFF43A047),
    Color(0xFFFB8C00),
    Color(0xFF8E24AA),
  ];
  final origin = projectMercator(center.latitude, center.longitude, kRefZoom);
  final out = <SpikeFeature>[];
  for (var i = 0; i < count; i++) {
    // spread starts over ~ +-6000 px at z15 (~ +-30 km at lat 52)
    var p = origin +
        Offset((rnd.nextDouble() - .5) * 12000, (rnd.nextDouble() - .5) * 12000);
    final path = Path()..moveTo(p.dx, p.dy);
    for (var v = 1; v < verticesPerFeature; v++) {
      p += Offset((rnd.nextDouble() - .5) * 24, (rnd.nextDouble() - .5) * 24);
      path.lineTo(p.dx, p.dy);
    }
    out.add(SpikeFeature(path, path.getBounds(), palette[i % palette.length]));
  }
  return out;
}
