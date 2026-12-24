# MapScetch

Android app for drawing on real maps and measuring distances and areas. Made for tablet and pen (reference device: Galaxy Tab S9+).

- [Requirements 1.0](docs/REQUIREMENTS_V1.md)
- [Release guide](docs/RELEASE.md)
- [Privacy policy](docs/PRIVACY.md)
- [Technical plan and changelog](docs/PLAN_TECHNICAL.md)

```
flutter pub get
flutter test
flutter run
```
Optional worldwide satellite map: `--dart-define=MAPTILER_KEY=...`

UI screenshots from tests: `SHOTS=/tmp/shots FONTS=<flutter>/bin/cache/artifacts/material_fonts flutter test test/screen_test.dart`

Maps © OpenStreetMap contributors, OpenTopoMap (CC BY-SA), PDOK / Kadaster / Beeldmateriaal Nederland, AHN.
