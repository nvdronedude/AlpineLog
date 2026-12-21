# AlpineTrack

**[⬇️ Download the latest AlpineTrack Android APK](https://github.com/nvdronedude/AlpineTrack/releases/download/latest-apk/app-debug.apk)**\n\n[⬇️ Download the latest experimental APK](https://github.com/nvdronedude/AlpineTrack/releases/download/latest-experimental-apk/app-debug.apk) · [Experimental build workflow](https://github.com/nvdronedude/AlpineTrack/actions/workflows/android-experimental.yml)

[All builds and release notes](https://github.com/nvdronedude/AlpineTrack/releases) · [Build workflow](https://github.com/nvdronedude/AlpineTrack/actions/workflows/android.yml)

AlpineTrack (app name: AlpineLog) is an offline-first Android ski and snowboard GPS tracker.

## Features

- GPS recording through a location foreground service that continues while another app is in the foreground.
- Automatic ski/lift/wait classification, manual correction, ski-only and total statistics.
- Pan and pinch-zoom maps, with a single return-to-GPS/map control.
- OpenSnowMap piste overlays on the home screen and map tiles cached locally.
- Automatic download of lift lines within 30 km of the GPS position when Wi-Fi is available. There is no separate lift-download toggle.
- EAWS warning-region identification and the corresponding Avalanche.report danger level when a current, valid regional bulletin is available.
- Weather, wind and snow-depth indicators.
- Long-press a saved track in Records to delete it.

## Install

Open the APK link at the top of this page on your Android phone. Allow installation from your browser or file manager when Android prompts you.

This is a personal-use debug build, not a Play Store release. This is a private repository, so GitHub requires an account with access to download the APK.

The first link is the stable build and is updated after each successful main-branch Actions build. The experimental link is updated after each successful build from the friends-experimental branch; it is published separately and does not replace the stable APK. Numbered builds and release notes remain available under [Releases](https://github.com/nvdronedude/AlpineTrack/releases).

## Source and local build

The Android Studio source project is stored in `source-archive/` as 14 base64-encoded chunks of a compressed tar archive. The Actions workflow reassembles the archive before compiling it.

```bash
git clone https://github.com/nvdronedude/AlpineTrack.git
cd AlpineTrack
cat source-archive/alpinelog-*.b64 | base64 --decode > AlpineLog-source.tar.xz
tar -xJf AlpineLog-source.tar.xz
bash ci/prepare-project.sh AlpineLog
gradle --no-daemon -p AlpineLog assembleDebug
```

The CI build uses JDK 17, Gradle 9.3.1 and Android SDK Platform 36. Minimum Android version is 8.0 (API 26).

## Data and safety

Map data is provided by OpenStreetMap contributors and OpenSnowMap. Map tiles are loaded for the visible area and cached on the device. Cellular map-tile loading remains an optional Appearance setting; automatic lift downloads are Wi-Fi only.

Avalanche danger is a regional bulletin level, not a slope-specific assessment. It is hidden when current data is unavailable or expired. Always consult the official local bulletin and follow local warnings.

Weather and snow depth are modelled values. Activity detection and phone-sensor G-force are estimates and may need manual correction.

Background tracking has the required location foreground service and ongoing notification. It has not yet been verified on a physical phone; device-specific battery management can still affect GPS continuity.

**Update note:** the current workflow produces debug-signed APKs without a persistent signing key. Android may therefore require uninstalling an older build before installing a newer one. Back up any recordings before uninstalling; the app currently stores tracks locally.
