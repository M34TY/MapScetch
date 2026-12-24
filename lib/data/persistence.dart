import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/settings.dart';
import '../state/state.dart';
import 'repository.dart';

enum SaveStatus { saved, pending, error }

final repositoryProvider = Provider<ProjectRepository>(
    (ref) => throw UnimplementedError('repositoryProvider must be overridden'));

final persistenceProvider = Provider<PersistenceController>((ref) {
  final c = PersistenceController(ref);
  ref.onDispose(c.dispose);
  return c;
});

/// Autosave (debounced 500 ms + on app pause), project switching, and
/// persisted preferences. Data-safety rules: tech plan §10.
class PersistenceController with WidgetsBindingObserver {
  PersistenceController(this._ref) {
    WidgetsBinding.instance.addObserver(this);
    _ref.listen<ProjectState>(projectProvider, (prev, next) {
      if (next.projectId.isEmpty) return;
      if (prev != null &&
          prev.projectId == next.projectId &&
          identical(prev.features, next.features) &&
          identical(prev.layers, next.layers) &&
          prev.activeLayerId == next.activeLayerId &&
          prev.projectName == next.projectName &&
          prev.layerSeq == next.layerSeq) {
        return; // selection / history-only change
      }
      if (prev != null && prev.projectId != next.projectId) return; // load
      _dirty();
    });
    _ref.listen<ToolState>(toolProvider, (prev, next) => _prefsDirty());
    _ref.listen<AppSettings>(settingsProvider, (prev, next) {
      try {
        repo.setKv(_settingsKey, next.toJson());
      } catch (_) {}
    });
  }

  final Ref _ref;
  ProjectRepository get repo => _ref.read(repositoryProvider);

  final status = ValueNotifier<SaveStatus>(SaveStatus.saved);
  Timer? _saveTimer, _camTimer, _prefTimer;
  CameraPos? _camera;
  String lastError = '';

  static const _lastProjectKey = 'last_project';
  static const _toolKey = 'tool_prefs_v2'; // v2: stylus-only became the default (old saved default ignored)
  static const _baseKey = 'basemap';
  static const _settingsKey = 'settings_v1';

  // ---- bootstrap / switching ----

  /// Loads prefs and the last project (or creates the first one).
  void bootstrap() {
    final sraw = repo.getKv(_settingsKey);
    if (sraw != null) _ref.read(settingsProvider.notifier).set(AppSettings.fromJson(sraw));
    final raw = repo.getKv(_toolKey);
    if (raw != null) {
      try {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        final n = _ref.read(toolProvider.notifier);
        n.setColor((m['color'] as num).toInt());
        n.setSize((m['size'] as num).toDouble());
        n.setInput(DrawInput.values[(m['input'] as num).toInt().clamp(0, 2)]);
      } catch (_) {}
    }
    final last = repo.getKv(_lastProjectKey);
    if (last != null && _open(last)) return;
    final metas = repo.list();
    if (metas.isNotEmpty && _open(metas.first.id)) return;
    _open(repo.create('Project 1'));
  }

  bool _open(String id) {
    final d = repo.load(id);
    if (d == null) return false;
    _ref.read(projectProvider.notifier).load(d);
    // never write the previous project's view into this one
    _camera = d.camera ?? _camera;
    repo.setKv(_lastProjectKey, id);
    status.value = SaveStatus.saved;
    return true;
  }

  void openProject(String id) {
    flush();
    _open(id);
  }

  void newProject() {
    flush();
    final n = repo.list().length + 1;
    _open(repo.create('Project $n'));
  }

  void deleteProject(String id) {
    final cur = _ref.read(projectProvider).projectId;
    if (id == cur) {
      _saveTimer?.cancel();
      repo.delete(id);
      final rest = repo.list();
      if (rest.isEmpty || !_open(rest.first.id)) _open(repo.create('Project 1'));
    } else {
      repo.delete(id);
    }
  }

  void renameProject(String id, String name) {
    final n = name.trim();
    if (n.isEmpty) return;
    if (id == _ref.read(projectProvider).projectId) {
      _ref.read(projectProvider.notifier).renameProject(n); // autosaves
    } else {
      repo.rename(id, n);
    }
  }

  // ---- saving ----

  void _dirty() {
    status.value = SaveStatus.pending;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), flush);
  }

  /// Writes pending changes now (also called when the app is paused).
  void flush() {
    _saveTimer?.cancel();
    _saveTimer = null;
    _camTimer?.cancel();
    _camTimer = null;
    _prefTimer?.cancel();
    _prefTimer = null;
    final s = _ref.read(projectProvider);
    if (s.projectId.isNotEmpty) {
      try {
        repo.save(s, camera: _camera);
        status.value = SaveStatus.saved;
      } catch (e) {
        lastError = '$e';
        status.value = SaveStatus.error;
      }
    }
    _writePrefs();
  }

  void cameraChanged(double lat, double lon, double zoom, double rotation) {
    _camera = CameraPos(lat, lon, zoom, rotation);
    _camTimer?.cancel();
    _camTimer = Timer(const Duration(seconds: 1), () {
      final id = _ref.read(projectProvider).projectId;
      final c = _camera;
      if (id.isEmpty || c == null) return;
      try {
        repo.saveCamera(id, c);
      } catch (_) {}
    });
  }

  void _prefsDirty() {
    _prefTimer?.cancel();
    _prefTimer = Timer(const Duration(milliseconds: 500), _writePrefs);
  }

  void _writePrefs() {
    try {
      final t = _ref.read(toolProvider);
      repo.setKv(_toolKey,
          jsonEncode({'color': t.color, 'size': t.sizePx, 'input': t.input.index}));
    } catch (_) {}
  }

  String? get savedBasemap => repo.getKv(_baseKey);
  void setBasemap(String id) {
    try {
      repo.setKv(_baseKey, id);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      flush();
    }
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    try {
      flush();
    } catch (_) {}
    _camTimer?.cancel();
    status.dispose();
  }
}
