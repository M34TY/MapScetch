import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import '../domain/feature.dart';
import '../state/state.dart';
import 'feature_codec.dart';

class CameraPos {
  const CameraPos(this.lat, this.lon, this.zoom, this.rotation);
  final double lat, lon, zoom, rotation;
}

class ProjectMeta {
  const ProjectMeta(this.id, this.name, this.createdAt, this.updatedAt, this.featureCount);
  final String id, name;
  final DateTime createdAt, updatedAt;
  final int featureCount;
}

class ProjectData {
  const ProjectData({
    required this.id,
    required this.name,
    required this.layers,
    required this.activeLayerId,
    required this.layerSeq,
    required this.features,
    this.camera,
  });
  final String id, name;
  final List<Layer> layers;
  final String activeLayerId;
  final int layerSeq;
  final List<Feature> features;
  final CameraPos? camera;
}

abstract class ProjectRepository {
  List<ProjectMeta> list();
  ProjectData? load(String id);
  String create(String name);
  void save(ProjectState s, {CameraPos? camera});
  void saveCamera(String id, CameraPos camera);
  void rename(String id, String name);
  void delete(String id);
  String? getKv(String key);
  void setKv(String key, String value);
  void close();
}

/// Opens (or creates) the DB. If the file is corrupt it is moved aside to
/// `<path>.corrupt-<timestamp>` and a fresh DB is created ([recovered] = true).
({Database db, bool recovered}) openDatabaseSafe(String path) {
  try {
    final db = sqlite3.open(path);
    final r = db.select('PRAGMA quick_check');
    if (r.isEmpty || r.first.columnAt(0) != 'ok') {
      db.dispose();
      throw const FormatException('quick_check failed');
    }
    return (db: db, recovered: false);
  } catch (_) {
    final f = File(path);
    if (f.existsSync()) {
      f.renameSync('$path.corrupt-${DateTime.now().millisecondsSinceEpoch}');
    }
    for (final ext in const ['-wal', '-shm']) {
      final w = File('$path$ext');
      if (w.existsSync()) w.deleteSync();
    }
    return (db: sqlite3.open(path), recovered: true);
  }
}

class SqliteRepository implements ProjectRepository {
  SqliteRepository(this.db) {
    db.execute('PRAGMA foreign_keys = ON');
    try {
      db.execute('PRAGMA journal_mode = WAL'); // no-op for in-memory
    } catch (_) {}
    db.execute('PRAGMA synchronous = NORMAL');
    _migrate();
  }

  final Database db;
  static const schemaVersion = 1;

  // What the DB currently holds for the open project (identity-diffed saves).
  String? _cacheProject;
  Map<String, Feature> _cacheFeatures = {};
  List<String> _cacheOrder = [];

