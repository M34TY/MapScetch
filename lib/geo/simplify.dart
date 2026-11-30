import 'dart:ui';

/// Douglas–Peucker on screen/world pixel points. Keeps endpoints.
List<int> douglasPeuckerIndices(List<Offset> pts, double tolerance) {
  final n = pts.length;
  if (n <= 2) return List.generate(n, (i) => i);
  final keep = List<bool>.filled(n, false)
    ..[0] = true
    ..[n - 1] = true;
  final stack = <(int, int)>[(0, n - 1)];
  while (stack.isNotEmpty) {
    final (a, b) = stack.removeLast();
    var maxD = -1.0;
    var idx = -1;
    for (var i = a + 1; i < b; i++) {
      final d = _perp(pts[i], pts[a], pts[b]);
      if (d > maxD) {
        maxD = d;
        idx = i;
      }
    }
    if (maxD > tolerance && idx != -1) {
      keep[idx] = true;
      stack.add((a, idx));
      stack.add((idx, b));
    }
  }
  return [
    for (var i = 0; i < n; i++)
      if (keep[i]) i
  ];
}

double _perp(Offset p, Offset a, Offset b) {
  final dx = b.dx - a.dx, dy = b.dy - a.dy;
  final len2 = dx * dx + dy * dy;
  if (len2 == 0) return (p - a).distance;
  final t = (((p.dx - a.dx) * dx + (p.dy - a.dy) * dy) / len2).clamp(0.0, 1.0);
  return (p - Offset(a.dx + t * dx, a.dy + t * dy)).distance;
}
