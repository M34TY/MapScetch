import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:mapscetch/domain/feature.dart';
import 'package:mapscetch/geo/hit_test.dart';
import 'package:mapscetch/geo/mercator.dart';
import 'package:mapscetch/state/state.dart';

LineFeature line(String id, String layer, {List<LatLng>? pts}) => LineFeature(
      id: id,
      layerId: layer,
      style: const StyleSpec(color: 1, widthRef: 2),
      points: pts ?? const [LatLng(52.0, 4.0), LatLng(52.0, 4.01)],
    );

void main() {
  ProviderContainer mk() {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    return c;
  }

  test('mercator round trip', () {
    const p = LatLng(52.37, 4.89);
    final o = mercatorProject(p.latitude, p.longitude, 15);
    final q = mercatorUnproject(o, 15);
    expect(q.latitude, closeTo(p.latitude, 1e-9));
    expect(q.longitude, closeTo(p.longitude, 1e-9));
  });

  test('translated moves by delta and keeps id', () {
    final f = line('a', 'L1');
    final g = f.translated(const Offset(100, 0));
    expect(g.id, 'a');
    expect(g.refBounds.left, closeTo(f.refBounds.left + 100, 1e-6));
    expect(g.refBounds.top, closeTo(f.refBounds.top, 1e-6));
  });

  test('hit test: line near/far, polygon inside', () {
    final f = line('a', 'L1');
    final mid = f.refBounds.center;
    expect(hitFeature(f, mid, 3), isTrue);
    expect(hitFeature(f, mid + const Offset(0, 50), 3), isFalse);
    final poly = PolygonFeature(
      id: 'p', layerId: 'L1', style: const StyleSpec(color: 1, widthRef: 2),
      points: const [LatLng(52, 4), LatLng(52, 4.01), LatLng(52.01, 4.01), LatLng(52.01, 4)],
    );
    expect(hitFeature(poly, poly.refBounds.center, 1), isTrue);
    expect(hitFeature(poly, poly.refBounds.center + const Offset(500, 0), 1), isFalse);
  });

  test('remove + move + undo/redo', () {
    final c = mk();
    final n = c.read(projectProvider.notifier);
    final f = line('a', 'L1');
    n.add(f);
    final moved = f.translated(const Offset(10, 10)) as LineFeature;
    n.move(f, moved);
    expect((c.read(projectProvider).features.single as LineFeature).points.first,
        moved.points.first);
    n.undo();
    expect((c.read(projectProvider).features.single as LineFeature).points.first,
        f.points.first);
    n.redo();
    n.remove('a');
    expect(c.read(projectProvider).features, isEmpty);
    n.undo();
    expect(c.read(projectProvider).features.length, 1);
  });

  test('layers: add, delete with features, undo restores', () {
    final c = mk();
    final n = c.read(projectProvider.notifier);
    n.addLayer();
    var s = c.read(projectProvider);
    expect(s.layers.length, 2);
    expect(s.activeLayerId, 'L2');
    n.add(line('x', 'L2'));
    n.add(line('y', 'L1'));
    expect(n.removeLayer('L2'), isTrue);
    s = c.read(projectProvider);
    expect(s.layers.length, 1);
    expect(s.features.map((f) => f.id), ['y']);
    expect(s.activeLayerId, 'L1');
    n.undo();
    s = c.read(projectProvider);
    expect(s.layers.length, 2);
    expect(s.features.map((f) => f.id).toSet(), {'x', 'y'});
    expect(s.activeLayerId, 'L2');
  });

  test('cannot delete last layer; hidden layers not rendered', () {
    final c = mk();
    final n = c.read(projectProvider.notifier);
    expect(n.removeLayer('L1'), isFalse);
    n.add(line('a', 'L1'));
    expect(c.read(projectProvider).renderFeatures.length, 1);
    n.toggleVisible('L1');
    expect(c.read(projectProvider).renderFeatures, isEmpty);
    n.toggleVisible('L1');
    n.toggleLocked('L1');
    expect(c.read(projectProvider).activeLayer.locked, isTrue);
  });

  test('rename ignores blank', () {
    final c = mk();
    final n = c.read(projectProvider.notifier);
    n.rename('L1', '  ');
    expect(c.read(projectProvider).layers.first.name, 'Layer 1');
    n.rename('L1', 'Trees');
    expect(c.read(projectProvider).layers.first.name, 'Trees');
  });
}
