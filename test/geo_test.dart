import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:mapscetch/geo/erase.dart';
import 'package:mapscetch/geo/format.dart';
import 'package:mapscetch/geo/geodesy.dart';
import 'package:mapscetch/state/settings.dart';

void main() {
  test('vincenty: Flinders Peak -> Buninyong (Vincenty paper) 54972.271 m', () {
    const a = LatLng(-(37 + 57 / 60 + 3.72030 / 3600), 144 + 25 / 60 + 29.52440 / 3600);
    const b = LatLng(-(37 + 39 / 60 + 10.15610 / 3600), 143 + 55 / 60 + 35.38390 / 3600);
    expect(geodesicDistance(a, b), closeTo(54972.271, 0.005));
  });

  test('1 degree of longitude at equator ~111319.49 m', () {
    expect(geodesicDistance(const LatLng(0, 0), const LatLng(0, 1)), closeTo(111319.49, 0.1));
  });

  test('1deg x 1deg cell at equator ~ 12308778361 m2 (GeographicLib), <0.5%', () {
    const cell = [LatLng(0, 0), LatLng(0, 1), LatLng(1, 1), LatLng(1, 0)];
    final a = polygonArea(cell);
    expect((a - 12308778361.47).abs() / 12308778361.47, lessThan(0.005));
  });

  test('100m x 100m square at lat 52 ~ 10000 m2 (<0.3%)', () {
    // ~100 m in lat and lon at 52N
    const dLat = 100 / 111300.0;
    final dLon = 100 / (111320.0 * 0.6157); // cos(52deg)
    final sq = [
      const LatLng(52, 4),
      LatLng(52, 4 + dLon),
      LatLng(52 + dLat, 4 + dLon),
      LatLng(52 + dLat, 4),
    ];
    expect(polygonArea(sq), closeTo(10000, 30));
    expect(polygonArea(sq.reversed.toList()), closeTo(10000, 30));
  });

  test('pathLength sums segments, closed adds closing edge', () {
    const p = [LatLng(0, 0), LatLng(0, 1), LatLng(1, 1)];
    expect(pathLength(p), closeTo(111319.49 + 110574.4, 100));
    expect(pathLength(p, closed: true), greaterThan(pathLength(p)));
  });

  test('formatLength adapts to resolution', () {
    expect(formatLength(12.34, 0.37), '12.4 m'); // step 0.2
    expect(formatLength(12.34, 0.02), '12.34 m'); // step 0.02
    expect(formatLength(12.34, 3.0), '12 m'); // step 2
    expect(formatLength(10250, 20), '10.25 km');
    expect(formatLength(3, 150), '0 m'); // finer than a pixel is meaningless
  });

  test('formatArea units', () {
    expect(formatArea(250), '250 m²');
    expect(formatArea(25000), '2.50 ha');
    expect(formatArea(3.2e6), '3.20 km²');
  });

  test('erasePolyline: cut middle of a straight line', () {
    final pieces = erasePolyline(
        [const Offset(0, 0), const Offset(100, 0)], const Offset(50, 0), 10)!;
    expect(pieces.length, 2);
    expect(pieces[0].last.dx, closeTo(40, 1e-9));
    expect(pieces[1].first.dx, closeTo(60, 1e-9));
  });

  test('erasePolyline: miss returns null; full cover returns empty', () {
    expect(erasePolyline([const Offset(0, 0), const Offset(100, 0)], const Offset(50, 50), 10),
        isNull);
    expect(
        erasePolyline([const Offset(45, 0), const Offset(55, 0)], const Offset(50, 0), 20),
        isEmpty);
  });

  test('erasePolyline: eraser at end trims, keeps one piece', () {
    final pieces = erasePolyline([const Offset(0, 0), const Offset(100, 0)], const Offset(100, 0), 10)!;
    expect(pieces.length, 1);
    expect(pieces.single.last.dx, closeTo(90, 1e-9));
  });

  test('imperial length/area formatting', () {
    expect(formatLength(10, 0.1, units: Units.imperial), '32.8 ft');
    expect(formatLength(3218.69, 10, units: Units.imperial), '2.00 mi');
    expect(formatLengthExact(100, units: Units.imperial), '328.08 ft');
    expect(formatArea(100, units: Units.imperial), '1076 ft²');
    expect(formatArea(8093.7, units: Units.imperial), '2.00 ac');
    expect(formatArea(5e6, units: Units.imperial), '1.93 mi²');
  });

  test('settings json round trip and bad input falls back', () {
    const s = AppSettings(theme: AppTheme.sun, units: Units.imperial, leftHanded: true, largeButtons: true);
    final r = AppSettings.fromJson(s.toJson());
    expect((r.theme, r.units, r.leftHanded, r.largeButtons),
        (AppTheme.sun, Units.imperial, true, true));
    expect(AppSettings.fromJson('garbage').theme, AppTheme.system);
    expect(AppSettings.fromJson('{"theme":99}').theme, AppTheme.sun); // clamped
  });
}
