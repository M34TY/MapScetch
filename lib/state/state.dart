import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repository.dart' show CameraPos, ProjectData;
import '../domain/feature.dart';

enum DrawInput { stylusOnly, stylusAndFinger, fingerOnly }

const kPalette = <int>[
  0xFFE53935, 0xFFFB8C00, 0xFFFDD835, 0xFF43A047,
  0xFF1E88E5, 0xFF8E24AA, 0xFF212121, 0xFFFFFFFF,
];

const kSizePresets = <(String, double)>[
  ('XS', 2), ('S', 4), ('M', 8), ('L', 16), ('XL', 32),
];

class ToolState {
  const ToolState({
    this.tool = ToolKind.pan,
    this.color = 0xFFE53935,
    this.sizePx = 4,
    this.input = DrawInput.stylusOnly,
  });
  final ToolKind tool;
  final int color;
  final double sizePx;
  final DrawInput input;

  ToolState copyWith({ToolKind? tool, int? color, double? sizePx, DrawInput? input}) =>
      ToolState(
        tool: tool ?? this.tool,
        color: color ?? this.color,
        sizePx: sizePx ?? this.sizePx,
        input: input ?? this.input,
      );
}

class ToolNotifier extends Notifier<ToolState> {
  @override
  ToolState build() => const ToolState();
  void setTool(ToolKind t) => state = state.copyWith(tool: t);
  void setColor(int c) => state = state.copyWith(color: c);
  void setSize(double s) => state = state.copyWith(sizePx: s.clamp(1, 64));
  void setInput(DrawInput i) => state = state.copyWith(input: i);
}

final toolProvider = NotifierProvider<ToolNotifier, ToolState>(ToolNotifier.new);

// ---------------------------------------------------------------- layers

class Layer {
  const Layer({required this.id, required this.name, this.visible = true, this.locked = false});
  final String id;
  final String name;
  final bool visible;
  final bool locked;

  Layer copyWith({String? name, bool? visible, bool? locked}) => Layer(
      id: id,
      name: name ?? this.name,
      visible: visible ?? this.visible,
      locked: locked ?? this.locked);
}

class ProjectState {
  const ProjectState({
    required this.layers,
    required this.activeLayerId,
    this.features = const [],
    this.selectedId,
    this.undo = const [],
    this.redo = const [],
    this.layerSeq = 1,
    this.projectId = '',
    this.projectName = '',
    this.loadSerial = 0,
    this.startCamera,
  });

  final List<Layer> layers;
  final String activeLayerId;
  final List<Feature> features;
  final String? selectedId;
  final List<Command> undo;
  final List<Command> redo;
  final int layerSeq;

  /// Id/name of the open project ('' = none loaded yet).
  final String projectId;
  final String projectName;

  /// Incremented on every project load (UI moves the camera on change).
  final int loadSerial;
  final CameraPos? startCamera;

  bool get canUndo => undo.isNotEmpty;
  bool get canRedo => redo.isNotEmpty;

  Layer get activeLayer =>
      layers.firstWhere((l) => l.id == activeLayerId, orElse: () => layers.first);

  Layer? layerById(String id) {
    for (final l in layers) {
      if (l.id == id) return l;
    }
    return null;
  }

  Feature? get selected {
    for (final f in features) {
      if (f.id == selectedId) return f;
    }
    return null;
  }

  /// Features of visible layers, in layer order then draw order.
  List<Feature> get renderFeatures => [
        for (final l in layers)
          if (l.visible) ...features.where((f) => f.layerId == l.id)
      ];

  int countIn(String layerId) => features.where((f) => f.layerId == layerId).length;

  ProjectState copyWith({
    List<Layer>? layers,
    String? activeLayerId,
    List<Feature>? features,
    Object? selectedId = _keep,
    List<Command>? undo,
    List<Command>? redo,
    int? layerSeq,
    String? projectName,
  }) =>
      ProjectState(
        projectId: projectId,
        projectName: projectName ?? this.projectName,
        loadSerial: loadSerial,
        startCamera: startCamera,
        layers: layers ?? this.layers,
        activeLayerId: activeLayerId ?? this.activeLayerId,
        features: features ?? this.features,
        selectedId: identical(selectedId, _keep) ? this.selectedId : selectedId as String?,
        undo: undo ?? this.undo,
        redo: redo ?? this.redo,
        layerSeq: layerSeq ?? this.layerSeq,
      );
}

