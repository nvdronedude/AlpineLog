#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="${1:?Usage: prepare-project.sh <extracted-project-directory>}"
ROOT_BUILD="$PROJECT_DIR/build.gradle.kts"
APP_BUILD="$PROJECT_DIR/app/build.gradle.kts"
PROPERTIES="$PROJECT_DIR/gradle.properties"
MAIN_ACTIVITY="$PROJECT_DIR/app/src/main/java/com/alpinelog/skitracker/MainActivity.kt"
MAP_VIEW="$PROJECT_DIR/app/src/main/java/com/alpinelog/skitracker/OsmMapView.kt"
AVALANCHE="$PROJECT_DIR/app/src/main/java/com/alpinelog/skitracker/AvalancheRepository.kt"

for file in "$ROOT_BUILD" "$APP_BUILD" "$PROPERTIES" "$MAIN_ACTIVITY" "$MAP_VIEW" "$AVALANCHE"; do
  test -f "$file" || { echo "Missing expected project file: $file" >&2; exit 2; }
done

# AGP 9.x provides built-in Kotlin. Do not apply org.jetbrains.kotlin.android separately.
sed -i '/id("org.jetbrains.kotlin.android")/d' "$ROOT_BUILD" "$APP_BUILD"
sed -i '/kotlinOptions[[:space:]]*{/d' "$APP_BUILD"
sed -i '/^android\.builtInKotlin=false$/d' "$PROPERTIES"
sed -i '/^# Keep the Kotlin Android Gradle plugin path/d' "$PROPERTIES"

# Use the stable API 36 platform installed by the CI workflow.
sed -i 's/compileSdk = 37/compileSdk = 36/' "$APP_BUILD"
sed -i 's/versionCode = 1/versionCode = 2/' "$APP_BUILD"

# Fix old nested apply{} scope where "this" is a TextView rather than Activity Context.
sed -i 's|Toast.makeText(this, "$count lift lines saved for offline detection"|Toast.makeText(this@MainActivity, "$count lift lines saved for offline detection"|' "$MAIN_ACTIVITY"
sed -i 's|Toast.makeText(this, it.message ?: "Lift data unavailable"|Toast.makeText(this@MainActivity, it.message ?: "Lift data unavailable"|' "$MAIN_ACTIVITY"

# Print complete UI, map-cache, lift repository and tracking sections for the next implementation pass.
python3 - "$PROJECT_DIR" <<'PY'
from pathlib import Path
import sys
root=Path(sys.argv[1])
targets={
 "app/src/main/java/com/alpinelog/skitracker/MainActivity.kt":[
  "private fun toggleLocationPopup","private fun updateStatcardRegion","statcardRegionView",
  "private fun showMapOptions","private fun updateHeaderAndButtons","private fun buildStat",
  "private fun renderCurrent","private fun createCurrent","private fun createMapResetButton"],
 "app/src/main/java/com/alpinelog/skitracker/OsmMapView.kt":[
  "enum class Style","private fun drawBaseTiles","private fun fetchTile","private fun trimTileCache",
  "private fun drawLifts","fun setLocation","private fun filter"],
 "app/src/main/java/com/alpinelog/skitracker/LiftRepository.kt":["class LiftRepository","fun load","fun all","30.0","30_000"],
 "app/src/main/java/com/alpinelog/skitracker/TrackingService.kt":["override fun onStartCommand","private fun stopAndSave","override fun onDestroy"],
}
for rel, needles in targets.items():
 p=root/rel
 if not p.exists(): continue
 lines=p.read_text().splitlines()
 chosen=set()
 for needle in needles:
  hits=[i for i,line in enumerate(lines) if needle.lower() in line.lower()]
  for i in hits:
   chosen.update(range(max(0,i-8),min(len(lines),i+38)))
 print("\\n--- IMPLEMENTATION CONTEXT:",rel,"---")
 last=-2
 for i in sorted(chosen):
  if i>last+1: print("...")
  print(f"{i+1}: {lines[i]}")
  last=i
PY

