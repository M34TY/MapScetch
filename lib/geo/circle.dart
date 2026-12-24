import 'dart:math';

import 'package:latlong2/latlong.dart' show LatLng;

import 'geodesy.dart';

/// True ground circle on WGS84 as a ring of [n] points.
List<LatLng> circleRing(LatLng c, double radiusM, {int n = 96}) =>
    [for (var i = 0; i < n; i++) geodesicDestination(c, 2 * pi * i / n, radiusM)];