const Object _keep = Object();

// -------------------------------------------------------------- commands

abstract class Command {
  ProjectState apply(ProjectState s);
  ProjectState revert(ProjectState s);
}

class AddFeatureCmd extends Command {
  AddFeatureCmd(this.f);
  final Feature f;
  @override
  ProjectState apply(ProjectState s) => s.copyWith(features: [...s.features, f]);
  @override
  ProjectState revert(ProjectState s) => s.copyWith(
      features: s.features.where((x) => x.id != f.id).toList(),
      selectedId: s.selectedId == f.id ? null : s.selectedId);
}

class RemoveFeatureCmd extends Command {
  RemoveFeatureCmd(this.f, this.index);
  final Feature f;
  final int index;
  @override
  ProjectState apply(ProjectState s) => s.copyWith(
      features: s.features.where((x) => x.id != f.id).toList(),
      selectedId: s.selectedId == f.id ? null : s.selectedId);
  @override
  ProjectState revert(ProjectState s) {
    final l = [...s.features];
    l.insert(index.clamp(0, l.length), f);
    return s.copyWith(features: l);
  }
}

class MoveFeatureCmd extends Command {
  MoveFeatureCmd(this.before, this.after);
  final Feature before, after;
  ProjectState _swap(ProjectState s, Feature to) => s.copyWith(
      features: [for (final x in s.features) x.id == to.id ? to : x]);
  @override
  ProjectState apply(ProjectState s) => _swap(s, after);
  @override
  ProjectState revert(ProjectState s) => _swap(s, before);
}

class SetFeaturesCmd extends Command {
  SetFeaturesCmd(this.before, this.after);
  final List<Feature> before, after;
  @override
  ProjectState apply(ProjectState s) => s.copyWith(features: after, selectedId: null);
  @override
  ProjectState revert(ProjectState s) => s.copyWith(features: before, selectedId: null);
}

class AddLayerCmd extends Command {
  AddLayerCmd(this.layer, this.prevActive);
  final Layer layer;
  final String prevActive;
  @override
  ProjectState apply(ProjectState s) =>
      s.copyWith(layers: [...s.layers, layer], activeLayerId: layer.id);
  @override
  ProjectState revert(ProjectState s) => s.copyWith(
      layers: s.layers.where((l) => l.id != layer.id).toList(), activeLayerId: prevActive);
}

class RemoveLayerCmd extends Command {
  RemoveLayerCmd(this.layer, this.index, this.feats, this.prevActive);
  final Layer layer;
  final int index;
  final List<Feature> feats;
  final String prevActive;
  @override
  ProjectState apply(ProjectState s) {
    final layers = s.layers.where((l) => l.id != layer.id).toList();
    final active = s.activeLayerId == layer.id ? layers.first.id : s.activeLayerId;
    final sel = feats.any((f) => f.id == s.selectedId) ? null : s.selectedId;
    return s.copyWith(
      layers: layers,
      features: s.features.where((f) => f.layerId != layer.id).toList(),
      activeLayerId: active,
      selectedId: sel,
    );
  }

  @override
  ProjectState revert(ProjectState s) {
    final layers = [...s.layers]..insert(index.clamp(0, s.layers.length), layer);
    return s.copyWith(
        layers: layers, features: [...s.features, ...feats], activeLayerId: prevActive);
  }
}

const _kMaxHistory = 200;

class ProjectNotifier extends Notifier<ProjectState> {
  @override
  ProjectState build() => const ProjectState(
        layers: [Layer(id: 'L1', name: 'Layer 1')],
        activeLayerId: 'L1',
      );

  void _do(Command c) {
    final next = c.apply(state);
    final undo = [...state.undo, c];
    if (undo.length > _kMaxHistory) undo.removeAt(0);
    state = next.copyWith(undo: undo, redo: const []);
  }

  void undo() {
    if (!state.canUndo) return;
    final c = state.undo.last;
    state = c.revert(state).copyWith(
        undo: state.undo.sublist(0, state.undo.length - 1), redo: [...state.redo, c]);
  }