# Emit focused source context in the Actions log so platform-specific behaviour can be audited.
python3 - "$PROJECT_DIR" <<'PY'
from pathlib import Path
import sys
root=Path(sys.argv[1])
targets=[
 ("app/src/main/java/com/alpinelog/skitracker/MainActivity.kt",
  ["crossButton","PopupWindow","popup","weather","Weather","statCard","statcard","regionName","region","lift","liftLine","layer","snow","emoji","emoji","TextView"]),
 ("app/src/main/java/com/alpinelog/skitracker/OsmMapView.kt",
  ["lift","Lift","tile","cache","drawPistes","terrain","hillshade","zoom","onTouchEvent"]),
 ("app/src/main/java/com/alpinelog/skitracker/TrackingService.kt",
  ["startForeground","PARTIAL_WAKE_LOCK","WakeLock","requestLocationUpdates","foregroundServiceType","onStartCommand","onTaskRemoved"]),
 ("app/src/main/AndroidManifest.xml",
  ["FOREGROUND_SERVICE","WAKE_LOCK","ACCESS_BACKGROUND_LOCATION","TrackingService","foregroundServiceType"]),
 ("app/build.gradle.kts", ["android {","defaultConfig","signingConfigs","buildTypes","applicationId","versionCode"]),
]
for rel, terms in targets:
 p=root/rel
 if not p.exists(): continue
 lines=p.read_text().splitlines()
 chosen=set()
 for i,line in enumerate(lines):
  if any(t.lower() in line.lower() for t in terms):
   chosen.update(range(max(0,i-2),min(len(lines),i+4)))
 print("\n--- SOURCE AUDIT:",rel,"---")
 last=-2
 for i in sorted(chosen):
  if i>last+1: print("...")
  print(f"{i+1}: {lines[i]}")
  last=i
PY

# Apply small integration and accessibility corrections to the packed source.
python3 - "$MAIN_ACTIVITY" "$MAP_VIEW" "$AVALANCHE" <<'PY'
from pathlib import Path
import sys

main_path, map_path, avalanche_path = map(Path, sys.argv[1:])

def replace_once(path, old, new, description):
    content = path.read_text()
    if old not in content:
        if new in content:
            return
        raise SystemExit(f"Could not apply expected patch: {description}")
    path.write_text(content.replace(old, new, 1))

