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
    '''        val weatherIcon = weather?.let { WeatherRepository.conditionIcon(it.weatherCode) } ?: "☁"''',
    '''        val weatherIcon = weather?.let {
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
        } ?: "☁︎"''',
    "monochrome weather glyphs")

replace_once(map_path,
    """        MONO("High contrast", "◩", 0.0f, 0.96f, 1.12f)
    }""",
    """        MONO("High contrast", "◩", 0.0f, 0.96f, 1.12f),
        TERRAIN("Terrain relief", "△", 0.0f, 1.0f, 1.0f)
    }""",
    "terrain map style")
replace_once(map_path,
    """            val key = "base/${tile.z}/${tile.x}/${tile.y}"
            val bitmap = getCachedTile(key)""",
    """            val key = "base/${style.name}/${tile.z}/${tile.x}/${tile.y}"
            val bitmap = getCachedTile(key)""",
    "style-specific tile cache key")
replace_once(map_path,
    """    private fun baseTileUrl(tile: VisibleTile) = "https://tile.openstreetmap.org/${tile.z}/${tile.x}/${tile.y}.png" """.rstrip(),
    """    private fun baseTileUrl(tile: VisibleTile): String =
        if (style == Style.TERRAIN) "https://tile.opentopomap.org/${tile.z}/${tile.x}/${tile.y}.png"
        else "https://tile.openstreetmap.org/${tile.z}/${tile.x}/${tile.y}.png" """.rstrip(),
    "terrain tile URL")
