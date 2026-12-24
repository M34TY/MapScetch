import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../domain/feature.dart';

/// Holds in-progress (uncommitted) drawing state, outside Riverpod because it
/// changes at pointer rate (tech plan §1: high-frequency state via Listenable).
class DrawSession {
  /// Shape currently being drawn (includes rubber-band point for line/polygon).
  final draft = ValueNotifier<Feature?>(null);

  /// Committed vertices of an unfinished line/polygon.
  final pending = ValueNotifier<List<LatLng>>(const []);

  /// Feature id hidden from the committed layer while it is being moved.
  final hidden = ValueNotifier<String?>(null);

  /// Eraser cursor ring (screen position, radius px).
  final eraser = ValueNotifier<(Offset, double)?>(null);

  /// Wired by the input layer so UI chips can trigger them.
  void Function([ToolKind?])? onFinish;
  VoidCallback? onBackVertex;

  void setDraft(Feature? f) => draft.value = f;

  void setPending(List<LatLng> p) => pending.value = p;

  void cancel() {
    draft.value = null;
    hidden.value = null;
    eraser.value = null;
    pending.value = const [];
  }

  void dispose() {
    draft.dispose();
    hidden.dispose();
    eraser.dispose();
    pending.dispose();
  }
}
