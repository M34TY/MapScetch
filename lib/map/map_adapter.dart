import 'dart:ui';

/// Seam between app code and the map engine so flutter_map can be swapped
/// for MapLibre if the Phase 0 perf gate fails.
abstract interface class MapCameraView {
  double get zoom;
  double get rotationDeg;
  Size get viewport;

  /// Top-left of the viewport in world-pixel space at the current zoom.
  Offset get pixelOrigin;

  /// Project lat/lon to world pixels at [zoom].
  Offset project(double lat, double lon, double zoom);
}
