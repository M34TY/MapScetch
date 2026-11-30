import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show Distance, LatLng;
import 'package:mapscetch/domain/feature.dart';
import 'package:mapscetch/geo/circle.dart';
import 'package:mapscetch/geo/simplify.dart';
import 'package:mapscetch/state/state.dart';

void main() {
  test('douglas-peucker keeps endpoints, drops collinear points', () {
    final pts = [for (var i = 0; i <= 10; i++) Offset(i * 10.0, 0)];
    expect(douglasPeuckerIndices(pts, 0.5), [0, 10]);
  });

  test('douglas-peucker keeps a corner', () {
    final pts = [const Offset(0, 0), const Offset(50, 0), const Offset(50, 50)];
    expect(douglasPeuckerIndices(pts, 1), [0, 1, 2]);
  });

  test('circleRing points lie at radius from center (<0.5%)', () {
    const c = LatLng(52.37, 4.89);
    for (final r in [10.0, 1000.0, 50000.0]) {
      for (final p in circleRing(c, r)) {
        expect(const Distance()(c, p), closeTo(r, r * 0.005));
      }
    }
  });

  test('feature localPath bounds non-empty and cached', () {
    final f = LineFeature(
      id: 'a', layerId: 'l', style: const StyleSpec(color: 0xFF000000, widthRef: 2),
      points: const [LatLng(52.0, 4.0), LatLng(52.01, 4.01)],
    );
    expect(f.refBounds.width, greaterThan(0));
    expect(identical(f.localPath, f.localPath), isTrue);
  });

  test('undo/redo add history', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final n = c.read(projectProvider.notifier);
    Feature mk(String id) => LineFeature(
        id: id, layerId: 'l', style: const StyleSpec(color: 1, widthRef: 1),
        points: const [LatLng(0, 0), LatLng(0, 1)]);
    n.add(mk('1'));
    n.add(mk('2'));
    expect(c.read(projectProvider).features.length, 2);
    n.undo();
    expect(c.read(projectProvider).features.length, 1);
    expect(c.read(projectProvider).canRedo, isTrue);
    n.redo();
    expect(c.read(projectProvider).features.length, 2);
    n.undo();
    n.add(mk('3')); // new add clears redo
    expect(c.read(projectProvider).canRedo, isFalse);
  });
}
