# MapScetch — Technical Plan (v0.2, after expert review)

## 1. Stack
- Flutter stable, Dart 3, Android minSdk 26, target = current Play requirement (≥35; re-check). Edge-to-edge + large-screen compliant.
- Map: `flutter_map` + `latlong2`, behind `MapAdapter` interface (swap path: MapLibre).
- State: Riverpod for app state. **High-frequency state (camera, in-progress stroke) via `ValueNotifier`/`Listenable` into painter `repaint:`**, not provider rebuilds.
- DB: **Drift** (SQLite). Isar rejected (unmaintained).
- Geodesy: pure-Dart package `geo/`, **Karney** (GeographicLib algorithms) for length + polygon area on WGS84. No Vincenty, no Chamberlain–Duquette.
- Tile cache: `flutter_map_tile_caching` — verify license/ToS; cap disk (default 500MB) + memory.
- Crash reporting: Sentry or Crashlytics (decide Phase 0).

## 2. Architecture
```
presentation/  map_screen, tool_strip, mode_chip, layer_panel, size_sheet, basemap_sheet, projects
application/   controllers: tool, input, history, layers, measure, camera
domain/        Feature(sealed: Line, Polygon, Circle, Box, Freehand, Measure), Layer, Style, Project
data/          drift db, repos, basemap registry
render/        OverlayPainter, path cache, R-tree, LOD simplification, label placement
geo/           pure Dart: projection, Karney, simplification, validation (own package + tests)
```
Commands (merge-keyed, e.g. freehand/drag coalesce into one) for undo/redo. Depth capped. Decision: undo stack persists in DB (cheap) — fall back to memory-only if time-boxed.

## 3. Geometry spec
- Storage: WGS84 lat/lon. Latitude clamped ±85.0511°; longitudes unwrapped; antimeridian-crossing shapes split for rendering only.
- **Circle** = center + radius (m); rendered as polygon sampled by Karney direct problem (N adaptive, ≥64). True ground circle.
- **Box** = rotatable rectangle: store 4 corners explicitly (center+size+angle on edit; no 2-corner assumption). Long edges densified when measured/rendered geodesically (edge model: **geodesic edges for measurement; stored vertices straight in Mercator** — declare in UI "map box").
- Polygon validation: reject <3 vertices; flag self-intersection (measure area warn); winding normalized; area absolute value; polygons > hemisphere unsupported.
- Freehand: DP simplification ~0.5px at ref zoom at capture (permanent), discard strokes <3px or <80ms.

## 4. Rendering (key change from v0.1)
- Precompute each feature's points in **world-pixel space at reference zoom** (Mercator, z=Zref) once; cache `ui.Path` per feature keyed by feature version.
- Per frame: single `canvas.translate/scale` from camera; stroke width = `w_ref / scale` × zoom model. **No per-vertex reproject per frame; no zoom-bucket cache.**
- R-tree per layer on world-pixel bbox for viewport culling + hit-testing. LOD: simplified path per level (Visvalingam/DP) cached.
- One `RepaintBoundary` per layer; rasterize static layers to `ui.Picture` during gestures. Live stroke on its own preview layer (separate from committed).
- Input latency budget p95 <50ms ink; use coalesced pointer events; evaluate Android low-latency/predicted input in Phase 1.

## 5. Size scaling
- `renderWidthPx = widthRef * 2^(zoom − Zref)`, clamp [1, 1024] px (64 was too low: a 4px line hit max after 4 zoom levels). Clamp badge shown on size button when active. At clamps stroke looks screen-constant — documented.
- Size button: live dot preview; sheet with slider + presets (XS–XL); long-press = shortcut to sheet. Cursor ring preview for stylus hover.
- Later: screen-constant mode per layer.

## 5b. Map rotation (now in MVP)
- Camera has bearing. Overlay uses same transform incl. rotation. Labels/handles stay upright (counter-rotate). Compass button resets north. Hit-testing in world space. Add rotation to perf + test matrix. Two-finger twist rotates; draw mode locks rotation while stroke active.

## 6. Input & gestures
- Modes: Pan, Draw(tool), Measure(line|area), Select. Mode chip always visible.
- **Draw-input setting** `DrawInput { stylusOnly, stylusAndFinger, fingerOnly }`, persisted, quick toggle in toolbar. Default: `stylusOnly` (always; switch via the top-right input button).
- Classification by `PointerEvent.kind`: `stylus` (S Pen tip), `invertedStylus` (S Pen eraser end/button-eraser), `touch`, `mouse`. Fallback native channel reading `MotionEvent.getToolType()` (TOOL_TYPE_STYLUS/ERASER/FINGER/PALM) if Flutter kind is unreliable on Samsung — verify on a real Galaxy Tab S + S Pen in Phase 0.
- `stylusOnly`: touch never draws/edits; touch = pan, pinch-zoom, rotate only. Tool taps on UI still work with finger. Hover shows brush ring (S Pen hover supported via `PointerHoverEvent`).
- S Pen side button (`kPrimaryStylusButton`): configurable — default = temporary eraser/select; secondary action = undo. Pressure (`pressure`) optional: width modulation for freehand (setting, default off).
- Samsung Air Actions (S Pen Remote SDK): out of MVP, post-MVP option; Bluetooth remote clicks could map to undo/next tool.
- Mixed-input case (`stylusAndFinger`): palm rule below applies; finger-down while stylus in range ignored.
- 2-finger = pan/zoom/rotate always, cancels live stroke.
- Palm rule: ignore touches while stylus hovering or ≤300ms after pen-up; honor Android `TOOL_TYPE_PALM`/`ACTION_CANCEL`. Do **not** rely on `PointerEvent.size`.
- Gesture arena arbitration with flutter_map: custom `Listener` layer above map; disable map interactions when drawing; test on devices.
- Polygon/line: tap vertices; "Done" + "Back vertex" chips; stylus double-tap = undo.
- Stylus button → eraser (later).

