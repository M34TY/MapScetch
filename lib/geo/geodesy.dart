import 'dart:math';

import 'package:latlong2/latlong.dart' show LatLng;

// WGS84
const double _a = 6378137.0;
const double _f = 1 / 298.257223563;
const double _b = _a * (1 - _f);
const double _e2 = _f * (2 - _f);

double _rad(double d) => d * pi / 180;

/// Geodesic distance (m) on WGS84, Vincenty inverse (sub-mm for normal
/// cases). Falls back to haversine if it fails to converge (near-antipodal).
double geodesicDistance(LatLng p1, LatLng p2) {
  if (p1.latitude == p2.latitude && p1.longitude == p2.longitude) return 0;
  final L = _rad(p2.longitude - p1.longitude);
  final U1 = atan((1 - _f) * tan(_rad(p1.latitude)));
  final U2 = atan((1 - _f) * tan(_rad(p2.latitude)));
  final sinU1 = sin(U1), cosU1 = cos(U1), sinU2 = sin(U2), cosU2 = cos(U2);
  var lambda = L;
  double sinSigma = 0, cosSigma = 0, sigma = 0, cosSqAlpha = 0, cos2SigmaM = 0;
  var i = 0;
  for (; i < 200; i++) {
    final sinL = sin(lambda), cosL = cos(lambda);
    sinSigma = sqrt(pow(cosU2 * sinL, 2) + pow(cosU1 * sinU2 - sinU1 * cosU2 * cosL, 2));
    if (sinSigma == 0) return 0;
    cosSigma = sinU1 * sinU2 + cosU1 * cosU2 * cosL;
    sigma = atan2(sinSigma, cosSigma);
    final sinAlpha = cosU1 * cosU2 * sinL / sinSigma;
    cosSqAlpha = 1 - sinAlpha * sinAlpha;
    cos2SigmaM = cosSqAlpha != 0 ? cosSigma - 2 * sinU1 * sinU2 / cosSqAlpha : 0;
    final C = _f / 16 * cosSqAlpha * (4 + _f * (4 - 3 * cosSqAlpha));
    final prev = lambda;
    lambda = L +
        (1 - C) * _f * sinAlpha *
            (sigma + C * sinSigma * (cos2SigmaM + C * cosSigma * (-1 + 2 * cos2SigmaM * cos2SigmaM)));
    if ((lambda - prev).abs() < 1e-12) break;
  }
  if (i >= 200) return _haversine(p1, p2);
  final uSq = cosSqAlpha * (_a * _a - _b * _b) / (_b * _b);
  final A = 1 + uSq / 16384 * (4096 + uSq * (-768 + uSq * (320 - 175 * uSq)));
  final B = uSq / 1024 * (256 + uSq * (-128 + uSq * (74 - 47 * uSq)));
  final dSigma = B * sinSigma *
      (cos2SigmaM + B / 4 * (cosSigma * (-1 + 2 * cos2SigmaM * cos2SigmaM) -
          B / 6 * cos2SigmaM * (-3 + 4 * sinSigma * sinSigma) * (-3 + 4 * cos2SigmaM * cos2SigmaM)));
  return _b * A * (sigma - dSigma);
}

/// Point at [dist] m from [p] along [azimuth] (rad, clockwise from north),
/// Vincenty direct on WGS84.
LatLng geodesicDestination(LatLng p, double azimuth, double dist) {
  if (dist == 0) return p;
  final sa = sin(azimuth), ca = cos(azimuth);
  final tanU1 = (1 - _f) * tan(_rad(p.latitude));
  final cosU1 = 1 / sqrt(1 + tanU1 * tanU1), sinU1 = tanU1 * cosU1;
  final sigma1 = atan2(tanU1, ca);
  final sinAlpha = cosU1 * sa;
  final cosSqAlpha = 1 - sinAlpha * sinAlpha;
  final uSq = cosSqAlpha * (_a * _a - _b * _b) / (_b * _b);
  final A = 1 + uSq / 16384 * (4096 + uSq * (-768 + uSq * (320 - 175 * uSq)));
  final B = uSq / 1024 * (256 + uSq * (-128 + uSq * (74 - 47 * uSq)));
  var sigma = dist / (_b * A);
  double sinS = 0, cosS = 0, c2m = 0;
  for (var i = 0; i < 100; i++) {
    c2m = cos(2 * sigma1 + sigma);
    sinS = sin(sigma);
    cosS = cos(sigma);
    final d = B * sinS *
        (c2m + B / 4 * (cosS * (-1 + 2 * c2m * c2m) -
            B / 6 * c2m * (-3 + 4 * sinS * sinS) * (-3 + 4 * c2m * c2m)));
    final next = dist / (_b * A) + d;
    final done = (next - sigma).abs() < 1e-12;
    sigma = next;
    if (done) break;
  }
  c2m = cos(2 * sigma1 + sigma);
  sinS = sin(sigma);
  cosS = cos(sigma);
  final x = sinU1 * sinS - cosU1 * cosS * ca;
  final lat = atan2(sinU1 * cosS + cosU1 * sinS * ca,
      (1 - _f) * sqrt(sinAlpha * sinAlpha + x * x));
  final lambda = atan2(sinS * sa, cosU1 * cosS - sinU1 * sinS * ca);
  final C = _f / 16 * cosSqAlpha * (4 + _f * (4 - 3 * cosSqAlpha));
  final L = lambda -
      (1 - C) * _f * sinAlpha * (sigma + C * sinS * (c2m + C * cosS * (-1 + 2 * c2m * c2m)));
  final lon = p.longitude + L * 180 / pi;
  return LatLng(lat * 180 / pi, ((lon + 540) % 360) - 180);
}

