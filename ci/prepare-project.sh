#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="${1:?Usage: prepare-project.sh <extracted-project-directory>}"
ROOT_BUILD="$PROJECT_DIR/build.gradle.kts"
APP_BUILD="$PROJECT_DIR/app/build.gradle.kts"
PROPERTIES="$PROJECT_DIR/gradle.properties"

for file in "$ROOT_BUILD" "$APP_BUILD" "$PROPERTIES"; do
  test -f "$file" || { echo "Missing expected project file: $file" >&2; exit 2; }
done

# AGP 9.x provides built-in Kotlin. Do not apply org.jetbrains.kotlin.android separately.
sed -i '/id("org.jetbrains.kotlin.android")/d' "$ROOT_BUILD" "$APP_BUILD"

# The old android.kotlinOptions DSL is not used with AGP's built-in Kotlin.
sed -i '/kotlinOptions[[:space:]]*{/d' "$APP_BUILD"

# Re-enable AGP 9.x built-in Kotlin (the original project had explicitly opted out).
sed -i '/^android\.builtInKotlin=false$/d' "$PROPERTIES"
sed -i '/^# Keep the Kotlin Android Gradle plugin path/d' "$PROPERTIES"

echo "Applied AGP 9 built-in Kotlin migration."