## 7. Measure
- Length (Karney inverse), area (Karney polygon). Per-segment + total.
- MVP label rules (simple): total label always shown at midpoint/centroid (clamped in viewport); segment label shown only if segment screen length ≥ label width + 16px. Labels ≥14sp, pill bg + halo, constant screen size.
- Units: auto m/km, m²/ha/km²; metric/imperial setting. Precision: value rounded to ≥ ~2px ground resolution: `res = 40075016.686 * cos(lat) / (tileSize * 2^z)` (tileSize from provider config, 256 or 512). Features < ~4px on screen: segment label suppressed; total label of a 10 km line always shown.
- Tap label → detail card (segments, copy, unit toggle).
- Later: greedy collision engine.

## 8. Layers
`Layer{id, name, visible, locked, order}`; `activeLayerId`. Active chip in top bar; warning on hidden/locked active layer; hamburger (top-right) opens right drawer. Delete layer → confirm + undo toast.

## 9. Basemaps
- Registry `BaseMap{id,name,urlTemplate,attribution,tileSize,maxZoom,maxNativeZoom,requiresKey,regionBounds,type(xyz|wmts)}`.
- MapTiler: OSM/streets, Satellite (Topo v1.1). PDOK infrared (CIR) WMTS + AHN LiDAR canopy-free hillshade/DTM (NL, confirm exact layers Phase 0); year picker + capture-date metadata. Tiles: MapTiler/Stadia free tier, non-commercial. Region-limited layers greyed outside bounds.
- Keys restricted (package+SHA-1) or proxied; supplied via `--dart-define`; never committed. Attribution overlay always visible & tappable (+ in screenshots).
- Tile error UX: offline banner, 429/403 handling, missing-key state; drawing continues.
- Google Maps: excluded (ToS).

## 10. Persistence & data safety
Drift tables: `project`, `layer(order_idx)`, `feature(id, layer_id, type, geom_blob, style_json, z, version, bbox_minx/miny/maxx/maxy, updated_at)`, `meta(schema_version)`, optional `history`.
- WAL; each command = one transaction; autosave dirty features only (debounce 500ms + on pause). In-progress stroke journaled. Corruption fallback + backup copy. Persist camera, active layer, tool.
- Migration tests with fixtures per schema version.