  void redo() {
    if (!state.canRedo) return;
    final c = state.redo.last;
    state = c.apply(state).copyWith(
        redo: state.redo.sublist(0, state.redo.length - 1), undo: [...state.undo, c]);
  }

  /// Replace everything with [d] (history is not persisted -> cleared).
  void load(ProjectData d) {
    _eraseSnap = null;
    state = ProjectState(
      layers: d.layers,
      activeLayerId: d.activeLayerId,
      features: d.features,
      layerSeq: d.layerSeq,
      projectId: d.id,
      projectName: d.name,
      loadSerial: state.loadSerial + 1,
      startCamera: d.camera,
    );
  }

  void renameProject(String name) {
    final n = name.trim();
    if (n.isEmpty) return;
    state = state.copyWith(projectName: n);
  }

  // partial erase: live updates without history, one undo step per stroke
  List<Feature>? _eraseSnap;
  void eraseBegin() => _eraseSnap = state.features;
  void eraseApply(List<Feature> next) => state = state.copyWith(features: next);
  void eraseEnd() {
    final before = _eraseSnap;
    _eraseSnap = null;
    if (before == null || identical(before, state.features)) return;
    final undo = [...state.undo, SetFeaturesCmd(before, state.features)];
    if (undo.length > _kMaxHistory) undo.removeAt(0);
    state = state.copyWith(undo: undo, redo: const []);
  }

  // features
  void add(Feature f) => _do(AddFeatureCmd(f));

  void remove(String id) {
    final i = state.features.indexWhere((f) => f.id == id);
    if (i < 0) return;
    _do(RemoveFeatureCmd(state.features[i], i));
  }

  void move(Feature before, Feature after) => _do(MoveFeatureCmd(before, after));

  /// Selected feature if its layer may be edited.
  Feature? get editable {
    final f = state.selected;
    if (f == null) return null;
    final l = state.layerById(f.layerId);
    return l == null || !l.visible || l.locked ? null : f;
  }

  /// Change colour and/or width of the selected drawing (one undo step).
  void restyleSelected({int? color, double? widthRef}) {
    final f = editable;
    if (f == null) return;
    final s = StyleSpec(color: color ?? f.style.color, widthRef: widthRef ?? f.style.widthRef);
    if (s.color == f.style.color && s.widthRef == f.style.widthRef) return;
    move(f, f.withStyle(s));
  }

  void select(String? id) => state = state.copyWith(selectedId: id);

  // layers
  void setActive(String id) => state = state.copyWith(activeLayerId: id);

  void addLayer() {
    final seq = state.layerSeq + 1;
    final layer = Layer(id: 'L$seq', name: 'Layer $seq');
    final next = state.copyWith(layerSeq: seq);
    state = next;
    _do(AddLayerCmd(layer, next.activeLayerId));
  }

  void _updateLayer(String id, Layer Function(Layer) f) {
    state = state.copyWith(layers: [for (final l in state.layers) l.id == id ? f(l) : l]);
    // a hidden/locked layer cannot keep an editable selection
    if (state.selectedId != null && editable == null) select(null);
  }

  /// Move a layer in the drawing order (0 = bottom).
  void reorderLayer(int from, int to) {
    final l = [...state.layers];
    if (from < 0 || from >= l.length) return;
    final x = l.removeAt(from);
    l.insert(to.clamp(0, l.length), x);
    state = state.copyWith(layers: l);
  }

  void toggleVisible(String id) => _updateLayer(id, (l) => l.copyWith(visible: !l.visible));
  void toggleLocked(String id) => _updateLayer(id, (l) => l.copyWith(locked: !l.locked));
  void rename(String id, String name) {
    final n = name.trim();
    if (n.isEmpty) return;
    _updateLayer(id, (l) => l.copyWith(name: n));
  }

  /// Returns false if it is the last layer.
  bool removeLayer(String id) {
    if (state.layers.length <= 1) return false;
    final i = state.layers.indexWhere((l) => l.id == id);
    if (i < 0) return false;
    _do(RemoveLayerCmd(state.layers[i], i,
        state.features.where((f) => f.layerId == id).toList(), state.activeLayerId));
    return true;
  }
}

final projectProvider =
    NotifierProvider<ProjectNotifier, ProjectState>(ProjectNotifier.new);
