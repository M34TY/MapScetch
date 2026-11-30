# MapScetch — Executive Plan (v0.2, after expert review)

Reviewed by: UX designer, system architect, product/licensing advisor, QA/performance engineer. Technical detail: `PLAN_TECHNICAL.md`.

## 1. Vision
Tablet-first Android app to **draw on top of real maps**. Functional field UI. Quick color + tool buttons. Vector drawing that stays attached to the map and scales with zoom. Measure real distances and areas.

## 2. MVP scope (cut after review)
| # | Feature | MVP | Later |
|---|---------|-----|-------|
| 1 | Basemaps | OSM, Satellite, NL aerial (PDOK, year picker) | Topo (v1.1), more regions |
| 2 | Tools | Line, Polygon, Circle, Box, Freehand + Measure (length + area) | Text notes, symbols |
| 3 | Color | Fixed palette (8) + recents | Custom picker |
| 4 | Size | Slider/stepper with live preview, presets sheet (visible button; long-press shortcut) | Per-layer screen-constant mode |
| 5 | Layers | Multiple layers, active chip in top bar, hamburger panel (right) with visibility/lock/rename | Reorder, opacity |
| 6 | Editing | Undo/redo, back-one-vertex, select + move + delete one feature, eraser = delete feature | Full vertex edit |
| 7 | Projects | List/new/rename/delete, autosave, crash-safe | Cloud sync |
| 8 | Field basics | Locate-me, north-up (rotation locked), scale bar, attribution, offline banner, share screenshot | Offline tile packs, GeoJSON export (v1.1) |
| 9 | Accessibility | 48dp targets, dark + high-contrast (sun) theme, left-hand mode, TalkBack labels | |

Offline: drawing works without network (tiles cached read-through within provider terms). Downloadable tile packs = later (likely paid Pro feature).

## 3. UX highlights (from review)
- Vertical tool strip on screen edge (left; mirrors in left-hand mode). Size + color on same edge. Undo/redo bottom-left.
- Always-visible **mode chip** (Pan / Draw / Measure). Stylus draws; finger pans by default ("Finger draws" setting).
- **Active-layer chip** in top bar (name, color, lock); warning if drawing on hidden/locked layer.
- Basemap picker = thumbnail sheet; unavailable regions greyed out.
- Measure labels ≥14sp, pill background; tap label → detail card (segments, copy, unit toggle).

## 4. Tech direction
- **Flutter** + `flutter_map`, Android first. Geometry stored as lat/lon; rendering via one cached transform (fast).
- Map access hidden behind an adapter so we can swap to **MapLibre** if the early perf test fails.
- **Phase 0 perf spike with go/no-go gate** before building features.
- Storage: SQLite (Drift), crash-safe, versioned.

## 5. Phases (re-estimated: ~14–18 weeks, 1 dev + your review)
| Phase | Outcome | Weeks |
|-------|---------|-------|
| 0 Spike & foundations | Perf go/no-go (5k–20k vertices on tablet), provider + aerial source confirmed, CI, basemap switch | 2 |
| 1 Drawing core | Tools, palette, size, undo/redo, stylus/palm rules | 3–4 |
| 2 Layers + editing | Layer panel, select/delete, eraser | 2–3 |
| 3 Measure | Geodesic length/area, labels | 2 |
| 4 Persistence + projects | Autosave, crash recovery, project list | 2 |
| 5 Polish + a11y + perf | Themes, left-hand, offline states, tuning | 2–3 |
| 6 Beta | Play closed test (new accounts need ~12 testers × 14 days — start early), fixes | 3 |

## 6. Costs & licensing
| Item | Recommendation |
|------|----------------|
| OSM/Satellite/Topo | **MapTiler** (one key, one attribution). Free tier for beta; paid ≈ $25–50/mo at launch (verify). |
| OSM public tile server | Dev only — forbidden for app-scale use. |
| NL aerial | **PDOK** — free, CC-BY, no key. |
| Google Maps | **Excluded.** ToS forbid using Google tiles in non-Google SDKs. |
| API keys | Restricted by package + SHA-1, or proxied. |
| Monetization (idea) | Free beta → one-time/subscription Pro for offline packs + export. |
Prices/ToS to be re-verified before commit.

## 7. Top risks
| Risk | Mitigation |
|------|-----------|
| Perf on mid-range tablet | Phase 0 gate; MapLibre fallback |
| Tile cost/ToS | MapTiler; budget decision; cache within ToS |
| "Treeless" imagery undefined | No official NL leaf-off layer found; PDOK year picker (+ optional infrared) |
| Stylus/palm conflicts | Stylus-first rules, mode chip, real-device tests |
| Data loss | Transactions, WAL, in-progress stroke journal, kill-tests |
| Play Store gating | Privacy policy, data-safety form, early closed test |
| Estimate | 14–18 wks, MVP cut above |

## 8. Decisions needed from you
1. **Treeless aerial**: you mean leaf-off/winter photos? Only NL (PDOK year picker) found; Flanders has true winter ortho. Which region(s)? Alternative: infrared or LiDAR canopy-free view.
2. **Provider budget**: OK with MapTiler (free beta, ~$25–50/mo later)?
3. **Size scaling**: stroke grows/shrinks with map (assumed). Plus optional screen-constant toggle later. OK?
4. **Rect/Box**: map-aligned box (default) OK? **Circle**: true ground circle (meters) OK?
5. **Offline in MVP**: drawing works offline, tile packs later. OK?
6. **Name + package id**: `MapScetch` / `com.m34ty.mapscetch` final?
7. **Rotation**: locked north-up in MVP. OK?

## 9. Success criteria (measurable)
- p90 raster <16ms, <1% jank, at 5k visible / 20k total vertices on reference tablet (Tab A8-class).
- Stylus ink latency p95 <50ms.
- Length error ≤0.01%, area ≤0.5% vs GeographicLib reference data.
- Memory PSS <300MB after 10-min session.
- Zero data loss on process kill (tested).
- Crash-free sessions >99% in beta.
