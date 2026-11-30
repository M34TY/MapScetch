import 'dart:math';
import 'dart:ui';

import '../domain/feature.dart' show kRefZoom;
import '../geo/mercator.dart';

import 'package:latlong2/latlong.dart' show LatLng;


// kRefZoom lives in domain/feature.dart

Offset projectMercator(double lat, double lon, double zoom) =>
    mercatorProject(lat, lon, zoom);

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
