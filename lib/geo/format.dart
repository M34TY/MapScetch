import 'dart:math';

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
/// finer than ~1 screen px of ground, never finer than 1 cm.
String formatLength(double meters, double mPerPx) {
  final step = max(0.01, niceCeil(mPerPx / 2)); // ~half a screen pixel of ground
  final v = (meters / step).round() * step;
  if (v >= 1000) {
    final kStep = max(step, 10.0) / 1000; // km: at least 10 m steps
    return '${_fixed((meters / 1000 / kStep).round() * kStep, kStep)} km';
  }
  return '${_fixed(v, step)} m';
}

/// Area label, 3 significant digits, unit by magnitude.
String formatArea(double m2) {
  String sig(double v) {
    if (v >= 100) return v.round().toString();
    if (v >= 10) return v.toStringAsFixed(1);
    return v.toStringAsFixed(2);
  }

  if (m2 >= 1e6) return '${sig(m2 / 1e6)} km²';
  if (m2 >= 1e4) return '${sig(m2 / 1e4)} ha';
  return '${m2 >= 100 ? m2.round() : m2.toStringAsFixed(1)} m²';
}
