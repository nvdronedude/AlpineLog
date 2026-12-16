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
bash ci/prepare-project.sh AlpineLog
```

Open the extracted `AlpineLog` folder in Android Studio after applying the compatibility script. The script migrates the project to AGP 9 built-in Kotlin by removing the old external Kotlin Android plugin and obsolete Kotlin DSL option.

## APK builds

Every push to `main` and every manual workflow dispatch runs the Android build. Every successful build is also published as a persistent prerelease asset under **Releases**. Open the repository's [Releases page](https://github.com/nvdronedude/AlpineTrack/releases) and download `app-debug.apk` from the newest `AlpineTrack debug build`.

The `AlpineTrack-debug-apk` Actions artifact remains available for 30 days as a secondary download.

1. Open the **Actions** tab.
2. Select **Build Android APK**.
3. Open a successful run.
4. Download **AlpineTrack-debug-apk** under Artifacts.

The debug APK is suitable for personal installation. It is debug-signed, not a Play Store release.

## Build locally

The project uses JDK 17, Gradle 9.3.1, Android Gradle Plugin 9.1.1 and Android SDK Platform 36 for the reproducible CI build. After extracting the source and running the compatibility script above, run:

```bash
gradle --no-daemon assembleDebug
```

The APK is at `app/build/outputs/apk/debug/app-debug.apk`.

## Important limitations

This initial implementation has not yet been field-validated on Android 16 or 17. Activity detection is heuristic; review and manually correct classifications when needed. Peak G is an estimate based on phone acceleration and phone placement. The avalanche shortcut is not a verified danger-level reading for the current coordinates; always consult the official local avalanche bulletin.