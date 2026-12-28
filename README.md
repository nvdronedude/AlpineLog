# AlpineTrack

**[⬇️ Download the latest stable APK — no location sharing](https://github.com/nvdronedude/AlpineTrack/releases/download/latest-apk/app-debug.apk)**

[⬇️ Download the experimental APK — includes Friends and location sharing](https://github.com/nvdronedude/AlpineLog/releases/download/latest-experimental-apk/app-debug.apk)

[Stable releases and build history](https://github.com/nvdronedude/AlpineTrack/releases) · [Android build workflow](https://github.com/nvdronedude/AlpineLog/actions/workflows/android.yml)

AlpineTrack (app name: AlpineLog) is an offline-first Android ski and snowboard GPS tracker.

## Two app versions

- **Stable:** tracking, statistics, maps and weather features, without Friends or location sharing.
- **Experimental:** the same app with the Friends feature and opt-in current-location sharing.

The two APKs use different Android application IDs, so they can be installed side by side. Both are built from the same base source archive. Shared fixes are applied to both builds; the location-sharing patches are added only to the experimental copy. Future shared bug fixes should be made in the base preparation or `ci/apply-shared-fixes.py`, not in a separate experimental source branch.

## Features

- GPS recording through a location foreground service that continues while another app is in the foreground.
- Automatic ski/lift/wait classification, manual correction, ski-only and total statistics.
- Pan and pinch-zoom maps, OpenSnowMap piste overlays and locally cached map tiles.
- Nearby lift-line downloads within 30 km; Wi-Fi is used by default, with cellular use available through the setting.
- EAWS warning-region identification and the corresponding Avalanche.report danger level when a current, valid regional bulletin is available.
- Weather, wind and snow-depth indicators.
- Saved-track records, including track rename and delete actions.
- In the experimental version: QR-based friend adding and sharing of current locations.

## Install

Open the APK link above on your Android phone. Allow installation from your browser or file manager when Android prompts you.

These are personal-use debug builds, not Play Store releases. The experimental version is installed separately from the stable version. The builds are debug-signed; depending on the signing key available to the build, Android may require uninstalling an older copy before updating. Back up recordings before uninstalling, because tracks are stored locally on the device.

## Source and local build

The Android project is stored in `source-archive/` as 14 base64-encoded chunks of a compressed tar archive. The GitHub Actions workflow reconstructs the base project, copies it for each variant, and compiles both APKs.

To build the stable version locally:

```bash
git clone https://github.com/nvdronedude/AlpineLog.git
cd AlpineLog
cat source-archive/alpinelog-*.b64 | base64 --decode > AlpineLog-source.tar.xz
tar -xJf AlpineLog-source.tar.xz
bash ci/prepare-project.sh AlpineLog
python3 ci/apply-shared-fixes.py AlpineLog
gradle --no-daemon -p AlpineLog assembleDebug
```

The CI build uses JDK 17, Gradle 9.3.1 and Android SDK Platform 36. Minimum Android version is 8.0 (API 26).

## Data and safety

GPS tracks are saved locally on the phone. The experimental Friends feature shares a friend's current location only after the user enables sharing and accepts the friend connection; it is separate from the stable version. Map data is provided by OpenStreetMap contributors and OpenSnowMap. Map tiles are cached on the device.

Avalanche danger is a regional bulletin level, not a slope-specific assessment. It is hidden when current data is unavailable or expired. Always consult the official local bulletin and follow local warnings.

Weather and snow depth are modelled values. Activity detection and phone-sensor G-force are estimates and may need manual correction.

Interrupted recordings are checkpointed during tracking and recovered the next time the app opens. This protects the saved portion of a session after an unexpected shutdown, but cannot preserve a GPS fix that the phone never delivered. Background tracking still depends on Android's location permissions and device-specific battery management.
