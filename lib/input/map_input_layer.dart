import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart' show Distance, LatLng;

import '../domain/feature.dart';
import '../geo/simplify.dart';
import '../geo/erase.dart';
import '../geo/hit_test.dart';
import '../geo/mercator.dart';
import '../state/state.dart';
import 'draw_session.dart';

enum _Role { draw, nav, ignored }

class _Ptr {
  _Ptr(this.kind, this.pos, this.role);
  final PointerDeviceKind kind;
  Offset pos;
  _Role role;
}

/// Single pointer router: decides per pointer whether it draws or navigates
/// (pan / pinch-zoom / rotate). flutter_map's own gestures are disabled.
/// Rules: see docs/PLAN_TECHNICAL.md §6.
class MapInputLayer extends ConsumerStatefulWidget {
  const MapInputLayer({
    super.key,
    required this.controller,
    required this.session,
    required this.onMessage,
  });
  final MapController controller;
  final DrawSession session;
  final void Function(String) onMessage;

  @override
  ConsumerState<MapInputLayer> createState() => _MapInputLayerState();
}

class _MapInputLayerState extends ConsumerState<MapInputLayer> {
  static const _palmWindow = Duration(milliseconds: 300);

  final _ptrs = <int, _Ptr>{};
  int? _drawPointer;
  DateTime _lastStylus = DateTime.fromMillisecondsSinceEpoch(0);

  // freehand/circle/box capture
  final _scr = <Offset>[];
  List<LatLng> _fhPts = [];
  Offset? _anchor;
  Offset? _downPos;

  /// Tool of the stroke in progress; differs from the toolbar tool while the
  /// S Pen side button (or an eraser tip) is used as a temporary eraser.
  ToolKind? _strokeTool;

  // select / move / rotate
  static const _handleR = 26.0; // touch radius of the rotate handle
  Offset? _rotCenter; // world px at kRefZoom
  double _rotStart = 0;
  Feature? _dragF;
  LatLng? _dragStartLL;

  // line/polygon double-tap finish
  DateTime _lastVertexAt = DateTime.fromMillisecondsSinceEpoch(0);

  // navigation gesture start state
  MapCamera? _navCam;
  List<int> _navIds = const [];
  Map<int, Offset> _navStart = {};
  double _alpha0 = 0, _k = 1;

  @override
  void initState() {
    super.initState();
    widget.session.onFinish = finish;
    widget.session.onBackVertex = backVertex;
  }

  @override
  void dispose() {
    widget.session.onFinish = null;
    widget.session.onBackVertex = null;
    super.dispose();
  }

  void backVertex() {
    final pts = widget.session.pending.value;
    if (pts.isEmpty) return;
    final next = pts.sublist(0, pts.length - 1);
    widget.session.setPending(next);
    if (next.isEmpty) {
      widget.session.setDraft(null);
    } else {
      final d = widget.session.draft.value;
      final ts = ref.read(toolProvider);
      final s = _style(ts);
      widget.session.setDraft(buildVertexFeature(ts.tool,
          id: 'draft', layerId: 'default', style: s, points: next));
      if (d == null) return;
    }
  }

  String get _layerId => ref.read(projectProvider).activeLayerId;

  /// Topmost feature under [screen] on visible, unlocked layers.
  Feature? _hit(Offset screen) {
    final ps = ref.read(projectProvider);
    final ll = _ll(screen);
    final p = mercatorProject(ll.latitude, ll.longitude, kRefZoom);
    final scale = pow(2, _cam.zoom - kRefZoom).toDouble();
    final tol = 14 / scale;
    for (final f in ps.features.reversed) {
      final l = ps.layerById(f.layerId);
      if (l == null || !l.visible || l.locked) continue;
      if (hitFeature(f, p, tol)) return f;
    }
    return null;
  }

  /// Non-null when creating on the active layer is not allowed.
  String? _blocked(ToolKind t) {
    if (t == ToolKind.pan || t == ToolKind.select || t == ToolKind.erase || t == ToolKind.erasePart) return null;
    final l = ref.read(projectProvider).activeLayer;
    if (!l.visible) return "Layer '${l.name}' is hidden";
    if (l.locked) return "Layer '${l.name}' is locked";
    return null;
  }

