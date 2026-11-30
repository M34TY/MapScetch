import 'dart:io';

import 'dart:ui' show Offset;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:mapscetch/data/persistence.dart';
import 'package:mapscetch/data/repository.dart';
import 'package:mapscetch/domain/feature.dart';
import 'package:mapscetch/state/state.dart';
import 'package:sqlite3/sqlite3.dart';

const _st = StyleSpec(color: 0xFF112233, widthRef: 3.5);
const _pts = [LatLng(52.123456789, 4.987654321), LatLng(52.2, 4.9), LatLng(52.15, 5.0)];

List<Feature> allTypes(String layer) => [
      FreehandFeature(id: 'fh', layerId: layer, style: _st, points: _pts),
      LineFeature(id: 'ln', layerId: layer, style: _st, points: _pts),
      PolygonFeature(id: 'pg', layerId: layer, style: _st, points: _pts),
      CircleFeature(id: 'ci', layerId: layer, style: _st, center: _pts.first, radiusM: 12.5),
      BoxFeature(id: 'bx', layerId: layer, style: _st, corners: [..._pts, const LatLng(52.1, 4.95)]),
      MeasureFeature(id: 'ml', layerId: layer, style: _st, points: _pts, area: false),
      MeasureFeature(id: 'ma', layerId: layer, style: _st, points: _pts, area: true),
    ];