replace_once(
    map_path,
    """            if (e1 == null || !hasCenter) return false
            val c = worldPixel(centerLat, centerLon, zoom)
            val updated = pixelCoordinate(c.first - distanceX, c.second - distanceY, zoom)""",
    """            if (e1 == null || !hasCenter || scaleDetector.isInProgress) return false
            val c = worldPixel(centerLat, centerLon, zoom)
            // Move the geographic centre opposite to the finger drag, so the map
            // content follows the user's finger as expected.
            val updated = pixelCoordinate(c.first + distanceX, c.second + distanceY, zoom)""",
    "map drag direction",
)
replace_once(
    map_path,
    """        val attribution = if (drawPistes) "© OpenStreetMap · OpenSnowMap" else "© OpenStreetMap contributors"
        canvas.drawText(attribution, width - dp(if (drawPistes) 184f else 152f), height - dp(7f), textPaint)""",
    """        val attribution = if (drawPistes) "© OpenStreetMap contributors · OpenSnowMap (CC BY-SA)" else "© OpenStreetMap contributors"
        canvas.drawText(attribution, width - dp(if (drawPistes) 252f else 152f), height - dp(7f), textPaint)""",
    "map data attribution",
)
replace_once(
    main_path,
    """        if (Build.VERSION.SDK_INT >= 29) {
            window.setDecorFitsSystemWindows(false)
            window.isNavigationBarContrastEnforced = false
        }""",
    """        if (Build.VERSION.SDK_INT >= 30) {
            window.setDecorFitsSystemWindows(false)
            window.isNavigationBarContrastEnforced = false
        }""",
    "edge-to-edge platform gate",
)
replace_once(
    main_path,
    """        if (Build.VERSION.SDK_INT >= 35) {
            root.setOnApplyWindowInsetsListener""",
    """        if (Build.VERSION.SDK_INT >= 30) {
            root.setOnApplyWindowInsetsListener""",
    "window inset listener API gate",
)
replace_once(
    main_path,
    """        if (Build.VERSION.SDK_INT >= 35) root.requestApplyInsets()""",
    """        if (Build.VERSION.SDK_INT >= 30) root.requestApplyInsets()""",
    "request window insets API gate",
)
replace_once(
    main_path,
    """        crossButton = text("+", 38f, Color.WHITE, true).apply {""",
    """        crossButton = text("+", 38f, RED, true).apply {""",
    "plus button foreground",
)
replace_once(
    main_path,
    """            background = rounded(RED, 50)
            elevation = dp(6).toFloat()""",
    """            background = rounded(Color.WHITE, 50)
            elevation = dp(6).toFloat()""",
    "white plus button background",
)
replace_once(
    avalanche_path,
    """import java.time.OffsetDateTime
""",
    """import java.time.OffsetDateTime
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
""",
    "daily bulletin date imports",
)
replace_once(
    avalanche_path,
    """        return null
    }

    private fun bulletinCode(regionId: String): String {""",
    """        // Fall back to the current-day regional page if the legacy CAAML feed is stale.
        return loadSimpleDanger(bulletinCode(regionId))
    }

    private fun loadSimpleDanger(regionCode: String): Pair<Int, Long>? {
        val today = LocalDate.now()
        val date = today.format(DateTimeFormatter.ISO_LOCAL_DATE)
        val url = "https://avalanche.report/simple/$date/${regionCode}_en.html"
        return try {
            val html = fetchText(url, 10_000, 18_000)
            val visibleText = html
                .replace(Regex("(?is)<script[^>]*>.*?</script>"), " ")
                .replace(Regex("(?is)<style[^>]*>.*?</style>"), " ")
                .replace(Regex("<[^>]+>"), " ")
                .replace("&nbsp;", " ")
                .replace("&mdash;", "—")
                .replace("&ndash;", "–")
                .replace("&amp;", "&")
            val levels = Regex("Danger\\\\s+Level\\\\s*([1-5])", RegexOption.IGNORE_CASE)
                .findAll(visibleText)
                .mapNotNull { it.groupValues.getOrNull(1)?.toIntOrNull() }
                .toList()
            val level = levels.maxOrNull() ?: return null
            val validUntil = today.plusDays(1).atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()
            if (validUntil <= System.currentTimeMillis()) null else level to validUntil
        } catch (_: Exception) { null }
    }

    private fun bulletinCode(regionId: String): String {""",
    "current-day simple bulletin fallback",
)
replace_once(
    avalanche_path,
    """            val id = props.optString("id", props.optString("regionID", ""))
            if (id.isBlank()) continue""",
    """            val id = listOf(
                props.optString("id"),
                props.optString("regionID"),
                props.optString("region_id"),
                props.optString("regionId"),
                feature.optString("id")
            ).firstOrNull { it.isNotBlank() } ?: continue""",
    "EAWS GeoJSON region ID fields",
)
replace_once(
    avalanche_path,
    """    private fun bulletinCode(regionId: String): String {
        val parts = regionId.split('-')
        return when {
            parts.size >= 3 && parts[0] == "IT" -> parts.take(3).joinToString("-")
            parts.size >= 2 && parts[0] == "AT" -> parts.take(2).joinToString("-")
            parts.size >= 2 && parts[0] == "IT" -> parts.take(2).joinToString("-")
            else -> parts.firstOrNull() ?: regionId
        }
    }""",
    """    private fun bulletinCode(regionId: String): String {
        val parts = regionId.split('-')
        return when {
            parts.firstOrNull() == "AT" -> parts.take(2).joinToString("-")
            parts.firstOrNull() == "IT" && parts.getOrNull(1) == "32" -> parts.take(3).joinToString("-")
            parts.firstOrNull() == "IT" && parts.getOrNull(1) == "25" && parts.getOrNull(2) == "SO" -> parts.take(4).joinToString("-")
            parts.firstOrNull() == "IT" -> parts.take(2).joinToString("-")
            parts.take(3) == listOf("ES", "CT", "L") -> parts.take(3).joinToString("-")
            parts.firstOrNull() == "ES" -> parts.take(2).joinToString("-")
            parts.take(2) == listOf("DE", "BY") -> parts.take(2).joinToString("-")
            parts.firstOrNull() == "PL" && parts.getOrNull(1) == "12" -> parts.take(2).joinToString("-")
            else -> parts.firstOrNull() ?: regionId
        }
    }""",
    "country-specific CAAML bulletin IDs",
)


