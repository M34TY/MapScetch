import 'dart:math';
import 'dart:ui';

import '../domain/feature.dart';

double _segDist(Offset p, Offset a, Offset b) {
  final dx = b.dx - a.dx, dy = b.dy - a.dy;
  final len2 = dx * dx + dy * dy;
  if (len2 == 0) return (p - a).distance;
  final t = (((p.dx - a.dx) * dx + (p.dy - a.dy) * dy) / len2).clamp(0.0, 1.0);
  return (p - Offset(a.dx + t * dx, a.dy + t * dy)).distance;
}

/// [p] and [tolRef] are in world px at [kRefZoom].
/// Closed shapes hit inside or near outline; open shapes near the line.
bool hitFeature(Feature f, Offset p, double tolRef) {
  if (!f.refBounds.inflate(tolRef + f.style.widthRef).contains(p)) return false;
  if (f.closed && f.localPath.contains(p - f.refOrigin)) return true;
  final pts = f.refPts;
  final reach = tolRef + f.style.widthRef / 2;
  if (pts.length == 1) return (p - pts.first).distance <= reach;
  var best = double.infinity;
  for (var i = 1; i < pts.length; i++) {
    best = min(best, _segDist(p, pts[i - 1], pts[i]));
  }
  if (f.closed && pts.length > 2) best = min(best, _segDist(p, pts.last, pts.first));
  return best <= reach;
}
