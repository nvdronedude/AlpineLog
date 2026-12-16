# AlpineTrack

**AlpineLog** is an offline-first Android ski and snowboard tracker.

## Source project

The Android Studio source project is kept in the `source-archive/` folder as four base64-encoded chunks of one compressed tar archive. The build workflow reassembles the archive automatically.

To download and extract the source locally:

```bash
git clone https://github.com/nvdronedude/AlpineTrack.git
cd AlpineTrack
cat source-archive/alpinelog-*.b64 | base64 --decode > AlpineLog-source.tar.xz
tar -xJf AlpineLog-source.tar.xz
```

Open the extracted `AlpineLog` folder in Android Studio. The source project is configured for Android 17 (API 37); use an Android Studio version that supports the Android 17 preview SDK to build it unchanged. The CI compatibility build uses stable API 36 because the app does not call API 37-only features. Android's migration guidance says apps can generally be tested on Android 17 without changing their compile or target SDK.

## APK builds

Every push to `main` and every manual workflow dispatch runs the Android build. The debug APK is published as the `AlpineTrack-debug-apk` workflow artifact for 30 days.

1. Open the **Actions** tab.
2. Select **Build Android APK**.
3. Open a successful run.
4. Download **AlpineTrack-debug-apk** under Artifacts.

The debug APK is suitable for personal installation. It is debug-signed, not a Play Store release.

## Build locally

The project uses JDK 17, Gradle 9.3.1, Android Gradle Plugin 9.1.1, Kotlin 2.2.10, and Android SDK Platform 37. Run:

```bash
gradle --no-daemon assembleDebug
```

The APK is at `app/build/outputs/apk/debug/app-debug.apk`.

## Important limitations

This initial implementation has not yet been field-validated on Android 16 or 17. Activity detection is heuristic; review and manually correct classifications when needed. Peak G is an estimate based on phone acceleration and phone placement. The avalanche shortcut is not a verified danger-level reading for the current coordinates; always consult the official local avalanche bulletin.