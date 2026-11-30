import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

enum DrawInput { stylusOnly, stylusAndFinger, fingerOnly }

class _Stroke {
  _Stroke(this.kind, this.color);
  final PointerDeviceKind kind;
  final Color color;
  final points = <Offset>[];
  final widths = <double>[];
}

/// Phase 0 input spike: shows what Flutter reports for S Pen / finger / palm.
class InputTestScreen extends StatefulWidget {
  const InputTestScreen({super.key});

  @override
  State<InputTestScreen> createState() => _InputTestScreenState();
}

class _InputTestScreenState extends State<InputTestScreen> {
  DrawInput _mode = DrawInput.stylusOnly;
  bool _pressureWidth = true;
  final _strokes = <_Stroke>[];
  final _live = <int, _Stroke>{};
  final _log = <String>[];
  final _kindCounts = <PointerDeviceKind, int>{};
  String _last = 'touch screen / hover S Pen…';
  double _pMin = 99, _pMax = 0;
  bool _hovering = false;
  Offset? _hoverPos;

  static const _kindColors = {
    PointerDeviceKind.stylus: Colors.blue,
    PointerDeviceKind.invertedStylus: Colors.red,
    PointerDeviceKind.touch: Colors.orange,
    PointerDeviceKind.mouse: Colors.green,
  };

  bool _allowed(PointerDeviceKind k) {
    final stylus =
        k == PointerDeviceKind.stylus || k == PointerDeviceKind.invertedStylus;
    switch (_mode) {
      case DrawInput.stylusOnly:
        return stylus;
      case DrawInput.stylusAndFinger:
        return stylus || k == PointerDeviceKind.touch;
      case DrawInput.fingerOnly:
        return k == PointerDeviceKind.touch;
    }
  }

  String _describe(String tag, PointerEvent e) {
    return '$tag kind=${e.kind.name} dev=${e.device} buttons=0x${e.buttons.toRadixString(16)}'
        '${e.buttons & kPrimaryStylusButton != 0 ? " [STYLUS-BTN1]" : ""}'
        '${e.buttons & kSecondaryStylusButton != 0 ? " [STYLUS-BTN2]" : ""}'
        '${e.buttons & kPrimaryButton != 0 ? " [TIP]" : ""}\n'
        '   pressure=${e.pressure.toStringAsFixed(2)} (${e.pressureMin.toStringAsFixed(1)}-${e.pressureMax.toStringAsFixed(1)})'
        ' tilt=${e.tilt.toStringAsFixed(2)} orient=${e.orientation.toStringAsFixed(2)}'
        ' dist=${e.distance.toStringAsFixed(2)}/${e.distanceMax.toStringAsFixed(2)}'
        ' size=${e.size.toStringAsFixed(2)} rad=${e.radiusMajor.toStringAsFixed(1)}';
  }

  void _note(String tag, PointerEvent e, {bool log = false}) {
    _kindCounts[e.kind] = (_kindCounts[e.kind] ?? 0) + (tag == 'DOWN' ? 1 : 0);
    if (e.pressure > 0) {
      if (e.pressure < _pMin) _pMin = e.pressure;
      if (e.pressure > _pMax) _pMax = e.pressure;
    }
    _last = _describe(tag, e);
    if (log) {
      _log.insert(0, '$tag ${e.kind.name} b=0x${e.buttons.toRadixString(16)} p=${e.pressure.toStringAsFixed(2)}');
      if (_log.length > 12) _log.removeLast();
    }
  }

  void _down(PointerDownEvent e) {
    setState(() {
      _note('DOWN', e, log: true);
      if (_allowed(e.kind)) {
        final s = _Stroke(e.kind, _kindColors[e.kind] ?? Colors.purple);
        _add(s, e);
        _live[e.pointer] = s;
        _strokes.add(s);
      } else {
        _log.insert(0, '  ↳ ignored for drawing (mode ${_mode.name}) → would pan');
      }
    });
  }

