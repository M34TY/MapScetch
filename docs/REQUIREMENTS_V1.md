# MapScetch 1.0: requirements

Reviewed against the original brief, the user's decisions, tablet feedback (phases 0-3) and the code. This file is the reference for 1.0; `PLAN_*.md` are the earlier plans.

Status: **T** = automated test, **D** = confirmed by the user on the Tab S9+, **O** = still needs a check on the tablet.

## In 1.0
| # | Requirement | Status |
|---|---|---|
| 1 | Tablet-first Android app (8.0+); also usable in portrait and on phones | T, O |
| 2 | OpenStreetMap is the default map | D |
| 3 | Map choice: aerial (winter photo, bare trees), LiDAR ground without trees, infrared, topographic. No key or payment needed | layers checked on the live servers, O |
| 4 | Tools: freehand, line, polygon, circle (true ground radius), box | D |
| 5 | Box can be rotated: follows the rotated map while drawing, and by a handle afterwards | T, O |
| 6 | Quick colors (8) and size; size is in map scale, so drawings grow and shrink with zoom | D |
| 7 | Long press on size opens presets | T layout, O |
| 8 | Measure distance and area; labels adapt precision to zoom, segments hide when too small, the total stays | T, D |
| 9 | Layers: add, rename, hide, lock, delete, **reorder**; hamburger top right | T, D (reorder O) |
| 10 | Select, move, **rotate, recolor, resize stroke**, delete; undo/redo | T, O |
| 11 | Erase whole drawing or part of it | T, D |
| 12 | Pen and hand are told apart; stylus-only is the default; palm ignored | T, D |
| 13 | **S Pen side button = temporary eraser** | T, O |
| 14 | Map pans, zooms and rotates; reset to north | D |
| 15 | Projects, autosave, recovery from a damaged database | T, O |
| 16 | Drawing works offline; map areas seen before stay visible, **also after the cache expires** | T, O |
| 17 | Locate me, scale bar, attribution, share screenshot, **GeoJSON export** | T export, O |
| 18 | Light, dark and sun theme, left-handed layout, large buttons, metric/imperial | T, O |
| 19 | Release: own icon, signed APK + AAB, privacy policy, licenses, store texts | built and signed; release APK starts and restarts on an Android 14 emulator; O on the tablet |

**Bold** = added or changed in this review.

## Changed by the review
| Was | Now | Why |
|---|---|---|
| Satellite needs a MapTiler key | Free national aerial photo for NL; worldwide satellite appears only in builds with a key | Free-only decision |
| OSM attribution behind an info button, default User-Agent | Always visible, app-named | OSM tile policy |
| Topographic postponed | In 1.0 | Was in the original brief |
| LiDAR missing | "Terrain without trees" | Chosen by the user, never built |
| Unfinished line lost when switching tool | Kept | Data loss |
| Expired cached tiles vanished offline | Kept | "Cached tiles offline" was only half true |
| Test builds signed with a new debug key each time | One release key | Updates failed to install without uninstalling |
| Location made GPS mandatory in the store | Optional | Excluded Wi-Fi tablets |
| Performance test screens in the app | Removed; pen test kept under Settings | Not for users |

## Not in 1.0
Text notes, vertex editing, GeoJSON import, downloadable offline areas (tile providers forbid it), cloud sync, iOS, Google Maps tiles (terms forbid use outside Google's SDK).
Known limits: undo history is cleared on restart; a stroke in progress is lost if the app is killed.
