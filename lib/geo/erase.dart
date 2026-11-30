import 'dart:math';
import 'dart:ui';

/// Intersection of segment a->b with the open disc (c, r), as parameter
/// interval [t0, t1] clamped to [0, 1]; null if the segment misses the disc.
(double, double)? _segDisc(Offset a, Offset b, Offset c, double r) {
  final d = b - a;
  final f = a - c;
  final A = d.dx * d.dx + d.dy * d.dy;
  if (A == 0) return f.distance < r ? (0.0, 1.0) : null;
  final B = 2 * (f.dx * d.dx + f.dy * d.dy);
  final C = f.dx * f.dx + f.dy * f.dy - r * r;
  final disc = B * B - 4 * A * C;
  if (disc <= 0) return null;
  final sq = sqrt(disc);
  final t0 = (-B - sq) / (2 * A);
  final t1 = (-B + sq) / (2 * A);
  if (t1 <= 0 || t0 >= 1) return null;
  return (max(t0, 0.0), min(t1, 1.0));
}

/// Removes the part of polyline [pts] inside disc (c, r). Returns the
/// remaining pieces (each >= 2 points) or null if nothing was erased.
List<List<Offset>>? erasePolyline(List<Offset> pts, Offset c, double r) {
  if (pts.length < 2) return null;
  final pieces = <List<Offset>>[];
  var cur = <Offset>[];
  var changed = false;

  void flush() {
    if (cur.length >= 2) pieces.add(cur);
    cur = <Offset>[];
  }

  Offset lerp(Offset a, Offset b, double t) => a + (b - a) * t;

  if ((pts.first - c).distance >= r) cur.add(pts.first);
  for (var i = 1; i < pts.length; i++) {
    final a = pts[i - 1], b = pts[i];
    final iv = _segDisc(a, b, c, r);
    if (iv == null) {
      if (cur.isEmpty && (a - c).distance >= r) cur.add(a);
      cur.add(b);
      continue;
    }
    changed = true;
    final (t0, t1) = iv;
    if (t0 > 0) {
      if (cur.isEmpty) cur.add(a);
      cur.add(lerp(a, b, t0));
    }
    flush();
    if (t1 < 1) {
      cur = [lerp(a, b, t1), b];
    }
  }
  flush();
  return changed ? pieces : null;
}
