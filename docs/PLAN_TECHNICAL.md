# MapScetch — Technical Plan (DRAFT v0.1)

## 1. Stack
- Flutter (stable), Dart 3, Android minSdk 26, target latest.
- Map: `flutter_map` (raster tiles, pluggable CRS EPSG:3857) + `latlong2`. Alternative considered: MapLibre Native (GPU, vector tiles, harder custom overlay) — revisit if perf fails.
- State: Riverpod. Persistence: Drift (SQLite) or Isar; geometry stored as JSON/WKB per feature.
- Geodesy: `geobase`/own Vincenty or Karney for length; spherical/ellipsoidal polygon area (equal-area projection or Chamberlain–Duquette).
- Tests: flutter_test, golden tests, integration_test.

## 2. Architecture (layers)
```
presentation/  map_screen, toolbar, layer_panel, size_picker, basemap_picker
application/   controllers (tool, selection, history, layers, measure)
domain/        Feature (sealed: Line, Polygon, Rect, Circle, Freehand, Measure), Layer, Style, Project
data/          repositories, db, tile providers config
render/        DrawingOverlay (CustomPainter), hit-testing, LOD/simplification, label placement
```
Single source of truth: `Project{layers[], features[]}`. Commands pattern for undo/redo (add/modify/delete/restyle).

## 3. Coordinate model
- All geometry stored **WGS84 lat/lon** (Circle = center + radius in meters; Rect = two corners in geo, rendered as geographic rect).
- Render: project lat/lon → screen via MapCamera each frame (flutter_map `latLngToScreenPoint`). Cache projected points keyed by (zoom-bucket, feature version).
- Freehand: capture screen points → unproject → Douglas-Peucker in screen px at capture zoom → store.

## 4. Size scaling
- Style stores `widthAtRefZoom` (px at z=Zref, e.g. 15) in a **world-anchored** model: `renderWidthPx = widthAtRefZoom * 2^(zoom - Zref)`, clamped [minPx 1, maxPx 64] so it never vanishes/explodes (clamp flag visible in UI).
- Size button: slider/stepper in "screen px at current zoom" → converted to ref-zoom value on set. Long-press → presets (XS…XL, plus last used).
- Open question: add optional "screen-constant" mode toggle.

## 5. Tools & gestures
- Modes: Pan (default), Draw(tool), Measure(line|area), Select/Edit.
- Pointer routing: stylus = draw always; finger = draw only if tool active and single pointer; 2 fingers = pan/zoom always (cancel in-progress stroke). Palm rejection via `PointerDeviceKind`, contact size.
- Line/polygon: tap to add vertices, double-tap/“done” chip to finish; drag handles to edit; snap to own vertices.
- Circle: center drag → radius. Box: corner drag.
- Quick color row: 8 presets + custom; persisted recents.

## 6. Measure
- Line: geodesic length (Karney). Polygon: ellipsoidal area. Show per-segment + total.
- Label LOD rules (zoom/scale adaptive):
  - Segment label shown only if segment screen length ≥ label width + padding (≈ 48 px); otherwise merged into total label.
  - Total label always shown, anchored at midpoint / polygon centroid (pole of inaccessibility), keep-in-viewport clamping.
  - Unit auto-switch: <1000 m → m (round to 1 / 5 / 10 by scale), else km (2 dec.). Area: m² → ha → km². Unit setting metric/imperial.
  - Precision tied to map resolution: `metersPerPx = 156543.03*cos(lat)/2^z`; round value to ≥ ~metersPerPx*? (e.g. never display finer than ~10 px of ground). At z≤8 a 3 m feature’s label is suppressed (feature <4px) but a 10 km line stays labeled.
  - Label text size constant in screen px (not scaled with zoom), halo for contrast.
  - Collision culling via greedy priority (total > segment).
- Measure features are a layer-aware feature type, optionally persisted/hidden.

## 7. Layers
- `Layer{id,name,visible,locked,order}`; one `activeLayerId`.
- Panel: right drawer (hamburger top-right). Reorder, rename, add, delete, lock, opacity (v1.1).
- Rendering: one CustomPainter per layer inside RepaintBoundary; visible layers only.

## 8. Basemaps
- Registry `BaseMap{id,name,urlTemplate,attribution,maxZoom,minNativeZoom,requiresKey,region}`.
- OSM (provider with proper policy: self-hosted, MapTiler, Stadia…), Satellite (Esri World Imagery / MapTiler sat), Topo (OpenTopoMap / MapTiler Outdoor), Leaf-off aerial (TBD, e.g. PDOK luchtfoto winter WMTS — NL).
- Tile cache (flutter_map_tile_caching) for offline/perf; attribution overlay mandatory; User-Agent set.
- API keys via `--dart-define`/secure config, never committed.

## 9. Performance budget
- 60fps pan/zoom, 5k vertices total visible, <16ms paint.
- Spatial index (R-tree) per layer; viewport culling; screen-space simplification at low zoom; path caching; raster cache for static layers when idle.
- Profile on a mid-range Android tablet (e.g. Galaxy Tab A8-class).

## 10. Persistence
- Autosave debounced (500 ms) + on lifecycle pause. Schema versioned with migrations.
- Project = SQLite file; export GeoJSON v1.1.

## 11. Testing
- Unit: geodesy vs reference values, label LOD rules, size scaling, undo/redo.
- Golden: painter output per tool.
- Integration: gesture flows (draw, switch layer, measure).
- CI: GitHub Actions — analyze, test, build apk/aab.

## 12. Repo layout
```
/lib /test /integration_test /android /docs
```

## 13. Work breakdown
- P0: scaffold, CI, map + basemap switcher, attribution.
- P1: tool controller, painter, 5 tools, color/size UI, undo/redo.
- P2: layers model + panel.
- P3: measure + label LOD.
- P4: persistence, polish, perf, a11y.
- P5: Play Store internal track.

## 14. Open questions
See executive plan §7. Also: edit/select tool scope in MVP? Eraser? Text labels?