  MapCamera get _cam => widget.controller.camera;
  LatLng _ll(Offset o) => _cam.screenOffsetToLatLng(o);

  bool _isStylus(PointerDeviceKind k) =>
      k == PointerDeviceKind.stylus || k == PointerDeviceKind.invertedStylus;

  bool _allowed(PointerDeviceKind k, DrawInput m) {
    switch (m) {
      case DrawInput.stylusOnly:
        return _isStylus(k);
      case DrawInput.stylusAndFinger:
        return _isStylus(k) || k == PointerDeviceKind.touch;
      case DrawInput.fingerOnly:
        return k == PointerDeviceKind.touch;
    }
  }

  bool get _stylusNear =>
      DateTime.now().difference(_lastStylus) < _palmWindow ||
      _ptrs.values.any((p) => _isStylus(p.kind));

  StyleSpec _style(ToolState ts) {
    final scale = pow(2, _cam.zoom - kRefZoom).toDouble();
    return StyleSpec(color: ts.color, widthRef: ts.sizePx / scale);
  }

  // ---------------- pointer events ----------------

  void _onDown(PointerDownEvent e) {
    final ts = ref.read(toolProvider);
    final stylus = _isStylus(e.kind);
    if (stylus) _lastStylus = DateTime.now();

    // Palm rejection: ignore finger while pen is near (unless finger-only mode).
    if (e.kind == PointerDeviceKind.touch &&
        ts.input != DrawInput.fingerOnly &&
        _stylusNear) {
      _ptrs[e.pointer] = _Ptr(e.kind, e.localPosition, _Role.ignored);
      return;
    }

    final navTouches = _ptrs.values.where((p) => p.role == _Role.nav).length;
    final canDraw = ts.tool != ToolKind.pan && _allowed(e.kind, ts.input);

    final tool = _toolFor(e, ts);
    if (canDraw) {
      final msg = _blocked(tool);
      if (msg != null) {
        widget.onMessage(msg);
        _ptrs[e.pointer] = _Ptr(e.kind, e.localPosition, _Role.ignored);
        return;
      }
    }

    if (canDraw && _drawPointer == null && navTouches == 0) {
      _ptrs[e.pointer] = _Ptr(e.kind, e.localPosition, _Role.draw);
      _drawPointer = e.pointer;
      _strokeTool = tool;
      _beginDraw(e.localPosition, ts);
      return;
    }

    // A second finger cancels an in-progress finger stroke -> navigate.
    if (_drawPointer != null && e.kind == PointerDeviceKind.touch) {
      final dp = _ptrs[_drawPointer!];
      if (dp != null && dp.kind == PointerDeviceKind.touch) {
        _cancelDrawStroke();
        dp.role = _Role.nav;
        _drawPointer = null;
      }
    }
    if (_drawPointer == null || e.kind == PointerDeviceKind.touch) {
      _ptrs[e.pointer] = _Ptr(e.kind, e.localPosition, _Role.nav);
      _resetNav();
    } else {
      _ptrs[e.pointer] = _Ptr(e.kind, e.localPosition, _Role.ignored);
    }
  }

  /// S Pen side button or eraser tip = eraser for this stroke. An unfinished
  /// line/polygon is left alone: there the button acts like a normal tap.
  ToolKind _toolFor(PointerDownEvent e, ToolState ts) {
    final erase = e.kind == PointerDeviceKind.invertedStylus ||
        (e.kind == PointerDeviceKind.stylus && e.buttons & kPrimaryStylusButton != 0);
    if (!erase || ts.tool == ToolKind.erase || widget.session.pending.value.isNotEmpty) {
      return ts.tool;
    }
    return ToolKind.erasePart;
  }

  void _onMove(PointerMoveEvent e) {
    final p = _ptrs[e.pointer];
    if (p == null) return;
    p.pos = e.localPosition;
    if (_isStylus(p.kind)) _lastStylus = DateTime.now();
    switch (p.role) {
      case _Role.draw:
        _updateDraw(e.localPosition);
      case _Role.nav:
        _updateNav();
      case _Role.ignored:
        break;
    }
  }

