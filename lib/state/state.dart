import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/feature.dart';

enum DrawInput { stylusOnly, stylusAndFinger, fingerOnly }

const kPalette = <int>[
  0xFFE53935, // red
  0xFFFB8C00, // orange
  0xFFFDD835, // yellow
  0xFF43A047, // green
  0xFF1E88E5, // blue
  0xFF8E24AA, // purple
  0xFF212121, // black
  0xFFFFFFFF, // white
];

const kSizePresets = <(String, double)>[
  ('XS', 2),
  ('S', 4),
  ('M', 8),
  ('L', 16),
  ('XL', 32),
];

class ToolState {
  const ToolState({
    this.tool = ToolKind.pan,
    this.color = 0xFFE53935,
    this.sizePx = 4,
    this.input = DrawInput.stylusAndFinger,
  });
  final ToolKind tool;
  final int color;

  /// Chosen stroke size in screen px at the zoom where it was chosen/used.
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

class ProjectState {
  const ProjectState({this.features = const [], this.redo = const []});
  final List<Feature> features;
  final List<Feature> redo;
  bool get canUndo => features.isNotEmpty;
  bool get canRedo => redo.isNotEmpty;
}

/// Add-only history for now (commands expand in Phase 2: delete/restyle).
class ProjectNotifier extends Notifier<ProjectState> {
  @override
  ProjectState build() => const ProjectState();

  void add(Feature f) =>
      state = ProjectState(features: [...state.features, f], redo: const []);

  void undo() {
    if (!state.canUndo) return;
    final last = state.features.last;
    state = ProjectState(
      features: state.features.sublist(0, state.features.length - 1),
      redo: [...state.redo, last],
    );
  }

  void redo() {
    if (!state.canRedo) return;
    final f = state.redo.last;
    state = ProjectState(
      features: [...state.features, f],
      redo: state.redo.sublist(0, state.redo.length - 1),
    );
  }
}

final projectProvider =
    NotifierProvider<ProjectNotifier, ProjectState>(ProjectNotifier.new);
