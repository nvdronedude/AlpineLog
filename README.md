# AlpineTrack

**AlpineLog** is an offline-first Android ski and snowboard tracker.

## Source project

The complete Android Studio project is stored in [AlpineLog-source.tar.xz](./AlpineLog-source.tar.xz). Download and extract it, then open the extracted `AlpineLog` folder in Android Studio.

The source includes GPS recording with a foreground location service, skiing/lift/waiting/manual activity classification, compact local track storage, session statistics, OpenStreetMap-based map tiles and lift overlays, and cached weather display.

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

This is an initial implementation and has not yet been field-validated on Android 16 or 17. Activity detection is heuristic; review and manually correct classifications when needed. Peak G is an estimate based on phone acceleration and phone placement. The avalanche shortcut opens the European bulletin map and must not be used as a substitute for official local avalanche forecasts.