  void _migrate() {
    final v = db.select('PRAGMA user_version').first.columnAt(0) as int;
    if (v >= schemaVersion) return; // current, or written by a newer app version
    db.execute('BEGIN');
    try {
      if (v < 1) {
        db.execute('''
          CREATE TABLE project(
            id TEXT PRIMARY KEY, name TEXT NOT NULL,
            created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,
            active_layer TEXT NOT NULL, layer_seq INTEGER NOT NULL,
            cam_lat REAL, cam_lon REAL, cam_zoom REAL, cam_rot REAL)''');
        db.execute('''
          CREATE TABLE layer(
            project_id TEXT NOT NULL REFERENCES project(id) ON DELETE CASCADE,
            id TEXT NOT NULL, name TEXT NOT NULL,
            visible INTEGER NOT NULL, locked INTEGER NOT NULL, ord INTEGER NOT NULL,
            PRIMARY KEY(project_id, id))''');
        db.execute('''
          CREATE TABLE feature(
            project_id TEXT NOT NULL REFERENCES project(id) ON DELETE CASCADE,
            id TEXT NOT NULL, layer_id TEXT NOT NULL, type TEXT NOT NULL,
            geom TEXT NOT NULL, style TEXT NOT NULL, z INTEGER NOT NULL,
            min_lat REAL, min_lon REAL, max_lat REAL, max_lon REAL,
            updated_at INTEGER NOT NULL,
            PRIMARY KEY(project_id, id))''');
        db.execute('CREATE INDEX feature_z ON feature(project_id, z)');
        db.execute('CREATE TABLE kv(k TEXT PRIMARY KEY, v TEXT NOT NULL)');
      }
      // future: if (v < 2) { ALTER ... }
      db.execute('PRAGMA user_version = $schemaVersion');
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  int _now() => DateTime.now().millisecondsSinceEpoch;

  @override
  List<ProjectMeta> list() {
    final rows = db.select('''
      SELECT p.id, p.name, p.created_at, p.updated_at,
             (SELECT COUNT(*) FROM feature f WHERE f.project_id = p.id) AS n
      FROM project p ORDER BY p.updated_at DESC''');
    return [
      for (final r in rows)
        ProjectMeta(
          r['id'] as String,
          r['name'] as String,
          DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
          DateTime.fromMillisecondsSinceEpoch(r['updated_at'] as int),
          r['n'] as int,
        )
    ];
  }

  @override
  String create(String name) {
    final id = 'p${_now().toRadixString(36)}';
    final t = _now();
    db.execute('BEGIN');
    try {
      db.execute(
          'INSERT INTO project(id,name,created_at,updated_at,active_layer,layer_seq) VALUES (?,?,?,?,?,?)',
          [id, name, t, t, 'L1', 1]);
      db.execute(
          'INSERT INTO layer(project_id,id,name,visible,locked,ord) VALUES (?,?,?,?,?,?)',
          [id, 'L1', 'Layer 1', 1, 0, 0]);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    return id;
  }

  @override
  ProjectData? load(String id) {
    final pr = db.select('SELECT * FROM project WHERE id = ?', [id]);
    if (pr.isEmpty) return null;
    final p = pr.first;
    final layers = [
      for (final r in db.select('SELECT * FROM layer WHERE project_id = ? ORDER BY ord', [id]))
        Layer(
          id: r['id'] as String,
          name: r['name'] as String,
          visible: (r['visible'] as int) != 0,
          locked: (r['locked'] as int) != 0,
        )
    ];
    final feats = <Feature>[];
    for (final r in db.select('SELECT * FROM feature WHERE project_id = ? ORDER BY z', [id])) {
      try {
        feats.add(decodeFeature(
          id: r['id'] as String,
          layerId: r['layer_id'] as String,
          type: r['type'] as String,
          geom: r['geom'] as String,
          style: r['style'] as String,
        ));
      } catch (_) {
        // skip an unreadable feature instead of failing the whole project
      }
    }
    _cacheProject = id;
    _cacheFeatures = {for (final f in feats) f.id: f};
    _cacheOrder = [for (final f in feats) f.id];
    final lat = p['cam_lat'];
    final cam = lat == null
        ? null
        : CameraPos((lat as num).toDouble(), (p['cam_lon'] as num).toDouble(),
            (p['cam_zoom'] as num).toDouble(), (p['cam_rot'] as num).toDouble());
    final safeLayers = layers.isEmpty ? const [Layer(id: 'L1', name: 'Layer 1')] : layers;
    var active = p['active_layer'] as String;
    if (!safeLayers.any((l) => l.id == active)) active = safeLayers.first.id;
    return ProjectData(
      id: id,
      name: p['name'] as String,
      layers: safeLayers,
      activeLayerId: active,
      layerSeq: p['layer_seq'] as int,
      features: feats,
      camera: cam,
    );
  }

  /// Incremental, transactional save: only added/changed/removed features
  /// are written (features are immutable -> identity diff).
  @override
  void save(ProjectState s, {CameraPos? camera}) {
    final id = s.projectId;
    if (id.isEmpty) return;
    if (_cacheProject != id) {
      _cacheProject = id;
      _cacheFeatures = {};
      _cacheOrder = [];
      // cache empty -> everything is (re)written; INSERT OR REPLACE is idempotent
    }
    final t = _now();
    db.execute('BEGIN');
    try {
      db.execute(
          'UPDATE project SET name=?, updated_at=?, active_layer=?, layer_seq=? WHERE id=?',
          [s.projectName, t, s.activeLayerId, s.layerSeq, id]);
      if (camera != null) _writeCamera(id, camera);

      db.execute('DELETE FROM layer WHERE project_id = ?', [id]);
      final ls = db.prepare(
          'INSERT INTO layer(project_id,id,name,visible,locked,ord) VALUES (?,?,?,?,?,?)');
      for (var i = 0; i < s.layers.length; i++) {
        final l = s.layers[i];
        ls.execute([id, l.id, l.name, l.visible ? 1 : 0, l.locked ? 1 : 0, i]);
      }
      ls.dispose();

      final currentIds = {for (final f in s.features) f.id};
      final del = db.prepare('DELETE FROM feature WHERE project_id=? AND id=?');
      for (final oldId in _cacheFeatures.keys) {
        if (!currentIds.contains(oldId)) del.execute([id, oldId]);
      }
      del.dispose();

      final up = db.prepare('''
        INSERT OR REPLACE INTO feature
          (project_id,id,layer_id,type,geom,style,z,min_lat,min_lon,max_lat,max_lon,updated_at)
        VALUES (?,?,?,?,?,?,?,?,?,?,?,?)''');
      for (var i = 0; i < s.features.length; i++) {
        final f = s.features[i];
        if (identical(_cacheFeatures[f.id], f)) continue;
        final bb = featureBbox(f);
        up.execute([id, f.id, f.layerId, featureType(f), encodeGeom(f), encodeStyle(f.style),
          i, bb.$1, bb.$2, bb.$3, bb.$4, t]);
      }
      up.dispose();

      final order = [for (final f in s.features) f.id];
      if (!_sameOrder(order, _cacheOrder)) {
        final z = db.prepare('UPDATE feature SET z=? WHERE project_id=? AND id=?');
        for (var i = 0; i < order.length; i++) {
          z.execute([i, id, order[i]]);
        }
        z.dispose();
      }
      db.execute('COMMIT');
      _cacheFeatures = {for (final f in s.features) f.id: f};
      _cacheOrder = order;
    } catch (_) {
      db.execute('ROLLBACK');
      _cacheProject = null; // force a full rewrite next time
      rethrow;
    }
  }

  bool _sameOrder(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _writeCamera(String id, CameraPos c) => db.execute(
      'UPDATE project SET cam_lat=?, cam_lon=?, cam_zoom=?, cam_rot=? WHERE id=?',
      [c.lat, c.lon, c.zoom, c.rotation, id]);

  @override
  void saveCamera(String id, CameraPos camera) => _writeCamera(id, camera);

  @override
  void rename(String id, String name) =>
      db.execute('UPDATE project SET name=?, updated_at=? WHERE id=?', [name, _now(), id]);

  @override
  void delete(String id) {
    db.execute('DELETE FROM project WHERE id = ?', [id]); // cascades
    if (_cacheProject == id) {
      _cacheProject = null;
      _cacheFeatures = {};
      _cacheOrder = [];
    }
  }

  @override
  String? getKv(String key) {
    final r = db.select('SELECT v FROM kv WHERE k = ?', [key]);
    return r.isEmpty ? null : r.first['v'] as String;
  }

  @override
  void setKv(String key, String value) =>
      db.execute('INSERT OR REPLACE INTO kv(k,v) VALUES (?,?)', [key, value]);

  @override
  void close() => db.dispose();
}
