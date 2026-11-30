import 'dart:math';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';

import '../domain/feature.dart';
import '../geo/format.dart';
import '../geo/geodesy.dart';
import '../state/settings.dart' show Units;

class _Label {
  _Label(this.text, this.center, this.size, this.color, this.total, this.feature);
  final String text;
  final Offset center;
  final Size size;
  final Color color;
  final bool total;
  final MeasureFeature feature;
  Rect get rect => Rect.fromCenter(center: center, width: size.width, height: size.height);
}

/// Screen-space labels for measure features. Constant on-screen size (>=14sp),
/// upright regardless of map rotation. Rules (tech plan §7):
///  - total label always shown (unless feature < ~12 px on screen)
///  - segment label only if the segment is long enough to hold it
///  - precision follows ground resolution; collisions: total beats segments
class MeasureLabels extends StatefulWidget {
  const MeasureLabels({
    super.key,
    required this.controller,
    required this.features,
    required this.draft,
    required this.onTap,
    this.units = Units.metric,
  });
  final Units units;
  final MapController controller;
  final List<MeasureFeature> features;
  final ValueListenable<Feature?> draft;
  final void Function(MeasureFeature) onTap;

  @override
  State<MeasureLabels> createState() => _MeasureLabelsState();
}

class _MeasureLabelsState extends State<MeasureLabels> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _ready = true);
    });
  }

  static const _style = TextStyle(fontSize: 14, color: Color(0xFF1B1B1B), height: 1.1);
  static const _h = 24.0;

  Size _measure(String t, bool bold) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: _style.copyWith(fontWeight: bold ? FontWeight.w700 : FontWeight.w500)),
      textDirection: TextDirection.ltr,
    )..layout();
    return Size(tp.width + 16, _h);
  }

  List<_Label> _compute(MapCamera cam, List<MeasureFeature> feats) {
    final mpp = metersPerPixel(cam.center.latitude, cam.zoom);
    final view = (Offset.zero & cam.nonRotatedSize).inflate(60);
    final totals = <_Label>[];
    final segs = <_Label>[];
    for (final f in feats) {
      final pts = f.points;
      if (pts.length < 2) continue;
      final sp = [for (final p in pts) cam.latLngToScreenOffset(p)];
      var minX = sp.first.dx, maxX = minX, minY = sp.first.dy, maxY = minY;
      for (final o in sp) {
        minX = min(minX, o.dx); maxX = max(maxX, o.dx);
        minY = min(minY, o.dy); maxY = max(maxY, o.dy);
      }
      if (max(maxX - minX, maxY - minY) < 12) continue; // too small to label
      final color = Color(f.style.color);

      // total
      String totalText;
      Offset anchor;
      if (f.area) {
        if (pts.length < 3) continue;
        totalText = formatArea(polygonArea(pts), units: widget.units);
        anchor = cam.latLngToScreenOffset(polygonCentroid(pts));
      } else {
        totalText = formatLength(pathLength(pts), mpp, units: widget.units);
        anchor = _alongPath(sp, 0.5);
      }
      if (view.contains(anchor)) {
        totals.add(_Label(totalText, anchor, _measure(totalText, true), color, true, f));
      }

      // segments (a line with one segment: total already says it)
      final n = f.area ? pts.length : pts.length - 1;
      if (n > 1 || f.area) {
        for (var i = 0; i < n; i++) {
          final a = pts[i], b = pts[(i + 1) % pts.length];
          final sa = sp[i], sb = sp[(i + 1) % pts.length];
          final text = formatLength(geodesicDistance(a, b), mpp, units: widget.units);
          final size = _measure(text, false);
          final screenLen = (sb - sa).distance;
          if (screenLen < size.width + 16) continue;
          final mid = (sa + sb) / 2;
          if (!view.contains(mid)) continue;
          segs.add(_Label(text, mid, size, color, false, f));
        }
      }
    }
    // greedy placement: totals first, then longest segments
    final placed = <_Label>[];
    bool free(_Label l) => placed.every((p) => !p.rect.inflate(2).overlaps(l.rect));
    for (final l in totals) {
      if (free(l)) placed.add(l);
    }
    for (final l in segs) {
      if (free(l)) placed.add(l);
    }
    return placed;
  }

  Offset _alongPath(List<Offset> sp, double frac) {
    var total = 0.0;
    for (var i = 1; i < sp.length; i++) {
      total += (sp[i] - sp[i - 1]).distance;
    }
    var target = total * frac;
    for (var i = 1; i < sp.length; i++) {
      final d = (sp[i] - sp[i - 1]).distance;
      if (target <= d && d > 0) return Offset.lerp(sp[i - 1], sp[i], target / d)!;
      target -= d;
    }
    return sp.last;
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const SizedBox.shrink();
    return StreamBuilder<MapEvent>(
      stream: widget.controller.mapEventStream,
      builder: (context, _) => ValueListenableBuilder<Feature?>(
        valueListenable: widget.draft,
        builder: (context, d, child) {
          final feats = [...widget.features, if (d is MeasureFeature) d];
          final labels = _compute(widget.controller.camera, feats);
          final draft = d;
          return Stack(children: [
            for (final l in labels)
              Positioned(
                left: l.rect.left,
                top: l.rect.top,
                width: l.size.width,
                height: l.size.height,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: identical(l.feature, draft) ? null : () => widget.onTap(l.feature),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: l.total ? 0.95 : 0.82),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: l.color, width: l.total ? 2 : 1),
                    ),
                    child: Text(l.text,
                        style: _style.copyWith(
                            fontWeight: l.total ? FontWeight.w700 : FontWeight.w500)),
                  ),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

String measureDetailText(MeasureFeature f, {Units units = Units.metric}) {
  final pts = f.points;
  final b = StringBuffer();
  final n = f.area ? pts.length : pts.length - 1;
  for (var i = 0; i < n; i++) {
    final d = geodesicDistance(pts[i], pts[(i + 1) % pts.length]);
    b.writeln('Segment ${i + 1}: ${formatLengthExact(d, units: units)}');
  }
  if (f.area) {
    b.writeln('Perimeter: ${formatLengthExact(pathLength(pts, closed: true), units: units)}');
    b.writeln('Area: ${formatArea(polygonArea(pts), units: units)}');
  } else {
    b.writeln('Total: ${formatLengthExact(pathLength(pts), units: units)}');
  }
  return b.toString().trimRight();
}

Future<void> showMeasureDetail(BuildContext context, MeasureFeature f,
    {Units units = Units.metric}) {
  final text = measureDetailText(f, units: units);
  return showDialog<void>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(f.area ? 'Area' : 'Distance'),
      content: SingleChildScrollView(child: Text(text, style: const TextStyle(fontSize: 16, height: 1.5))),
      actions: [
        TextButton(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: text));
            Navigator.pop(d);
          },
          child: const Text('Copy'),
        ),
        FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Close')),
      ],
    ),
  );
}
