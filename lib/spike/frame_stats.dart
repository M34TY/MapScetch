
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Rolling frame timing stats for the Phase 0 perf gate.
class FrameStats extends ChangeNotifier {
  FrameStats({this.window = 240, this.targetMs = 16.7}) {
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  final int window;
  final double targetMs;
  final _build = <double>[];
  final _raster = <double>[];
  int _frames = 0;
  int _jank = 0;

  void _onTimings(List<FrameTiming> t) {
    for (final f in t) {
      _push(_build, f.buildDuration.inMicroseconds / 1000);
      final r = f.rasterDuration.inMicroseconds / 1000;
      _push(_raster, r);
      _frames++;
      if (r > targetMs || f.buildDuration.inMicroseconds / 1000 > targetMs) {
        _jank++;
      }
    }
    notifyListeners();
  }

  void _push(List<double> l, double v) {
    l.add(v);
    if (l.length > window) l.removeAt(0);
  }

  double _pct(List<double> l, double p) {
    if (l.isEmpty) return 0;
    final s = [...l]..sort();
    return s[((s.length - 1) * p).round()];
  }

  double get buildP50 => _pct(_build, .5);
  double get buildP90 => _pct(_build, .9);
  double get rasterP50 => _pct(_raster, .5);
  double get rasterP90 => _pct(_raster, .9);
  double get jankPercent => _frames == 0 ? 0 : 100 * _jank / _frames;

  void reset() {
    _build.clear();
    _raster.clear();
    _frames = 0;
    _jank = 0;
    notifyListeners();
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    super.dispose();
  }
}