# User-requested interface and offline-map refinements.
replace_once(main_path,
    """        crossButton = text("+", 38f, RED, true).apply {""",
    """        crossButton = text("+", 38f, Color.WHITE, true).apply {""",
    "GPS button white cross")
replace_once(main_path,
    """            background = rounded(Color.WHITE, 50)
            elevation = dp(6).toFloat()
            setOnClickListener { toggleLocationPopup() }""",
    """            background = rounded(RED, 50)
            elevation = dp(6).toFloat()
            setOnClickListener { toggleLocationPopup() }""",
    "GPS button red background")
replace_once(main_path,
    """        val params = FrameLayout.LayoutParams(dp(272), -2, Gravity.BOTTOM or Gravity.END)
        params.setMargins(0, 0, dp(18), dp(145) + systemBottomInsetPx)""",
    """        // Place the coordinate card beside the GPS button instead of at the bottom.
        val params = FrameLayout.LayoutParams(dp(272), -2, Gravity.TOP or Gravity.END)
        params.setMargins(0, dp(166) + systemTopInsetPx, dp(76), 0)""",
    "location popup position")
replace_once(main_path,
    """            contentDescription = "Avalanche warning region"
        }
        val regionParams = FrameLayout.LayoutParams(-1, dp(38), Gravity.TOP)
        regionParams.setMargins(dp(16), dp(84), dp(16), 0)""",
    """            contentDescription = "Avalanche warning region"
            setTextColor(BLACK)
            setOnClickListener { setTextColor(if (currentTextColor == RED) BLACK else RED) }
        }
        val regionParams = FrameLayout.LayoutParams(-1, dp(40), Gravity.TOP)
        regionParams.setMargins(dp(20), dp(94), dp(20), 0)""",
    "statcard region spacing and tap colour")
replace_once(main_path,
    """        val weatherIcon = weather?.let { WeatherRepository.conditionIcon(it.weatherCode) } ?: "☁"
        val wind = weather?.let { "\${it.windKmh.toInt()}" } ?: "—"
        val danger = regionSnapshot?.dangerLevel?.toString() ?: "—"
        val snow = weather?.snowDepthCm?.let { "\${it.toInt()}cm" } ?: "—"
        weatherView?.text = "$weatherIcon $temperature     ≋ $wind     ⛰ $danger     ↕ $snow" """.rstrip(),
    """        val weatherIcon = weather?.let {
            when (it.weatherCode) {
                0 -> "☀︎"
                1, 2 -> "◐"
                3 -> "☁︎"
                45, 48 -> "≋"
                in 51..67, in 80..82 -> "☂︎"
                in 71..77, in 85..86 -> "❄︎"
                in 95..99 -> "ϟ"
                else -> "☁︎"
            }
        } ?: "☁︎"
        val wind = weather?.let { "\${it.windKmh.toInt()}" } ?: "—"
        val danger = regionSnapshot?.dangerLevel?.toString() ?: "—"
        val snow = weather?.snowDepthCm?.let { "\${it.toInt()}cm" } ?: "—"
        weatherView?.text = "$weatherIcon $temperature     ≋ $wind     ⛰ $danger     ↕ $snow" """.rstrip(),
    "monochrome weather glyphs")

replace_once(map_path,
    """        MONO("High contrast", "◩", 0.0f, 0.96f, 1.12f)
    }""",
    """        MONO("High contrast", "◩", 0.0f, 0.96f, 1.12f),
        TERRAIN("Terrain relief", "△", 0.0f, 1.0f, 1.0f)
    }""",
    "terrain map style")
replace_once(map_path,
    """            val key = "base/\${tile.z}/\${tile.x}/\${tile.y}"
            val bitmap = getCachedTile(key)""",
    """            val key = "base/\${style.name}/\${tile.z}/\${tile.x}/\${tile.y}"
            val bitmap = getCachedTile(key)""",
    "style-specific tile cache key")
