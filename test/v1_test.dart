import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:mapscetch/app/settings_screen.dart' show kAppVersion;
import 'package:mapscetch/data/geojson.dart';
import 'package:mapscetch/data/persistence.dart';
import 'package:mapscetch/data/repository.dart';
import 'package:mapscetch/domain/feature.dart';
import 'package:mapscetch/geo/geodesy.dart';
import 'package:mapscetch/map/basemap.dart';
import 'package:mapscetch/map/offline_tile_client.dart';
import 'package:mapscetch/state/state.dart';
import 'package:sqlite3/sqlite3.dart';

const st = StyleSpec(color: 0xFFE53935, widthRef: 2);
const sq = [LatLng(52, 5), LatLng(52, 5.001), LatLng(51.999, 5.001), LatLng(51.999, 5)];
BoxFeature box(String id, [String layer = 'L1']) =>
    BoxFeature(id: id, layerId: layer, style: st, corners: sq);

void main() {
  ProviderContainer mk() {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    return c;
  }

  test('app version matches pubspec', () {
    final v = RegExp(r'^version: ([\d.]+)\+', multiLine: true)
        .firstMatch(File('pubspec.yaml').readAsStringSync())![1];
    expect(kAppVersion, v);
  });

  test('ids are unique even within one microsecond', () {
    expect({for (var i = 0; i < 5000; i++) newFeatureId()}.length, 5000);
  });

  test('geodesic direct is the inverse of distance (all bearings, 1 m - 100 km)', () {
    const c = LatLng(52.37, 4.89);
    for (final d in [1.0, 250.0, 100000.0]) {
      for (var i = 0; i < 12; i++) {
        final p = geodesicDestination(c, i * pi / 6, d);
        expect(geodesicDistance(c, p), closeTo(d, max(1e-3, d * 1e-8)));
      }
    }
    final north = geodesicDestination(c, 0, 1000), east = geodesicDestination(c, pi / 2, 1000);
    expect(north.latitude, greaterThan(c.latitude));
    expect(east.longitude, greaterThan(c.longitude));
  });

  test('rotated: 90 deg keeps centre and side lengths; 360 deg is identity', () {
    final f = box('a');
    final c = f.refBounds.center;
    final q = f.rotated(pi / 2, c);
    expect((q.refBounds.center - c).distance, lessThan(1e-6));
    expect(q.refBounds.width, closeTo(f.refBounds.height, 1e-6));
    final full = f.rotated(2 * pi, c);
    for (var i = 0; i < 4; i++) {
      expect((full.refPts[i] - f.refPts[i]).distance, lessThan(1e-6));
    }
    expect(q.id, 'a');
  });

  test('restyle selected: one undo step, blocked on locked layer', () {
    final c = mk();
    final n = c.read(projectProvider.notifier);
    n.add(box('a'));
    n.select('a');
    n.restyleSelected(color: 0xFF1E88E5);
    expect(c.read(projectProvider).features.single.style.color, 0xFF1E88E5);
    expect(c.read(projectProvider).features.single.style.widthRef, 2);
    n.undo();
    expect(c.read(projectProvider).features.single.style.color, 0xFFE53935);
    n.toggleLocked('L1');
    expect(c.read(projectProvider).selectedId, isNull);
    n.select('a');
    n.restyleSelected(color: 0xFF1E88E5);
    expect(c.read(projectProvider).features.single.style.color, 0xFFE53935);
  });

  test('layer reorder changes render order and survives save/load', () {
    final repo = SqliteRepository(sqlite3.openInMemory());
    final c = ProviderContainer(overrides: [repositoryProvider.overrideWithValue(repo)]);
    addTearDown(c.dispose);
    TestWidgetsFlutterBinding.ensureInitialized();
    c.read(persistenceProvider).bootstrap();
    final n = c.read(projectProvider.notifier);
    n.add(box('low'));
    n.addLayer();
    n.add(box('high', 'L2'));
    expect([for (final f in c.read(projectProvider).renderFeatures) f.id], ['low', 'high']);
    n.reorderLayer(0, 1);
    expect([for (final f in c.read(projectProvider).renderFeatures) f.id], ['high', 'low']);
    c.read(persistenceProvider).flush();
    final d = repo.load(c.read(projectProvider).projectId)!;
    expect([for (final l in d.layers) l.id], ['L2', 'L1']);
  });

  test('switching project never saves the old camera into the new project', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final repo = SqliteRepository(sqlite3.openInMemory());
    final c = ProviderContainer(overrides: [repositoryProvider.overrideWithValue(repo)]);
    addTearDown(c.dispose);
    final p = c.read(persistenceProvider)..bootstrap();
    final a = c.read(projectProvider).projectId;
    p.cameraChanged(10, 10, 15, 0);
    final b = repo.db.select("SELECT 'pB' AS id").first['id'] as String;
    repo.db.execute("INSERT INTO project SELECT 'pB','B',0,0,'L1',1,20,20,16,0");
    p.openProject(b);
    p.flush();
    expect(repo.load(a)!.camera!.lat, 10);
    expect(repo.load(b)!.camera!.lat, 20);
  });

  test('database from a newer app version is not downgraded', () {
    final db = sqlite3.openInMemory();
    SqliteRepository(db);
    db.execute('PRAGMA user_version = 7');
    SqliteRepository(db);
    expect(db.select('PRAGMA user_version').first.columnAt(0), 7);
  });

  test('GeoJSON export: closed CCW rings, circle radius, measure values', () {
    final c = mk();
    final n = c.read(projectProvider.notifier);
    n.add(box('b'));
    n.add(CircleFeature(id: 'c', layerId: 'L1', style: st, center: sq[0], radiusM: 50));
    n.add(MeasureFeature(id: 'm', layerId: 'L1', style: st, points: sq.sublist(0, 2), area: false));
    final j = jsonDecode(projectToGeoJson(c.read(projectProvider))) as Map<String, dynamic>;
    final fs = j['features'] as List;
    expect(fs.length, 3);
    final ring = fs[0]['geometry']['coordinates'][0] as List;
    expect(ring.length, 5);
    expect(ring.first, ring.last);
    var area = 0.0;
    for (var i = 0; i < 4; i++) {
      area += ring[i][0] * ring[i + 1][1] - ring[i + 1][0] * ring[i][1];
    }
    expect(area, greaterThan(0));
    expect(fs[1]['properties']['radius_m'], 50);
    expect(fs[2]['geometry']['type'], 'LineString');
    expect(fs[2]['properties']['length_m'], closeTo(68.6, 0.2));
  });

  test('basemaps: no key needed by default, unknown name falls back to OSM', () {
    expect(baseMaps.first.id, BaseMapId.osm);
    expect(baseMaps.any((b) => b.id == BaseMapId.satellite), isFalse);
    expect(baseMapByName('gone').id, BaseMapId.osm);
    final aerial = baseMapByName('aerialNl');
    expect(aerial.covers(const LatLng(52.37, 4.89)), isTrue);
    expect(aerial.covers(const LatLng(48.85, 2.35)), isFalse);
  });

  group('offline tile client', () {
    final down = OfflineTileClient(MockClient((_) => throw const SocketException('down')));
    test('expired cached tile is reused when the network is down', () async {
      final r = await down.get(Uri.parse('https://x/1.png'), headers: {'if-none-match': 'abc'});
      expect(r.statusCode, 304);
      expect(r.headers['etag'], 'abc');
    });
    test('uncached tile still reports the error', () {
      expect(down.get(Uri.parse('https://x/1.png')), throwsA(isA<SocketException>()));
    });
    test('online responses pass through', () async {
      final up = OfflineTileClient(MockClient((_) async => http.Response('ok', 200)));
      expect((await up.get(Uri.parse('https://x'))).body, 'ok');
    });
  });
}
