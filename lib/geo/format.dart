import 'dart:math';

import '../state/settings.dart' show Units;

const double _ftPerM = 3.280839895;
const double _ft2PerM2 = 10.76391042;
const double _acPerM2 = 1 / 4046.8564224;
const double _mi2PerM2 = 1 / 2589988.110336;

/// Smallest "nice" step (1/2/5 x 10^k) >= [x].
double niceCeil(double x) {
  if (x <= 0) return 0.01;
  final e = (log(x) / ln10).floorToDouble();
  final base = pow(10, e).toDouble();
  final m = x / base;
  final nice = m <= 1 ? 1 : (m <= 2 ? 2 : (m <= 5 ? 5 : 10));
  return nice * base;
}

String _fixed(double v, double step) {
  final dec = step >= 1 ? 0 : min(3, (-log(step) / ln10).ceil());
  return v.toStringAsFixed(dec);
}

/// Length label whose precision follows map resolution ([mPerPx]): never
/// finer than ~half a screen px of ground, never finer than 1 cm (0.1 ft).
String formatLength(double meters, double mPerPx, {Units units = Units.metric}) {
  if (units == Units.imperial) {
    final ft = meters * _ftPerM;
    if (ft >= 5280) {
      return '${(ft / 5280).toStringAsFixed(2)} mi';
    }
    final step = max(0.1, niceCeil(mPerPx * _ftPerM / 2));
    return '${_fixed((ft / step).round() * step, step)} ft';
  }
  final step = max(0.01, niceCeil(mPerPx / 2)); // ~half a screen pixel of ground
  final v = (meters / step).round() * step;
  if (v >= 1000) {
    final kStep = max(step, 10.0) / 1000; // km: at least 10 m steps
    return '${_fixed((meters / 1000 / kStep).round() * kStep, kStep)} km';
  }
  return '${_fixed(v, step)} m';
}

/// Exact (2-decimal) length for detail views.
String formatLengthExact(double meters, {Units units = Units.metric}) =>
    units == Units.imperial
        ? '${(meters * _ftPerM).toStringAsFixed(2)} ft'
        : '${meters.toStringAsFixed(2)} m';

String _sig(double v) {
  if (v >= 100) return v.round().toString();
  if (v >= 10) return v.toStringAsFixed(1);
  return v.toStringAsFixed(2);
}

/// Area label, 3 significant digits, unit by magnitude.
String formatArea(double m2, {Units units = Units.metric}) {
  if (units == Units.imperial) {
    final ft2 = m2 * _ft2PerM2;
    if (ft2 < 43560) return '${ft2 >= 100 ? ft2.round() : ft2.toStringAsFixed(1)} ft²';
    final ac = m2 * _acPerM2;
    if (ac < 640) return '${_sig(ac)} ac';
    return '${_sig(m2 * _mi2PerM2)} mi²';
  }
  if (m2 >= 1e6) return '${_sig(m2 / 1e6)} km²';
  if (m2 >= 1e4) return '${_sig(m2 / 1e4)} ha';
  return '${m2 >= 100 ? m2.round() : m2.toStringAsFixed(1)} m²';
}