  void _add(_Stroke s, PointerEvent e) {
    s.points.add(e.localPosition);
    final p = (e.pressureMax > e.pressureMin)
        ? ((e.pressure - e.pressureMin) / (e.pressureMax - e.pressureMin))
        : 0.5;
    s.widths.add(_pressureWidth ? 1.5 + 8 * p.clamp(0, 1) : 4);
  }

  void _move(PointerMoveEvent e) {
    setState(() {
      _note('MOVE', e);
      final s = _live[e.pointer];
      if (s != null) _add(s, e);
    });
  }

  void _up(PointerEvent e) {
    setState(() {
      _note(e is PointerCancelEvent ? 'CANCEL' : 'UP', e, log: true);
      _live.remove(e.pointer);
    });
  }

  void _hover(PointerHoverEvent e) {
    setState(() {
      _note('HOVER', e);
      _hovering = true;
      _hoverPos = e.localPosition;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('S Pen input test'),
        actions: [
          TextButton(
            onPressed: () => setState(() {
              _strokes.clear();
              _log.clear();
              _kindCounts.clear();
              _pMin = 99;
              _pMax = 0;
            }),
            child: const Text('clear'),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SegmentedButton<DrawInput>(
                segments: const [
                  ButtonSegment(value: DrawInput.stylusOnly, label: Text('Stylus only')),
                  ButtonSegment(value: DrawInput.stylusAndFinger, label: Text('Stylus + finger')),
                  ButtonSegment(value: DrawInput.fingerOnly, label: Text('Finger only')),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
              FilterChip(
                label: const Text('pressure width'),
                selected: _pressureWidth,
                onSelected: (v) => setState(() => _pressureWidth = v),
              ),
            ]),
          ),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: _down,
                    onPointerMove: _move,
                    onPointerUp: _up,
                    onPointerCancel: _up,
                    onPointerHover: _hover,
                    child: MouseRegion(
                      onExit: (_) => setState(() => _hovering = false),
                      child: CustomPaint(
                        painter: _P(_strokes, _hovering ? _hoverPos : null),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
                Container(
                  width: 360,
                  color: Colors.black87,
                  padding: const EdgeInsets.all(8),
                  child: DefaultTextStyle(
                    style: const TextStyle(
                        color: Colors.white, fontFamily: 'monospace', fontSize: 11),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('LIVE', style: TextStyle(color: Colors.amber)),
                          Text(_last),
                          const SizedBox(height: 8),
                          Text('pressure seen: ${_pMin == 99 ? "-" : _pMin.toStringAsFixed(2)} .. ${_pMax.toStringAsFixed(2)}'),
                          Text('downs per kind: ${_kindCounts.entries.map((e) => "${e.key.name}=${e.value}").join(", ")}'),
                          const SizedBox(height: 8),
                          const Text('LOG', style: TextStyle(color: Colors.amber)),
                          for (final l in _log) Text(l),
                          const SizedBox(height: 8),
                          const Text('Colors: blue=stylus red=eraser/inverted orange=finger',
                              style: TextStyle(color: Colors.white70)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _P extends CustomPainter {
  _P(this.strokes, this.hover);
  final List<_Stroke> strokes;
  final Offset? hover;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFFAFAFA));
    for (final s in strokes) {
      final p = Paint()
        ..color = s.color
        ..strokeCap = StrokeCap.round;
      if (s.points.length == 1) {
        canvas.drawCircle(s.points.first, s.widths.first / 2, p..style = PaintingStyle.fill);
      }
      for (var i = 1; i < s.points.length; i++) {
        p.strokeWidth = s.widths[i];
        canvas.drawLine(s.points[i - 1], s.points[i], p);
      }
    }
    if (hover != null) {
      canvas.drawCircle(
        hover!,
        10,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = Colors.blueGrey
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _P old) => true;
}