replace_once(map_path,
    """        val attribution = if (drawPistes) "© OpenStreetMap contributors · OpenSnowMap (CC BY-SA)" else "© OpenStreetMap contributors"
        canvas.drawText(attribution, width - dp(if (drawPistes) 252f else 152f), height - dp(7f), textPaint)""",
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


# Apply the requested stat-card, map navigation and launcher branding refinements.
python3 - "$PROJECT_DIR" <<'PY'
from pathlib import Path
import re, sys

root = Path(sys.argv[1])
main_path = root / "app/src/main/java/com/alpinelog/skitracker/MainActivity.kt"
map_path = root / "app/src/main/java/com/alpinelog/skitracker/OsmMapView.kt"
manifest_path = root / "app/src/main/AndroidManifest.xml"

def replace_once(path, old, new, description):
    content = path.read_text()
    if old not in content:
        if new in content:
            return
        raise SystemExit(f"Could not apply expected patch: {description}")
    path.write_text(content.replace(old, new, 1))

# Remove only the unusable highest zoom. OpenTopoMap's useful maximum is 17.
map_text = map_path.read_text()
map_text = map_text.replace("coerceIn(9, 18)", "coerceIn(9, 17)")
map_text = map_text.replace("coerceIn(9,18)", "coerceIn(9,17)")
map_text = map_text.replace("coerceAtMost(18)", "coerceAtMost(17)")
if "coerceIn(9, 18)" in map_text or "coerceAtMost(18)" in map_text:
    raise SystemExit("Could not lower the maximum map zoom")
map_path.write_text(map_text)

# Terrain becomes the initial style, while existing user-selected styles remain intact.
replace_once(map_path,
    "private var style = Style.SOFT",
    "private var style = Style.TERRAIN",
    "default map style")
main_text = main_path.read_text()
style_start = main_text.find("private fun savedMapStyle")
if style_start < 0:
    raise SystemExit("Could not find savedMapStyle()")
style_end = main_text.find("\n    }", style_start)
if style_end < 0:
    raise SystemExit("Could not locate end of savedMapStyle()")
style_block = main_text[style_start:style_end]
updated_style_block = style_block.replace("OsmMapView.Style.SOFT", "OsmMapView.Style.TERRAIN")
updated_style_block = updated_style_block.replace('"SOFT"', '"TERRAIN"')
if updated_style_block == style_block:
    raise SystemExit("Could not identify savedMapStyle() default")
main_path.write_text(main_text[:style_start] + updated_style_block + main_text[style_end:])

# Keep the stat-card title comfortably below the date header.
replace_once(main_path,
    "val regionParams = FrameLayout.LayoutParams(-1, dp(40), Gravity.TOP)\n        regionParams.setMargins(dp(20), dp(94), dp(20), 0)",
    "val regionParams = FrameLayout.LayoutParams(-1, dp(44), Gravity.TOP)\n        regionParams.setMargins(dp(20), dp(116), dp(20), 0)",
    "stat-card region spacing")
replace_once(main_path,
    "createMapResetButton(map, topMarginDp = 142)",
    "createMapResetButton(map, topMarginDp = 166)",
    "stat-card map alignment button position")
replace_once(main_path,
    'setTop("reset_map_btn", if (page == Page.HOME) 234 else 142)',
    'setTop("reset_map_btn", if (page == Page.HOME) 234 else 166)',
    "stat-card map alignment button inset position")
replace_once(main_path,
    'setTop("statcard_region", 84)',
    'setTop("statcard_region", 108)',
    "stat-card region inset position")

# A long press on the stat-card map toggles a clean screenshot view.
replace_once(main_path,
    "private var statcardRegionTrackId: String? = null",
    "private var statcardRegionTrackId: String? = null\n    private var statcardScreenshotMode = false",
    "stat-card screenshot mode state")
replace_once(map_path,
    "private var viewChangedListener: ((Boolean) -> Unit)? = null",
    "private var viewChangedListener: ((Boolean) -> Unit)? = null\n    private var longPressListener: (() -> Unit)? = null",
    "map long-press callback state")
replace_once(map_path,
    "fun setOnViewChangedListener(listener: ((Boolean) -> Unit)?) { viewChangedListener = listener }",
    "fun setOnViewChangedListener(listener: ((Boolean) -> Unit)?) { viewChangedListener = listener }\n    fun setOnLongPressListener(listener: (() -> Unit)?) { longPressListener = listener }",
    "map long-press callback setter")
replace_once(map_path,
    """        override fun onDoubleTap(e: MotionEvent): Boolean {
            zoomAround((zoom + 1).coerceAtMost(17), e.x, e.y)
            return true
        }""",
    """        override fun onLongPress(e: MotionEvent) {
            longPressListener?.invoke()
        }
        override fun onDoubleTap(e: MotionEvent): Boolean {
            zoomAround((zoom + 1).coerceAtMost(17), e.x, e.y)
            return true
        }""",
    "map long-press gesture handler")

replace_once(main_path,
    """            showTrack(currentTrack?.points ?: emptyList(), tracking)
        }""",
    """            showTrack(currentTrack?.points ?: emptyList(), tracking)
            statcardScreenshotMode = false
            setOnLongPressListener {
                statcardScreenshotMode = !statcardScreenshotMode
                val visibility = if (statcardScreenshotMode) View.GONE else View.VISIBLE
                root.findViewWithTag<View>("track_header")?.visibility = visibility
                root.findViewWithTag<View>("statcard_card")?.visibility = visibility
                root.findViewWithTag<View>("reset_map_btn")?.visibility =
                    if (statcardScreenshotMode || !isViewChanged()) View.GONE else View.VISIBLE
            }
            post { offsetTrackViewUp(62f * resources.displayMetrics.density) }
        }""",
    "stat-card map screenshot toggle and vertical framing")
replace_once(map_path,
    """    fun resetView() {
        centerLat = defaultLat; centerLon = defaultLon; zoom = defaultZoom
        followLocation = !drawTrack
        setViewChanged(false)
        invalidate()
    }""",
    """    fun resetView() {
        centerLat = defaultLat; centerLon = defaultLon; zoom = defaultZoom
        followLocation = !drawTrack
        setViewChanged(false)
        invalidate()
    }

    // Shift the map camera south so the recorded route sits higher in the
    // unobstructed area above the statistics card.
    fun offsetTrackViewUp(pixels: Float) {
        if (!drawTrack || !hasCenter || !pixels.isFinite()) return
        val center = worldPixel(centerLat, centerLon, zoom)
        val shifted = pixelCoordinate(center.first, center.second + pixels, zoom)
        centerLat = shifted.first
        centerLon = shifted.second
        defaultLat = centerLat
        defaultLon = centerLon
        invalidate()
    }""",
    "stat-card track framing offset")
replace_once(main_path,
    "map.setOnViewChangedListener { changed -> reset.visibility = if (changed) View.VISIBLE else View.GONE }",
    "map.setOnViewChangedListener { changed -> reset.visibility = if (changed && !(page == Page.CURRENT && statcardScreenshotMode)) View.VISIBLE else View.GONE }",
    "keep alignment indicator hidden in screenshot mode")

# Use a recognisable map/settings glyph and round the map-style dialog.
replace_once(main_path,
    'val layers = text("▤", 29f, BLACK, true)',
    'val layers = text("⚙", 27f, BLACK, true)',
    "map settings icon")
replace_once(main_path,
    "dialog?.show()\n    }\n\n    private fun showTrackMap",
    "dialog?.show()\n        dialog?.window?.setBackgroundDrawable(rounded(Color.WHITE, 24))\n    }\n\n    private fun showTrackMap",
    "rounded map settings popup")

# Android launcher icon only: charcoal tile, white mountain range, red location pin.
app = root / "app/src/main"
drawable = app / "res/drawable"
mipmap = app / "res/mipmap-anydpi-v26"
values = app / "res/values"
drawable.mkdir(parents=True, exist_ok=True)
mipmap.mkdir(parents=True, exist_ok=True)
values.mkdir(parents=True, exist_ok=True)

(drawable / "ic_launcher_foreground.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp" android:height="108dp"
    android:viewportWidth="108" android:viewportHeight="108">
    <path android:fillColor="#FFFFFFFF"
        android:pathData="M10,82 L37,45 L49,60 L65,34 L98,82 L84,82 L65,54 L49,72 L37,61 L23,82 Z" />
    <path android:fillColor="#FFE32636"
        android:pathData="M79,18 C68,18 60,26 60,37 C60,52 79,70 79,70 C79,70 98,52 98,37 C98,26 90,18 79,18 Z" />
    <path android:fillColor="#FF171717"
        android:pathData="M79,28 C74,28 70,32 70,37 C70,42 74,46 79,46 C84,46 88,42 88,37 C88,32 84,28 79,28 Z" />
</vector>
""")
(values / "ic_launcher_background.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<resources><color name="ic_launcher_background">#171717</color></resources>
""")
(mipmap / "ic_launcher.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
</adaptive-icon>
""")
(mipmap / "ic_launcher_round.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
</adaptive-icon>
""")

# Keep the launcher artwork out of the in-app screens.
manifest = manifest_path.read_text()
app_tag = re.search(r"<application\b[^>]*>", manifest)
if not app_tag:
    raise SystemExit("Could not locate AndroidManifest application element")
opening = app_tag.group(0)
if "android:icon=" not in opening:
    opening = opening[:-1] + ' android:icon="@mipmap/ic_launcher">'
if "android:roundIcon=" not in opening:
    opening = opening[:-1] + ' android:roundIcon="@mipmap/ic_launcher_round">'
manifest = manifest[:app_tag.start()] + opening + manifest[app_tag.end():]
manifest_path.write_text(manifest)

print("Applied map zoom, terrain default, stat-card screenshot mode, map settings and launcher icon.")
PY

echo "Android source preparation complete."

# Add native AlpineLog track import/export, GPX export, corrected home location state and refreshed icons.
python3 - "$PROJECT_DIR" <<'PY'
from pathlib import Path
import sys
root=Path(sys.argv[1])
main_path=root/"app/src/main/java/com/alpinelog/skitracker/MainActivity.kt"
store_path=root/"app/src/main/java/com/alpinelog/skitracker/TrackStore.kt"
res=root/"app/src/main/res"

def replace_once(path,old,new,desc):
    s=path.read_text()
    if old not in s:
        if new in s: return
        raise SystemExit("Could not apply expected patch: "+desc)
    path.write_text(s.replace(old,new,1))

replace_once(store_path,
'''    fun get(id: String): SavedTrack? = readTrack(File(dir, "$id.ski"))

    /** Deletes only a completed local track; active .part recordings are never removed here. */''',
'''    fun get(id: String): SavedTrack? = readTrack(File(dir, "$id.ski"))

    /** Returns the original compressed AlpineLog file for an exact native-format backup. */
    @Synchronized fun nativeBytes(id: String): ByteArray? {
        if (!id.matches(Regex("track_[0-9]{10,}$"))) return null
        val file = File(dir, "$id.ski")
        return if (file.isFile) try { file.readBytes() } catch (_: Exception) { null } else null
    }

    /** Imports only a valid, non-empty native AlpineLog track; existing tracks are never replaced. */
    @Synchronized fun importNative(input: InputStream): SavedTrack? {
        var timestamp = System.currentTimeMillis()
        var id = "track_$timestamp"
        while (File(dir, "$id.ski").exists() || File(dir, "$id.import").exists()) {
            timestamp++
            id = "track_$timestamp"
        }
        val staging = File(dir, "$id.import")
        val target = File(dir, "$id.ski")
        return try {
            FileOutputStream(staging).use { output -> input.copyTo(output, 16 * 1024); output.fd.sync() }
            val parsed = readTrack(staging) ?: run { staging.delete(); return null }
            if (parsed.points.isEmpty()) { staging.delete(); return null }
            if (!staging.renameTo(target)) {
                staging.copyTo(target, overwrite = false)
                staging.delete()
            }
            SavedTrack(id, parsed.startTimeMs, parsed.endTimeMs, parsed.pointCount, parsed.stats, parsed.points)
        } catch (_: Exception) {
            staging.delete()
            target.delete()
            null
        }
    }

    /** Deletes only a completed local track; active .part recordings are never removed here. */''',
"TrackStore native import/export")

replace_once(main_path,"import java.util.Locale",
"import android.provider.MediaStore\nimport java.time.Instant\nimport java.util.Locale","MediaStore and GPX timestamp imports")
replace_once(main_path,"private var statcardScreenshotMode = false",
"private var statcardScreenshotMode = false\n    private var pendingExportBytes: ByteArray? = null\n    private val requestImportTrack = 3401\n    private val requestExportDocument = 3402","track transfer request state")

replace_once(main_path,
'''        currentLat = prefs.getLong("last_lat", 0L).takeIf { it != 0L }?.let { java.lang.Double.longBitsToDouble(it) }
        currentLon = prefs.getLong("last_lon", 0L).takeIf { it != 0L }?.let { java.lang.Double.longBitsToDouble(it) }
        currentAlt = prefs.getLong("last_alt", 0L).takeIf { it != 0L }?.let { java.lang.Double.longBitsToDouble(it) }''',
'''        if (tracking) {
            // While recording, the service's latest fix is the authoritative position.
            currentLat = prefs.getLong("last_lat", 0L).takeIf { it != 0L }?.let { java.lang.Double.longBitsToDouble(it) }
            currentLon = prefs.getLong("last_lon", 0L).takeIf { it != 0L }?.let { java.lang.Double.longBitsToDouble(it) }
            currentAlt = prefs.getLong("last_alt", 0L).takeIf { it != 0L }?.let { java.lang.Double.longBitsToDouble(it) }
        } else if (wasTracking) {
            // A stopped track's endpoint is historical, not the device's current location.
            currentLat = null
            currentLon = null
            currentAlt = null
        }''',
"home position no longer falls back to completed track endpoint")

replace_once(main_path,
'''        section.addView(text("Tracks", 22f, BLACK, true), LinearLayout.LayoutParams(0, -2, 1f))
        section.addView(text("\${tracks.size} saved", 13f, MUTED, false))
        content.addView(section)''',
'''        section.addView(text("Tracks", 22f, BLACK, true), LinearLayout.LayoutParams(0, -2, 1f))
        section.addView(text("\${tracks.size} saved", 13f, MUTED, false).apply {
            setPadding(0, 0, dp(10), 0)
        })
        val importButton = text("+", 28f, RED, true).apply {
            gravity = Gravity.CENTER
            contentDescription = "Import AlpineLog track"
            background = rounded(0xFFF7E5E5.toInt(), 50)
            setOnClickListener { importNativeTrack() }
        }
        section.addView(importButton, LinearLayout.LayoutParams(dp(42), dp(42)))
        content.addView(section)''',
"Records import button")

replace_once(main_path,"confirmDeleteTrack(track)\n                        true",
"showTrackActions(track)\n                        true","track long-press action menu")
replace_once(main_path,
'contentDescription = "\${trackDate(track.startTimeMs)}. Long press to delete this track."',
'contentDescription = "\${trackDate(track.startTimeMs)}. Long press for export and delete options."',
"track long-press accessibility text")
replace_once(main_path,
'content.addView(text("Long press a track to delete it. Tracks are stored locally on this phone.", 13f, MUTED, false)',
'content.addView(text("Long press a track to export it or delete it. Use + to import an AlpineLog track.", 13f, MUTED, false)',
"Records help text")

replace_once(main_path,
'''        val layers = text("▤", 29f, BLACK, true).apply {
            tag = "layers_btn"
            gravity = Gravity.CENTER
            contentDescription = "Map layers and appearance"
            background = rounded(Color.WHITE, 50)
            elevation = dp(4).toFloat()
            setOnClickListener { showMapOptions() }
        }''',
'''        val layers = ImageView(this).apply {
            tag = "layers_btn"
            setImageResource(R.drawable.ic_layers)
            contentDescription = "Map layers and appearance"
            setPadding(dp(12), dp(12), dp(12), dp(12))
            background = rounded(Color.WHITE, 50)
            elevation = dp(4).toFloat()
            setOnClickListener { showMapOptions() }
        }''',
"map layers icon view")

replace_once(main_path,"    private fun confirmDeleteTrack(track: SavedTrack) {",
'''    private fun showTrackActions(track: SavedTrack) {
        val actions = arrayOf("Export AlpineLog track (.ski)", "Export GPX (.gpx)", "Delete track")
        val dialog = AlertDialog.Builder(this)
            .setTitle(trackDate(track.startTimeMs))
            .setItems(actions) { _, which ->
                when (which) {
                    0 -> exportNativeTrack(track)
                    1 -> exportGpxTrack(track)
                    2 -> confirmDeleteTrack(track)
                }
            }
            .setNegativeButton("Cancel", null)
            .create()
        dialog.show()
        dialog.window?.setBackgroundDrawable(rounded(Color.WHITE, 24))
    }

    private fun exportNativeTrack(track: SavedTrack) {
        val bytes = store.nativeBytes(track.id)
        if (bytes == null) {
            Toast.makeText(this, "Could not read this track", Toast.LENGTH_SHORT).show()
            return
        }
        saveTrackExport(exportFileName(track, "ski"), "application/octet-stream", bytes)
    }

    private fun exportGpxTrack(track: SavedTrack) {
        if (track.points.isEmpty()) {
            Toast.makeText(this, "This track contains no GPS points", Toast.LENGTH_SHORT).show()
            return
        }
        val gpx = StringBuilder()
        gpx.append("<?xml version=\\"1.0\\" encoding=\\"UTF-8\\"?>\\n")
        gpx.append("<gpx version=\\"1.1\\" creator=\\"AlpineLog\\" xmlns=\\"http://www.topografix.com/GPX/1/1\\">\\n")
        gpx.append("  <trk><name>AlpineLog - ").append(xmlEscape(trackDate(track.startTimeMs))).append("</name><trkseg>\\n")
        track.points.forEach { point ->
            gpx.append("    <trkpt lat=\\"").append(point.latitude).append("\\" lon=\\"").append(point.longitude).append("\\">")
            gpx.append("<ele>").append(point.altitude).append("</ele>")
            gpx.append("<time>").append(Instant.ofEpochMilli(point.timeMs).toString()).append("</time>")
            gpx.append("</trkpt>\\n")
        }
        gpx.append("  </trkseg></trk>\\n</gpx>\\n")
        saveTrackExport(exportFileName(track, "gpx"), "application/gpx+xml", gpx.toString().toByteArray(Charsets.UTF_8))
    }

    private fun exportFileName(track: SavedTrack, extension: String): String {
        val date = trackDate(track.startTimeMs).replace(Regex("[^A-Za-z0-9_-]+"), "_").trim('_')
        return "AlpineLog_\${date.ifBlank { track.startTimeMs.toString() }}.$extension"
    }

    private fun xmlEscape(value: String): String = value
        .replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
        .replace("\\"", "&quot;").replace("'", "&apos;")

    private fun saveTrackExport(fileName: String, mimeType: String, bytes: ByteArray) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                    put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                    put(MediaStore.MediaColumns.RELATIVE_PATH, android.os.Environment.DIRECTORY_DOWNLOADS)
                }
                val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                    ?: throw IllegalStateException("Could not create file in Downloads")
                contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                    ?: throw IllegalStateException("Could not open exported file")
                Toast.makeText(this, "Saved to Downloads/$fileName", Toast.LENGTH_LONG).show()
            } else {
                pendingExportBytes = bytes
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = mimeType
                    putExtra(Intent.EXTRA_TITLE, fileName)
                }
                startActivityForResult(intent, requestExportDocument)
            }
        } catch (e: Exception) {
            pendingExportBytes = null
            Toast.makeText(this, "Export failed: \${e.message ?: "storage unavailable"}", Toast.LENGTH_LONG).show()
        }
    }

    private fun importNativeTrack() {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/octet-stream", "application/x-alpinelog-track"))
        }
        startActivityForResult(intent, requestImportTrack)
    }

    @Deprecated("Deprecated in Android API")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (resultCode != RESULT_OK || data?.data == null) {
            if (requestCode == requestExportDocument) pendingExportBytes = null
            return
        }
        val uri = data.data!!
        when (requestCode) {
            requestImportTrack -> {
                val imported = try {
                    contentResolver.openInputStream(uri)?.use { store.importNative(it) }
                } catch (_: Exception) { null }
                if (imported != null) {
                    allTracks = store.list()
                    currentTrack = allTracks.firstOrNull()
                    renderScreen()
                    Toast.makeText(this, "Track imported", Toast.LENGTH_SHORT).show()
                } else {
                    Toast.makeText(this, "This is not a valid AlpineLog track", Toast.LENGTH_LONG).show()
                }
            }
            requestExportDocument -> {
                val bytes = pendingExportBytes
                pendingExportBytes = null
                if (bytes != null) {
                    try {
                        contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                            ?: throw IllegalStateException("Could not write file")
                        Toast.makeText(this, "Track exported", Toast.LENGTH_SHORT).show()
                    } catch (e: Exception) {
                        Toast.makeText(this, "Export failed: \${e.message ?: "storage unavailable"}", Toast.LENGTH_LONG).show()
                    }
                }
            }
        }
    }

    private fun confirmDeleteTrack(track: SavedTrack) {''',
"track export/import UI methods")

drawable=res/"drawable"
drawable.mkdir(parents=True,exist_ok=True)
(drawable/"ic_layers.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp" android:height="24dp"
    android:viewportWidth="24" android:viewportHeight="24">
    <path android:fillColor="#00000000" android:strokeColor="#FF171717"
        android:strokeWidth="1.8" android:strokeLineCap="round" android:strokeLineJoin="round"
        android:pathData="M12,2.5 L2.5,7.3 L12,12.1 L21.5,7.3 Z" />
    <path android:fillColor="#00000000" android:strokeColor="#FF171717"
        android:strokeWidth="1.8" android:strokeLineCap="round" android:strokeLineJoin="round"
        android:pathData="M2.5,12 L12,16.8 L21.5,12" />
    <path android:fillColor="#00000000" android:strokeColor="#FF171717"
        android:strokeWidth="1.8" android:strokeLineCap="round" android:strokeLineJoin="round"
        android:pathData="M2.5,16.7 L12,21.5 L21.5,16.7" />
</vector>
""")
(drawable/"ic_launcher_foreground.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp" android:height="108dp"
    android:viewportWidth="108" android:viewportHeight="108">
    <path android:fillColor="#FFE32636"
        android:pathData="M54,8 C33,8 18,23 18,44 C18,68 54,101 54,101 C54,101 90,68 90,44 C90,23 75,8 54,8 Z" />
    <path android:fillColor="#FF171717"
        android:pathData="M54,20 C40,20 30,30 30,44 C30,58 54,81 54,81 C54,81 78,58 78,44 C78,30 68,20 54,20 Z" />
    <path android:fillColor="#FFE32636"
        android:pathData="M34,64 L45,49 L53,58 L62,43 L76,64 L68,64 L62,55 L53,68 L45,59 L41,64 Z" />
</vector>
""")
print("Applied native .ski import/export, GPX export, live home-location fix, rounded track menu and revised icons.")
PY

echo "Android source preparation complete."