double _haversine(LatLng p1, LatLng p2) {
  const r = 6371008.8;
  final dLat = _rad(p2.latitude - p1.latitude);
  final dLon = _rad(p2.longitude - p1.longitude);
  final h = pow(sin(dLat / 2), 2) +
      cos(_rad(p1.latitude)) * cos(_rad(p2.latitude)) * pow(sin(dLon / 2), 2);
  return 2 * r * asin(sqrt(h));
}

double pathLength(List<LatLng> pts, {bool closed = false}) {
  var d = 0.0;
  for (var i = 1; i < pts.length; i++) {
    d += geodesicDistance(pts[i - 1], pts[i]);
  }
  if (closed && pts.length > 2) d += geodesicDistance(pts.last, pts.first);
  return d;
}

/// Polygon area (m^2). Planar-excess formula on a sphere with the local
/// Gaussian radius of curvature sqrt(M*N) at the centroid latitude: error
/// is negligible for street/city scale (<1e-4 at 100 km); ~0.3% worst case
/// for continent-size shapes (out of scope). Orientation-independent.
double polygonArea(List<LatLng> pts) {
  if (pts.length < 3) return 0;
  var lat0 = 0.0;
  for (final p in pts) {
    lat0 += p.latitude;
  }
  lat0 = _rad(lat0 / pts.length);
  final s2 = sin(lat0) * sin(lat0);
  final w = sqrt(1 - _e2 * s2);
  final n = _a / w; // prime vertical
  final m = _a * (1 - _e2) / (w * w * w); // meridian
  final r2 = m * n; // Gaussian curvature radius squared
  var sum = 0.0;
  for (var i = 0; i < pts.length; i++) {
    final p1 = pts[i], p2 = pts[(i + 1) % pts.length];
    var dl = _rad(p2.longitude - p1.longitude);
    if (dl > pi) dl -= 2 * pi;
    if (dl < -pi) dl += 2 * pi;
    sum += dl * (2 + sin(_rad(p1.latitude)) + sin(_rad(p2.latitude)));
  }
  return (sum * r2 / 2).abs();
}

/// Area-weighted centroid (planar on lat/lon; fine for label placement).
LatLng polygonCentroid(List<LatLng> pts) {
  var a = 0.0, cx = 0.0, cy = 0.0;
  for (var i = 0; i < pts.length; i++) {
    final p1 = pts[i], p2 = pts[(i + 1) % pts.length];
    final cr = p1.longitude * p2.latitude - p2.longitude * p1.latitude;
    a += cr;
    cx += (p1.longitude + p2.longitude) * cr;
    cy += (p1.latitude + p2.latitude) * cr;
  }
  if (a.abs() < 1e-18) {
    var x = 0.0, y = 0.0;
    for (final p in pts) {
      x += p.longitude;
      y += p.latitude;
    }
    return LatLng(y / pts.length, x / pts.length);
  }
  a *= 0.5;
  return LatLng(cy / (6 * a), cx / (6 * a));
}

/// Ground resolution (m per screen px) at [lat], [zoom] (256 px tiles).
double metersPerPixel(double lat, double zoom) =>
    156543.03392804097 * cos(_rad(lat)) / pow(2, zoom);