  void _onUp(PointerEvent e) {
    final p = _ptrs.remove(e.pointer);
    if (p == null) return;
    if (_isStylus(p.kind)) _lastStylus = DateTime.now();
    if (p.role == _Role.draw) {
      _drawPointer = null;
      if (e is PointerCancelEvent) {
        _cancelDrawStroke();
      } else {
        _endDraw(e.localPosition);
      }
      _strokeTool = null;
      if (!_isStylus(p.kind)) widget.session.eraser.value = null; // no hover to move it
    } else if (p.role == _Role.nav) {
      _resetNav();
    }
  }

  void _onHover(PointerHoverEvent e) {
    if (_isStylus(e.kind)) _lastStylus = DateTime.now();
    final ts = ref.read(toolProvider);
    if (_allowed(e.kind, ts.input)) {
      _rubber(e.localPosition, ts);
      if (ts.tool == ToolKind.erasePart) {
        widget.session.eraser.value = (e.localPosition, _eraserRadiusPx(ts));
      }
    }
  }

  void _onSignal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final cam = _cam;
    final z = cam.clampZoom(cam.zoom - e.scrollDelta.dy / 300);
    _apply(cam, _ll(e.localPosition), e.localPosition, z, cam.rotation);
  }

  // ---------------- navigation ----------------

  void _resetNav() {
    _navIds = _ptrs.entries
        .where((e) => e.value.role == _Role.nav)
        .map((e) => e.key)
        .take(2)
        .toList();
    _navStart = {for (final id in _navIds) id: _ptrs[id]!.pos};
    _navCam = _cam;
    if (_navIds.length == 2) {
      final cam = _navCam!;
      final a = _navStart[_navIds[0]]!, b = _navStart[_navIds[1]]!;
      final llA = cam.screenOffsetToLatLng(a), llB = cam.screenOffsetToLatLng(b);
      double ang(MapCamera c) {
        final d = c.latLngToScreenOffset(llB) - c.latLngToScreenOffset(llA);
        return atan2(d.dy, d.dx);
      }

      final c0 = cam.withRotation(0);
      final c1 = cam.withRotation(1);
      _alpha0 = ang(c0);
      var diff = ang(c1) - _alpha0;
      diff = atan2(sin(diff), cos(diff));
      _k = diff >= 0 ? 1 : -1; // sign: screen angle vs map rotation
    }
  }

  void _updateNav() {
    final cam = _navCam;
    if (cam == null || _navIds.isEmpty) return;
    if (_navIds.length == 1) {
      final id = _navIds.first;
      final p = _ptrs[id];
      if (p == null) return;
      final delta = p.pos - _navStart[id]!;
      final center = cam.screenOffsetToLatLng(cam.nonRotatedSize.center(Offset.zero) - delta);
      widget.controller.moveAndRotate(center, cam.zoom, cam.rotation);
      return;
    }
    final pa = _ptrs[_navIds[0]], pb = _ptrs[_navIds[1]];
    if (pa == null || pb == null) return;
    final a0 = _navStart[_navIds[0]]!, b0 = _navStart[_navIds[1]]!;
    final d0 = (b0 - a0).distance;
    final d1 = (pb.pos - pa.pos).distance;
    if (d0 < 1) return;
    final z = cam.clampZoom(cam.zoom + log(d1 / d0) / ln2);
    final thetaNow = atan2((pb.pos - pa.pos).dy, (pb.pos - pa.pos).dx);
    var r = _k * (thetaNow - _alpha0) * 180 / pi;
    r = ((r % 360) + 360) % 360;
    final focalLL = cam.screenOffsetToLatLng((a0 + b0) / 2);
    _apply(cam, focalLL, (pa.pos + pb.pos) / 2, z, r);
  }

  /// Set zoom/rotation and recentre so [focalLL] sits at screen [focal].
  void _apply(MapCamera cam, LatLng focalLL, Offset focal, double zoom, double rot) {
    final c0 = cam.withRotation(rot).withPosition(center: cam.center, zoom: zoom);
    final d = c0.latLngToScreenOffset(focalLL) - focal;
    final center = c0.screenOffsetToLatLng(c0.nonRotatedSize.center(Offset.zero) + d);
    widget.controller.moveAndRotate(center, zoom, rot);
  }

  // ---------------- drawing ----------------

  FreehandFeature _fh(List<LatLng> pts, StyleSpec s) => FreehandFeature(
      id: 'draft', layerId: 'default', style: s, points: pts);

  void _beginDraw(Offset pos, ToolState ts) {
    _downPos = pos;
    switch (_strokeTool ?? ts.tool) {
      case ToolKind.freehand:
        _scr
          ..clear()
          ..add(pos);
        _fhPts = [_ll(pos)];
        widget.session.setDraft(_fh(_fhPts, _style(ts)));
      case ToolKind.circle:
      case ToolKind.box:
        _anchor = pos;
      case ToolKind.line:
      case ToolKind.polygon:
      case ToolKind.measureLine:
      case ToolKind.measureArea:
        _rubber(pos, ts);
      case ToolKind.select:
        final sel = ref.read(projectProvider.notifier).editable;
        final h = sel == null ? null : rotateHandle(_cam, sel);
        if (sel != null && h != null && (h.$2 - pos).distance <= _handleR) {
          _dragF = sel;
          _rotCenter = sel.refBounds.center;
          _rotStart = _angleFrom(_rotCenter!, pos);
          return;
        }
        final f = _hit(pos);
        ref.read(projectProvider.notifier).select(f?.id);
        _dragF = f;
        _dragStartLL = _ll(pos);
      case ToolKind.erase:
        _eraseAt(pos);
      case ToolKind.erasePart:
        ref.read(projectProvider.notifier).eraseBegin();
        _lastErase = null;
        _erasePartTo(pos, ts);
      case ToolKind.pan:
        break;
    }
  }

  // ---- partial eraser ----
  Offset? _lastErase;

  double _eraserRadiusPx(ToolState ts) => (ts.sizePx * 1.5).clamp(10.0, 56.0);

  void _erasePartTo(Offset pos, ToolState ts) {
    final r = _eraserRadiusPx(ts);
    widget.session.eraser.value = (pos, r);
    final from = _lastErase;
    _lastErase = pos;
    // Interpolate so fast strokes leave no gaps.
    final pts = <Offset>[pos];
    if (from != null) {
      final dist = (pos - from).distance;
      final n = (dist / (r * 0.5)).floor();
      for (var i = 1; i <= n; i++) {
        pts.add(Offset.lerp(from, pos, i / (n + 1))!);
      }
    }
    final scale = pow(2, _cam.zoom - kRefZoom).toDouble();
    final rRef = r / scale;
    final minLen = 1.0 / scale; // drop slivers < 1 screen px
    var feats = ref.read(projectProvider).features;
    final ps = ref.read(projectProvider);
    var changedAny = false;
    for (final sp in pts) {
      final ll = _ll(sp);
      final c = mercatorProject(ll.latitude, ll.longitude, kRefZoom);
      final next = <Feature>[];
      var changed = false;
      for (final f in feats) {
        final l = ps.layerById(f.layerId);
        if (l == null || !l.visible || l.locked || f is MeasureFeature ||
            !f.refBounds.inflate(rRef).contains(c)) {
          next.add(f);
          continue;
        }
        var pp = f.refPts;
        if (f.closed && pp.length > 2) pp = [...pp, pp.first];
        final pieces = erasePolyline(pp, c, rRef);
        if (pieces == null) {
          next.add(f);
          continue;
        }
        changed = true;
        final base = newFeatureId();
        var k = 0;
        for (final piece in pieces) {
          var len = 0.0;
          for (var i = 1; i < piece.length; i++) {
            len += (piece[i] - piece[i - 1]).distance;
          }
          if (len < minLen) continue;
          final pts2 = [for (final o in piece) mercatorUnproject(o, kRefZoom)];
          final id = '$base${k++}';
          next.add(f is FreehandFeature
              ? FreehandFeature(id: id, layerId: f.layerId, style: f.style, points: pts2)
              : LineFeature(id: id, layerId: f.layerId, style: f.style, points: pts2));
        }
      }
      if (changed) {
        feats = next;
        changedAny = true;
      }
    }
    if (changedAny) ref.read(projectProvider.notifier).eraseApply(feats);
  }

  void _eraseAt(Offset pos) {
    final f = _hit(pos);
    if (f != null) ref.read(projectProvider.notifier).remove(f.id);
  }

  void _updateDraw(Offset pos) {
    final ts = ref.read(toolProvider);
    switch (_strokeTool ?? ts.tool) {
      case ToolKind.freehand:
        _scr.add(pos);
        _fhPts.add(_ll(pos));
        widget.session.setDraft(_fh(_fhPts, _style(ts)));
      case ToolKind.circle:
        final a = _anchor;
        if (a == null) return;
        final c = _ll(a);
        widget.session.setDraft(CircleFeature(
            id: 'draft', layerId: 'default', style: _style(ts),
            center: c, radiusM: const Distance()(c, _ll(pos))));
      case ToolKind.box:
        final a = _anchor;
        if (a == null) return;
        widget.session.setDraft(BoxFeature(
            id: 'draft', layerId: 'default', style: _style(ts), corners: _boxCorners(a, pos)));
      case ToolKind.line:
      case ToolKind.polygon:
      case ToolKind.measureLine:
      case ToolKind.measureArea:
        _rubber(pos, ts);
      case ToolKind.select:
        final f = _dragF, start = _dragStartLL;
        final rc = _rotCenter;
        if (f != null && rc != null) {
          widget.session.hidden.value = f.id;
          widget.session.setDraft(f.rotated(_angleFrom(rc, pos) - _rotStart, rc));
          return;
        }
        if (f == null || start == null) return;
        if (_downPos == null || (pos - _downPos!).distance < 6) return;
        final a = mercatorProject(start.latitude, start.longitude, kRefZoom);
        final ll = _ll(pos);
        final b = mercatorProject(ll.latitude, ll.longitude, kRefZoom);
        widget.session.hidden.value = f.id;
        widget.session.setDraft(f.translated(b - a));
      case ToolKind.erase:
        _eraseAt(pos);
      case ToolKind.erasePart:
        _erasePartTo(pos, ts);
      case ToolKind.pan:
        break;
    }
  }

  Offset _ref(Offset screen) {
    final ll = _ll(screen);
    return mercatorProject(ll.latitude, ll.longitude, kRefZoom);
  }

  double _angleFrom(Offset center, Offset screen) => (_ref(screen) - center).direction;

  List<LatLng> _boxCorners(Offset a, Offset b) => [
        _ll(a),
        _ll(Offset(b.dx, a.dy)),
        _ll(b),
        _ll(Offset(a.dx, b.dy)),
      ];

  void _rubber(Offset pos, ToolState ts) {
    if (!isVertexTool(ts.tool)) return;
    final pts = widget.session.pending.value;
    if (pts.isEmpty) return;
    final all = [...pts, _ll(pos)];
    widget.session.setDraft(buildVertexFeature(ts.tool,
        id: 'draft', layerId: 'default', style: _style(ts), points: all));
  }

  void _endDraw(Offset pos) {
    final ts = ref.read(toolProvider);
    final style = _style(ts);
    final moved = _downPos == null ? 0.0 : (pos - _downPos!).distance;
    switch (_strokeTool ?? ts.tool) {
      case ToolKind.freehand:
        if (_scr.length >= 2 && _extent(_scr) >= 3) {
          final keep = douglasPeuckerIndices(_scr, 0.8);
          final pts = [for (final i in keep) _fhPts[i]];
          _commit(FreehandFeature(
              id: newFeatureId(), layerId: _layerId, style: style, points: pts));
        }
        widget.session.setDraft(null);
      case ToolKind.circle:
        final d = widget.session.draft.value;
        if (d is CircleFeature && moved >= 4) {
          _commit(CircleFeature(
              id: newFeatureId(), layerId: _layerId, style: style,
              center: d.center, radiusM: d.radiusM));
        }
        widget.session.setDraft(null);
      case ToolKind.box:
        final a = _anchor;
        if (a != null && moved >= 4) {
          _commit(BoxFeature(
              id: newFeatureId(), layerId: _layerId, style: style,
              corners: _boxCorners(a, pos)));
        }
        widget.session.setDraft(null);
      case ToolKind.line:
      case ToolKind.polygon:
      case ToolKind.measureLine:
      case ToolKind.measureArea:
        _addVertex(pos, ts);
      case ToolKind.select:
        final f = _dragF, d = widget.session.draft.value;
        if (f != null && d != null && (moved >= 6 || _rotCenter != null)) {
          ref.read(projectProvider.notifier).move(f, d);
        }
        _dragF = null;
        _dragStartLL = null;
        _rotCenter = null;
        widget.session.setDraft(null);
        widget.session.hidden.value = null;
      case ToolKind.erasePart:
        ref.read(projectProvider.notifier).eraseEnd();
        _lastErase = null;
      case ToolKind.erase:
      case ToolKind.pan:
        break;
    }
    _anchor = null;
    _scr.clear();
  }

  double _extent(List<Offset> pts) {
    var minX = pts.first.dx, maxX = minX, minY = pts.first.dy, maxY = minY;
    for (final p in pts) {
      minX = min(minX, p.dx); maxX = max(maxX, p.dx);
      minY = min(minY, p.dy); maxY = max(maxY, p.dy);
    }
    return max(maxX - minX, maxY - minY);
  }

  void _addVertex(Offset pos, ToolState ts) {
    final pts = widget.session.pending.value;
    final now = DateTime.now();
    // Double-tap on last vertex => finish.
    if (pts.isNotEmpty) {
      final last = _cam.latLngToScreenOffset(pts.last);
      if ((last - pos).distance < 14 &&
          now.difference(_lastVertexAt) < const Duration(milliseconds: 450)) {
        finish();
        return;
      }
    }
    _lastVertexAt = now;
    widget.session.setPending([...pts, _ll(pos)]);
    _rubber(pos, ts);
  }

  void _cancelDrawStroke() {
    final ts = ref.read(toolProvider);
    _anchor = null;
    _scr.clear();
    _dragF = null;
    _dragStartLL = null;
    _rotCenter = null;
    final tool = _strokeTool ?? ts.tool;
    if (tool == ToolKind.erasePart) {
      ref.read(projectProvider.notifier).eraseEnd();
      _lastErase = null;
      widget.session.eraser.value = null;
    }
    widget.session.hidden.value = null;
    if (!isVertexTool(tool)) {
      widget.session.setDraft(null);
    }
  }

  void _commit(Feature f) => ref.read(projectProvider.notifier).add(f);

  /// Called by the Done chip / double-tap, and with the previous [tool] when
  /// the user switches tools so a nearly finished shape is kept, not lost.
  void finish([ToolKind? tool]) {
    final ts = ref.read(toolProvider);
    final t = tool ?? ts.tool;
    final pts = widget.session.pending.value;
    final style = _style(ts);
    if (isVertexTool(t) && pts.length >= minVertices(t)) {
      final msg = _blocked(t);
      if (msg != null) {
        widget.onMessage(msg);
        return;
      }
      _commit(buildVertexFeature(t,
          id: newFeatureId(), layerId: _layerId, style: style, points: pts));
    }
    widget.session.cancel();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      Positioned.fill(
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onDown,
          onPointerMove: _onMove,
          onPointerUp: _onUp,
          onPointerCancel: _onUp,
          onPointerHover: _onHover,
          onPointerSignal: _onSignal,
          child: const SizedBox.expand(),
        ),
      ),
      Positioned.fill(
        child: IgnorePointer(
          child: ValueListenableBuilder<(Offset, double)?>(
            valueListenable: widget.session.eraser,
            builder: (context, v, child) =>
                CustomPaint(painter: _RingPainter(v)),
          ),
        ),
      ),
    ]);
  }
}


/// Rotate handle of [f]: (screen centre, screen handle position). Null for
/// shapes where rotation has no effect.
(Offset, Offset)? rotateHandle(MapCamera cam, Feature f) {
  if (f is CircleFeature || f.refPts.length < 2) return null;
  final c = cam.latLngToScreenOffset(mercatorUnproject(f.refBounds.center, kRefZoom));
  var top = double.infinity;
  for (final p in f.ring) {
    top = min(top, cam.latLngToScreenOffset(p).dy);
  }
  // stay reachable when the shape is larger than the screen
  final y = min(max(top - 40, 90.0), c.dy - 40);
  return (c, Offset(c.dx, y));
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.ring);
  final (Offset, double)? ring;
  @override
  void paint(Canvas canvas, Size size) {
    final r = ring;
    if (r == null) return;
    canvas.drawCircle(
        r.$1, r.$2, Paint()..color = const Color(0x22FFFFFF)..style = PaintingStyle.fill);
    canvas.drawCircle(
        r.$1,
        r.$2,
        Paint()
          ..color = const Color(0xCC37474F)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.ring != ring;
}
