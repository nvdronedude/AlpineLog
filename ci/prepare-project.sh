#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="${1:?Usage: prepare-project.sh <extracted-project-directory>}"
ROOT_BUILD="$PROJECT_DIR/build.gradle.kts"
APP_BUILD="$PROJECT_DIR/app/build.gradle.kts"
PROPERTIES="$PROJECT_DIR/gradle.properties"
MAIN_ACTIVITY="$PROJECT_DIR/app/src/main/java/com/alpinelog/skitracker/MainActivity.kt"

for file in "$ROOT_BUILD" "$APP_BUILD" "$PROPERTIES" "$MAIN_ACTIVITY"; do
  test -f "$file" || { echo "Missing expected project file: $file" >&2; exit 2; }
done

# AGP 9.x provides built-in Kotlin. Do not apply org.jetbrains.kotlin.android separately.
sed -i '/id("org.jetbrains.kotlin.android")/d' "$ROOT_BUILD" "$APP_BUILD"

# The old android.kotlinOptions DSL is not used with AGP's built-in Kotlin.
sed -i '/kotlinOptions[[:space:]]*{/d' "$APP_BUILD"

# Re-enable AGP 9.x built-in Kotlin (the original project had explicitly opted out).
sed -i '/^android\.builtInKotlin=false$/d' "$PROPERTIES"
sed -i '/^# Keep the Kotlin Android Gradle plugin path/d' "$PROPERTIES"

# The nested apply{} scope makes "this" a TextView, not the Activity Context.
sed -i 's|Toast.makeText(this, "$count lift lines saved for offline detection"|Toast.makeText(this@MainActivity, "$count lift lines saved for offline detection"|' "$MAIN_ACTIVITY"
sed -i 's|Toast.makeText(this, it.message ?: "Lift data unavailable"|Toast.makeText(this@MainActivity, it.message ?: "Lift data unavailable"|' "$MAIN_ACTIVITY"

echo "Applied AGP 9 built-in Kotlin migration and Activity-context fixes."