## 11. Performance gates (Phase 0 spike, then CI nightly)
- **Primary device: Samsung Galaxy Tab S9+** (Snapdragon 8 Gen 2, 12.4" 2800x1752 AMOLED, 120Hz, 12GB, S Pen in box). Target 120Hz where achievable (p90 raster <8ms), 60Hz hard floor. **Floor device: Galaxy Tab A8-class** (p90 <16ms) for lower-end support. Android 14/One UI 6+; S Pen hover/button/pressure tested here in Phase 0.
- Fixtures: 1k/5k/20k vertices, zoom 5–20, 3 layers. `flutter drive --profile` timeline; p90 raster <16ms, <1% jank; p95 frame <12ms spike target.
- Stylus latency p95 <50ms; PSS <300MB after 10-min pan; flat trend.
- **Go/no-go**: fail → static-layer raster cache; still fail → MapLibre adapter.

## 12. Testing
- Unit: geodesy vs GeographicLib/GeodTest data (length ≤0.01%, area ≤0.5%); known areas (1° cell, polar cap, antimeridian polygon); label LOD as pure functions; size model; command merge.
- Property/fuzz: no NaN, area ≥0, serialization round-trip, DP keeps endpoints.
- Persistence: kill-process (`adb shell am kill`), rollback, migration.
- Gesture: scripted PointerEvent streams (stylus, inverted stylus, touch, palm, 2-finger cancel, handoff) for each DrawInput mode; assert touch never draws in stylusOnly. Manual device test on Galaxy Tab + S Pen.
- Tile: fake server with errors/delays/429.
- Goldens: pinned fonts, single CI platform, loose tolerance.
- CI (GitHub Actions): analyze, unit, golden, emulator integration, build aab; nightly perf; dependency/license check.
- Edge checklist: ±180°, poles, tiny/huge shapes, self-intersect, over-zoom, orientation change/split-screen, process death, low disk, 50k features, locale decimals.

## 13. Play Store checklist
AAB, target API, 64-bit, privacy policy URL, data-safety form (location, network), content rating, closed test (≥12 testers/14 days for new personal accounts — start by Phase 5), pre-launch report, ANR/crash targets.

## 14. Work breakdown
- P0: scaffold, CI, MapAdapter, basemap switch, perf spike + go/no-go, provider/aerial confirmed.
- P1: input controller, tools, palette, size, undo/redo, render pipeline.
- P2: layers + panel, select/delete/eraser.
- P3: `geo/` + measure + labels.
- P4: Drift persistence, projects, crash recovery.
- P5: themes, left-hand, a11y, offline states, scale bar, locate-me, screenshot share, tuning.
- P6: beta.

## 15. Open items
See executive plan §8. Also: crash reporter choice, code license, trademark/Play-name check.

## 16. Changelog after on-device testing (Phase 1–3)
- **Precision (important):** Skia uses float32. Paths in world px (~8M at z15) lose >1px precision and break when zoomed in (vanishing/missing line parts). Fix: each feature stores a *local* path relative to its own origin (`refOrigin`, double); per-frame translate is computed in doubles. Hit-test uses `localPath.contains(p - origin)`.
- Cull rect uses `camera.size` (rotated bounding box), not widget size.
- Stroke clamp [1, 1024] px.
- **Street-level focus:** initial zoom 18, tile layer `maxZoom` 22 (overzoom). Label precision targets ~half a screen pixel of ground (e.g. 0.2 m steps at z18).
- **Eraser:** two tools — erase whole drawing, and erase part (cuts polylines inside a disc; closed shapes become open pieces; live apply, one undo step per stroke).
- **Measure (Phase 3):** `MeasureFeature` (line/area) lives in layers. Geodesic length = Vincenty (WGS84, haversine fallback) — replaces Karney from §1; area = planar-excess with local Gaussian radius (negligible error ≤100 km). Tested vs Vincenty paper value, GeographicLib 1°×1° cell. Labels: screen-space pills ≥14sp, total always, segments only if long enough, greedy collision, tap → detail card with copy. Imperial units: not yet.

## 17. Phase 4 — persistence (done)
- `sqlite3` package (FFI, no codegen) instead of Drift: hand-written schema v1 (`project`, `layer`, `feature`, `kv`), `PRAGMA user_version` migrations, WAL, foreign keys with cascade.
- Autosave: debounced 500 ms + on app pause/inactive; incremental (identity diff of immutable features; z-order rewritten only if order changed); one transaction per save; rollback + full rewrite on error; status icon (saved / saving / FAILED).
- Camera saved (1 s debounce) and restored per project; tool prefs (color, size, input mode) and basemap persisted.
- Corrupt DB: `quick_check` on open; bad file moved to `*.corrupt-<ts>` and a fresh DB created (user is told).
- Projects: list / new / rename / delete (confirm) / open; last project reopens on launch.
- Not done: undo history is not persisted (cleared on load); in-progress stroke journal (a stroke is lost if the process dies mid-stroke; finished shapes are safe within ≤500 ms).

## 18. Phase 5 — polish (done so far)
- Settings screen + persistence (`settings_v1`): theme (system/light/dark/**sun** = max-contrast light), units (metric/imperial everywhere: labels, detail card), left-handed layout, large buttons (52 px / 34 px swatches).
- A11y: semantic labels on colour swatches, selected swatch also shown by a check mark (not colour only), tooltips on all buttons.
- Offline banner: ≥3 tile errors in 8 s → "Map tiles not loading"; clears 12 s after the last error. Drawing works regardless.
- Locate-me: toggle; blue dot + accuracy circle; stream only while on (battery); permissions handled with messages.
- Share screenshot: captures map + drawings + labels (not the toolbar), forces the full attribution text into the image, shares PNG via system share sheet.
- Manifest: INTERNET (was missing from the main manifest → release builds would show no tiles), network state, fine/coarse location. minSdk 26.
- Not done: TalkBack pass on a real device, layer reorder, restyle after drawing, GeoJSON export, Play Store checklist items.

## 19. Version 1.0 (supersedes earlier sections where they differ)
- Scope and status per requirement: `REQUIREMENTS_V1.md`. Release steps: `RELEASE.md`.
- `Feature.transformed(map, style)` is the one copy primitive; move, rotate and restyle build on it, each a single undo step.
- Rotate handle: geometry in `rotateHandle()`, shared by the widget that draws it and the input layer that hit-tests it.
- Pen side button or eraser tip: `_strokeTool` overrides the tool for one stroke.
- Circle ring uses the Vincenty direct solution, so it matches the stored radius.
- Offline tiles: `OfflineTileClient` answers 304 for conditional requests when the network fails, so flutter_map shows expired cached tiles.
- `MapAdapter`, perf spike and `lib/spike` removed (the go decision was made in phase 0).