ProviderContainer mk(SqliteRepository repo) {
  final c = ProviderContainer(overrides: [repositoryProvider.overrideWithValue(repo)]);
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('stylus-only is the default draw input', () {
    expect(const ToolState().input, DrawInput.stylusOnly);
  });

  test('schema version + project create/list/rename/delete', () {
    final db = sqlite3.openInMemory();
    final repo = SqliteRepository(db);
    expect(db.select('PRAGMA user_version').first.columnAt(0), SqliteRepository.schemaVersion);
    final id = repo.create('A');
    expect(repo.list().single.name, 'A');
    repo.rename(id, 'B');
    expect(repo.list().single.name, 'B');
    repo.delete(id);
    expect(repo.list(), isEmpty);
  });

  test('round-trips every feature type, layers, camera, exact coordinates', () {
    final repo = SqliteRepository(sqlite3.openInMemory());
    final id = repo.create('P');
    final s = ProjectState(
      layers: const [Layer(id: 'L1', name: 'One'), Layer(id: 'L2', name: 'Two', visible: false, locked: true)],
      activeLayerId: 'L2',
      layerSeq: 2,
      features: allTypes('L1'),
      projectId: id,
      projectName: 'P',
    );
    repo.save(s, camera: const CameraPos(52.1, 4.9, 18.5, 33));
    final d = repo.load(id)!;
    expect(d.layers.map((l) => (l.id, l.name, l.visible, l.locked)),
        [('L1', 'One', true, false), ('L2', 'Two', false, true)]);
    expect(d.activeLayerId, 'L2');
    expect(d.layerSeq, 2);
    expect(d.camera!.zoom, 18.5);
    expect(d.camera!.rotation, 33);
    expect(d.features.map((f) => f.id), ['fh', 'ln', 'pg', 'ci', 'bx', 'ml', 'ma']);
    expect(d.features.map((f) => f.runtimeType),
        [FreehandFeature, LineFeature, PolygonFeature, CircleFeature, BoxFeature, MeasureFeature, MeasureFeature]);
    expect((d.features[0] as FreehandFeature).points.first.latitude, 52.123456789);
    expect((d.features[3] as CircleFeature).radiusM, 12.5);
    expect((d.features[6] as MeasureFeature).area, isTrue);
    expect(d.features[1].style.color, 0xFF112233);
    expect(d.features[1].style.widthRef, 3.5);
  });

  test('incremental saves: change, delete, reorder all persist', () {
    final repo = SqliteRepository(sqlite3.openInMemory());
    final id = repo.create('P');
    var s = ProjectState(
      layers: const [Layer(id: 'L1', name: 'Layer 1')],
      activeLayerId: 'L1',
      features: allTypes('L1'),
      projectId: id,
      projectName: 'P',
    );
    repo.save(s);
    // modify one, delete one, reorder
    final moved = s.features[1].translated(const Offset(10, 10));
    final feats = [...s.features]..removeAt(0);
    feats[0] = moved;
    final reordered = [feats.last, ...feats.sublist(0, feats.length - 1)];
    s = s.copyWith(features: reordered);
    repo.save(s);
    final d = repo.load(id)!;
    expect(d.features.map((f) => f.id), reordered.map((f) => f.id));
    expect((d.features.firstWhere((f) => f.id == 'ln') as LineFeature).points.first.latitude,
        closeTo((moved as LineFeature).points.first.latitude, 1e-12));
    expect(d.features.any((f) => f.id == 'fh'), isFalse);
  });

  test('deleting a project removes its features (cascade)', () {
    final db = sqlite3.openInMemory();
    final repo = SqliteRepository(db);
    final id = repo.create('P');
    repo.save(ProjectState(
      layers: const [Layer(id: 'L1', name: 'Layer 1')],
      activeLayerId: 'L1',
      features: allTypes('L1'),
      projectId: id,
      projectName: 'P',
    ));
    repo.delete(id);
    expect(db.select('SELECT COUNT(*) FROM feature').first.columnAt(0), 0);
    expect(db.select('SELECT COUNT(*) FROM layer').first.columnAt(0), 0);
  });

  test('corrupt database file is moved aside and replaced', () {
    final dir = Directory.systemTemp.createTempSync('mapscetch_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/x.db';
    File(path).writeAsBytesSync(List.filled(4096, 7)); // garbage
    final r = openDatabaseSafe(path);
    expect(r.recovered, isTrue);
    expect(dir.listSync().any((e) => e.path.contains('.corrupt-')), isTrue);
    final repo = SqliteRepository(r.db);
    expect(repo.create('ok'), isNotEmpty);
    repo.close();
  });

  test('a healthy database persists across reopen (file)', () {
    final dir = Directory.systemTemp.createTempSync('mapscetch_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/y.db';
    var o = openDatabaseSafe(path);
    var repo = SqliteRepository(o.db);
    final id = repo.create('Keep');
    repo.save(ProjectState(
      layers: const [Layer(id: 'L1', name: 'Layer 1')],
      activeLayerId: 'L1',
      features: allTypes('L1'),
      projectId: id,
      projectName: 'Keep',
    ));
    repo.close();
    o = openDatabaseSafe(path);
    expect(o.recovered, isFalse);
    repo = SqliteRepository(o.db);
    expect(repo.load(id)!.features.length, 7);
    repo.close();
  });

  testWidgets('autosave debounces 500ms, flush writes immediately, status updates', (t) async {
    final repo = SqliteRepository(sqlite3.openInMemory());
    final c = mk(repo);
    final pc = c.read(persistenceProvider)..bootstrap();
    final id = c.read(projectProvider).projectId;
    expect(id, isNotEmpty);
    c.read(projectProvider.notifier).add(
        LineFeature(id: 'a', layerId: 'L1', style: _st, points: _pts));
    expect(pc.status.value, SaveStatus.pending);
    expect(repo.load(id)!.features, isEmpty); // not yet
    await t.pump(const Duration(milliseconds: 600));
    expect(repo.load(id)!.features.length, 1);
    expect(pc.status.value, SaveStatus.saved);

    c.read(projectProvider.notifier).add(
        LineFeature(id: 'b', layerId: 'L1', style: _st, points: _pts));
    pc.flush(); // e.g. app paused
    expect(repo.load(id)!.features.length, 2);
  });

  testWidgets('project switching keeps each project separate; tool prefs persist', (t) async {
    final repo = SqliteRepository(sqlite3.openInMemory());
    var c = mk(repo);
    var pc = c.read(persistenceProvider)..bootstrap();
    final first = c.read(projectProvider).projectId;
    c.read(projectProvider.notifier).add(
        LineFeature(id: 'a', layerId: 'L1', style: _st, points: _pts));
    c.read(toolProvider.notifier).setColor(0xFF00FF00);
    c.read(toolProvider.notifier).setInput(DrawInput.stylusOnly);
    pc.newProject(); // flushes the first
    final second = c.read(projectProvider).projectId;
    expect(second, isNot(first));
    expect(c.read(projectProvider).features, isEmpty);
    expect(c.read(projectProvider).projectName, 'Project 2');
    pc.openProject(first);
    expect(c.read(projectProvider).features.single.id, 'a');
    pc.deleteProject(first); // current -> falls back to the other one
    expect(c.read(projectProvider).projectId, second);
    expect(repo.list().length, 1);

    // "restart": new container, same DB
    pc.flush();
    c.dispose();
    c = mk(repo);
    pc = c.read(persistenceProvider)..bootstrap();
    expect(c.read(projectProvider).projectId, second);
    expect(c.read(toolProvider).color, 0xFF00FF00);
    expect(c.read(toolProvider).input, DrawInput.stylusOnly);
  });
}
