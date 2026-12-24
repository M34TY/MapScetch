# Releasing MapScetch

## Signing key
One key signs every release. Lose it and installed copies cannot be updated (on Google Play an upload key can be reset). It is **never** committed.

GitHub → Settings → Secrets and variables → Actions:
| Secret | Value |
|---|---|
| `ANDROID_KEYSTORE_B64` | the keystore file, base64 |
| `ANDROID_KEYSTORE_PASSWORD` | its password (alias is `mapscetch`) |
| `MAPTILER_KEY` | optional: adds the worldwide satellite map |

Local build: put the keystore in `android/` and create `android/key.properties` with `storeFile`, `storePassword`, `keyAlias`, `keyPassword`. Then `flutter build apk --release` and `flutter build appbundle --release`.

CI builds APK + AAB on every push (artifact `mapscetch-release`). Without the secrets they are unsigned and cannot be installed.

Certificate SHA-256 of the release key (check with `apksigner verify --print-certs`):
`290e19c06166c74c3c216c1640469e7f92ea887216fd599eca9e4ba687fe4803`

## Each release
1. Raise `version:` in `pubspec.yaml` (`1.0.1+2`; the number after + must always go up) and `kAppVersion`.
2. Check on the tablet: every map loads, draw/erase/measure, kill and reopen, install over the previous version.
3. Tag `v1.0.1`.

## Google Play, first time
1. Play Console account (one-time fee, identity check). New personal accounts must run a closed test before production; the Console shows the current tester count and duration.
2. Create the app `com.m34ty.mapscetch`, keep Play App Signing on, upload the AAB.
3. Texts and answers: `store/LISTING.md`. Graphics: `store/`. Add screenshots from the tablet.
4. Privacy policy URL: `docs/PRIVACY.md` on GitHub.

## Map providers
OpenStreetMap and OpenTopoMap are donated servers for light use: fine for personal use and a small test group, no bulk download, access can be withdrawn. Before a wide or commercial launch, move the default map to a paid provider in `lib/map/basemap.dart`.