replace_once(map_path,
    """    private fun baseTileUrl(tile: VisibleTile) = "https://tile.openstreetmap.org/\${tile.z}/\${tile.x}/\${tile.y}.png" """.rstrip(),
    """    private fun baseTileUrl(tile: VisibleTile): String =
        if (style == Style.TERRAIN) "https://tile.opentopomap.org/\${tile.z}/\${tile.x}/\${tile.y}.png"
        else "https://tile.openstreetmap.org/\${tile.z}/\${tile.x}/\${tile.y}.png" """.rstrip(),
    "terrain tile URL")
replace_once(map_path,
    """        val attribution = if (drawPistes) "© OpenStreetMap · OpenSnowMap" else "© OpenStreetMap contributors"
        canvas.drawText(attribution, width - dp(if (drawPistes) 184f else 152f), height - dp(7f), textPaint)""",
    """        val attribution = when {
            style == Style.TERRAIN -> "© OpenTopoMap (CC-BY-SA)"
            drawPistes -> "© OpenStreetMap contributors · OpenSnowMap (CC BY-SA)"
            else -> "© OpenStreetMap contributors"
        }
        canvas.drawText(attribution, width - dp(if (style == Style.TERRAIN) 178f else if (drawPistes) 252f else 152f), height - dp(7f), textPaint)""",
    "terrain map attribution")
replace_once(map_path,
    """    private var location: Pair<Double, Double>? = null
    private var liftLines: List<LiftLine> = emptyList()""",
    """    private var location: Pair<Double, Double>? = null
    private var lastCachePruneAt = 0L
    private var lastCachePruneLocation: Pair<Double, Double>? = null
    private var liftLines: List<LiftLine> = emptyList()""",
    "cache pruning state")
replace_once(map_path,
    """        location = lat to lon
        if (!drawTrack) {""",
    """        location = lat to lon
        val lastPruned = lastCachePruneLocation
        if (lastPruned == null || Geo.distance(lastPruned.first, lastPruned.second, lat, lon) >= 1_000.0 ||
            System.currentTimeMillis() - lastCachePruneAt > 10L * 60L * 1000L) {
            lastCachePruneLocation = lat to lon
            lastCachePruneAt = System.currentTimeMillis()
            executor.execute { pruneTilesOutsideGpsRange(lat, lon) }
        }
        if (!drawTrack) {""",
    "trigger 30km tile cache pruning")
replace_once(map_path,
    """    private fun tileFile(key: String) = File(tileDir, key.replace('/', '_') + ".png")
    private fun metaFile(key: String) = File(tileDir, key.replace('/', '_') + ".meta")

    private fun requestTile(key: String, url: String) {""",
    """    private fun tileFile(key: String) = File(tileDir, key.replace('/', '_') + ".png")
    private fun metaFile(key: String) = File(tileDir, key.replace('/', '_') + ".meta")

    private fun pruneTilesOutsideGpsRange(gpsLat: Double, gpsLon: Double) {
        try {
            val files = tileDir.listFiles()?.filter { it.extension == "png" } ?: return
            val tilePattern = Regex("_(\\\\d+)_(\\\\d+)_(\\\\d+)\\\\.png$")
            for (file in files) {
                val match = tilePattern.find(file.name) ?: continue
                val z = match.groupValues[1].toIntOrNull() ?: continue
                val x = match.groupValues[2].toIntOrNull() ?: continue
                val y = match.groupValues[3].toIntOrNull() ?: continue
                val n = 1 shl z
                val lon = x.toDouble() / n * 360.0 - 180.0
                val mercator = Math.PI * (1.0 - 2.0 * (y + 0.5) / n)
                val lat = Math.toDegrees(atan(sinh(mercator)))
                if (Geo.distance(gpsLat, gpsLon, lat, lon) > 30_000.0) {
                    file.delete()
                    File(tileDir, file.nameWithoutExtension + ".meta").delete()
                }
            }
        } catch (_: Exception) { }
    }

    private fun requestTile(key: String, url: String) {""",
    "30km local tile cache pruning")

print("Applied AGP 9, API 36, map interaction, insets, accessibility and EAWS bulletin fixes.")
PY

echo "Android source preparation complete."
