# MapScetch — Executive Plan (DRAFT v0.1)

## 1. Vision
Tablet-first Android app to **draw on top of real maps**. Functional, fast, field-use UI. Quick color + tool buttons. Vector drawing that stays attached to the map and scales with zoom. Measure real distances and areas.

## 2. Core features (MVP)
| # | Feature | Notes |
|---|---------|-------|
| 1 | Map base layers | OSM (default), Satellite, Treeless/leaf-off aerial, Topographic. One button to switch. |
| 2 | Drawing tools | Circle, Line, Box, Polygon, Freehand. Quick color swatches. |
| 3 | Size control | On-screen size button. Stroke scales with map zoom. Long-press → presets. |
| 4 | Measure tool | Sits next to Line. Real length + area. Labels stay readable at every zoom (smart label rules, see tech plan). |
| 5 | Multiple draw layers | Hamburger (top-right) → side panel: pick active layer, toggle visibility. |
| 6 | Persistence | Projects saved on device. Auto-save. |

## 3. Out of scope for MVP (later)
Cloud sync, collaboration, iOS release, export to PDF/GeoJSON/KML (GeoJSON export likely early v1.1), offline tile packs, text/symbol stamps.

## 4. Platform & tech direction
- **Android first**, tablet-optimized (landscape, stylus + finger). Phone works, not primary.
- **Flutter** (Dart) — one codebase, iOS possible later at low cost.
- Drawings stored as **geographic vectors** (lat/lon), so they never blur and always stay on the right place.

## 5. Phases & milestones
| Phase | Outcome | Rough size |
|-------|---------|-----------|
| 0 Foundations | Project skeleton, CI, map shows, base-layer switch | 1 wk |
| 1 Drawing core | Tools, colors, size scaling, undo/redo | 2–3 wk |
| 2 Layers | Multi-layer panel, visibility, active layer | 1–2 wk |
| 3 Measure | Length/area + zoom-adaptive labels | 1–2 wk |
| 4 Persistence + polish | Save/load, tablet polish, perf, accessibility | 2 wk |
| 5 Beta | Play Store internal/closed test, bug fixing | 2 wk |

Estimates assume 1 developer (Claude) + you reviewing. To be confirmed after review.

## 6. Key risks
| Risk | Impact | Mitigation |
|------|--------|-----------|
| **Map tile licensing / cost** (OSM public tiles forbid app-scale use; satellite imagery is paid/licensed) | Could block release or add running cost | Pick a tile provider early; keys behind config; budget decision needed |
| "Treeless aerial" source unclear | Feature may be region-limited | Confirm meaning + target region (assumed: leaf-off/winter imagery, e.g. NL PDOK) |
| Drawing performance with many vectors on tablet | Laggy = unusable in field | Perf budget + simplification + spatial culling, test on mid-range tablet |
| Stylus/finger/palm conflicts with map gestures | Frustrating UX | Explicit draw vs pan modes, palm rejection, tested on real devices |
| Measure accuracy at world scale | Wrong numbers lose trust | Geodesic math, tested vs known references |

## 7. Decisions needed from you
1. Tile provider/budget OK? (Free tiers vs paid key.)
2. What exactly is "treeless aerial", and which region?
3. "Size scales with zoom": stroke **grows/shrinks with the map** (like real ink on the map) — assumed. Correct?
4. App name final? Package id (e.g. `com.m34ty.mapscetch`)?
5. Offline use needed in MVP?

## 8. Success criteria (MVP)
- 60 fps pan/zoom with 5k vertices on mid-range tablet.
- Draw any of 5 shapes in ≤2 taps from tool select.
- Measurements within 0.5% of reference.
- Zero data loss on app kill (autosave).
