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
cache_fields_without_friends = """    private var location: Pair<Double, Double>? = null
    private var liftLines: List<LiftLine> = emptyList()"""
cache_fields_with_friends = """    private var location: Pair<Double, Double>? = null
    data class FriendLocation(val name:String,val lat:Double,val lon:Double,val stale:Boolean)
    private var friendLocations: List<FriendLocation> = emptyList()
    private var highlightedFriend: Pair<String,Pair<Float,Float>>? = null
    private var liftLines: List<LiftLine> = emptyList()"""
def add_cache_prune_fields(source):
    return source.replace(
        "    private var liftLines: List<LiftLine> = emptyList()",
        "    private var lastCachePruneAt = 0L\n    private var lastCachePruneLocation: Pair<Double, Double>? = null\n    private var liftLines: List<LiftLine> = emptyList()",
        1
    )
current_map = map_path.read_text()
if cache_fields_with_friends in current_map:
    replace_once(map_path, cache_fields_with_friends, add_cache_prune_fields(cache_fields_with_friends), "cache pruning state (friends source)")
else:
    replace_once(map_path, cache_fields_without_friends, add_cache_prune_fields(cache_fields_without_friends), "cache pruning state (base source)")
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
    'setTop("reset_map_btn", if (page == Page.HOME) 298 else 142)',
    'setTop("reset_map_btn", if (page == Page.HOME) 298 else 166)',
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



# Repair lift-data loading, filtering, retries, nearest-lift feedback and progress UI.
python3 - "$PROJECT_DIR" <<'PY'
from pathlib import Path
import sys
root = Path(sys.argv[1])
repo_path = root / "app/src/main/java/com/alpinelog/skitracker/LiftRepository.kt"
main_path = root / "app/src/main/java/com/alpinelog/skitracker/MainActivity.kt"

repo_source = r'''package com.alpinelog.skitracker
import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

data class LiftLine(val name: String, val aerialway: String, val coordinates: List<Pair<Double, Double>>)
data class NearestLift(val name: String, val distanceM: Double, val lineDistanceM: Double, val terminalDistanceM: Double)

class LiftRepository(private val context: Context) {
    companion object { private val downloadLock = Any() }
    private val cacheFile = File(context.filesDir, "lift-data.json")
    private val prefs = context.getSharedPreferences("lift_data", Context.MODE_PRIVATE)
    @Volatile private var lines: List<LiftLine> = emptyList()
    @Volatile private var lastFetchMs = 0L
    @Volatile private var fetchedLat = Double.NaN
    @Volatile private var fetchedLon = Double.NaN
    @Volatile private var cachedSkiOnly = true
    private val skiAerialways = setOf("chair_lift", "cable_car", "gondola", "mixed_lift", "drag_lift", "t-bar", "j-bar", "platter", "rope_tow", "magic_carpet")
    val skiOnly: Boolean get() = prefs.getBoolean("ski_lifts_only", true)

    init { loadCached() }

    @Synchronized fun loadCached() {
        if (!cacheFile.exists()) return
        try {
            val root = JSONObject(cacheFile.readText())
            val storedMode = root.optBoolean("skiOnly", false)
            val array = root.optJSONArray("lines") ?: JSONArray()
            val loaded = mutableListOf<LiftLine>()
            for (i in 0 until array.length()) {
                val item = array.optJSONObject(i) ?: continue
                val coords = item.optJSONArray("coords") ?: continue
                val points = mutableListOf<Pair<Double, Double>>()
                for (j in 0 until coords.length()) {
                    val pair = coords.optJSONArray(j) ?: continue
                    if (pair.length() >= 2) points += pair.getDouble(0) to pair.getDouble(1)
                }
                val type = item.optString("type", "aerialway")
                if (points.size >= 2 && (!skiOnly || type in skiAerialways))
                    loaded += LiftLine(item.optString("name", "Ski lift"), type, points)
            }
            cachedSkiOnly = storedMode
            lines = if (storedMode == skiOnly || skiOnly) loaded else emptyList()
            if (storedMode == skiOnly) {
                lastFetchMs = root.optLong("fetched", 0L)
                fetchedLat = root.optDouble("lat", Double.NaN)
                fetchedLon = root.optDouble("lon", Double.NaN)
            }
        } catch (_: Exception) { lines = emptyList(); lastFetchMs = 0L }
    }

    fun setSkiOnly(value: Boolean) {
        if (value == skiOnly) return
        prefs.edit().putBoolean("ski_lifts_only", value).apply()
        synchronized(downloadLock) {
            lines = emptyList()
            lastFetchMs = 0L
            fetchedLat = Double.NaN
            fetchedLon = Double.NaN
        }
    }
    fun all(): List<LiftLine> = lines
    fun hasData(): Boolean = lines.isNotEmpty()

    fun nearest(lat: Double, lon: Double): NearestLift? {
        var best: NearestLift? = null
        for (line in lines) {
            if (line.coordinates.size < 2) continue
            var minLine = Double.MAX_VALUE
            for (i in 1 until line.coordinates.size) {
                val a = line.coordinates[i - 1]; val b = line.coordinates[i]
                minLine = minOf(minLine, Geo.distanceToSegmentMeters(lat, lon, a.first, a.second, b.first, b.second))
            }
            val first = line.coordinates.first(); val last = line.coordinates.last()
            val terminal = minOf(Geo.distance(lat, lon, first.first, first.second), Geo.distance(lat, lon, last.first, last.second))
            val distance = minOf(minLine, terminal)
            if (best == null || distance < best.distanceM) best = NearestLift(line.name, distance, minLine, terminal)
        }
        return best
    }
    fun nearestLineDistance(lat: Double, lon: Double): Double {
        var result = Double.MAX_VALUE
        for (line in lines) for (i in 1 until line.coordinates.size) {
            val a = line.coordinates[i - 1]; val b = line.coordinates[i]
            result = minOf(result, Geo.distanceToSegmentMeters(lat, lon, a.first, a.second, b.first, b.second))
        }
        return result
    }
    fun isNearTerminal(lat: Double, lon: Double, radiusM: Double = 60.0): Boolean {
        for (line in lines) {
            if (line.coordinates.isEmpty()) continue
            val first = line.coordinates.first(); val last = line.coordinates.last()
            if (Geo.distance(lat, lon, first.first, first.second) <= radiusM ||
                Geo.distance(lat, lon, last.first, last.second) <= radiusM) return true
        }
        return false
    }

    fun loadOnWifi(lat: Double, lon: Double, force: Boolean = false): Result<Int> =
        synchronized(downloadLock) { loadOnWifiLocked(lat, lon, force) }

    private fun isWifiConnected(): Boolean {
        val manager = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val network = manager.activeNetwork ?: return false
        val caps = manager.getNetworkCapabilities(network) ?: return false
        return caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) || caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
    }

    private fun loadOnWifiLocked(lat: Double, lon: Double, force: Boolean): Result<Int> {
        if (!isWifiConnected()) return Result.failure(IllegalStateException("Connect to Wi-Fi to load lift data. GPS tracking itself works offline."))
        if (!lat.isFinite() || !lon.isFinite()) return Result.failure(IllegalArgumentException("No GPS fix yet."))
        val mode = skiOnly
        val moved = !fetchedLat.isFinite() || !fetchedLon.isFinite() || Geo.distance(fetchedLat, fetchedLon, lat, lon) > 20_000.0
        if (!force && cachedSkiOnly == mode && !moved && System.currentTimeMillis() - lastFetchMs < 8L * 60L * 60L * 1000L)
            return Result.success(lines.size)
        return try {
            val types = skiAerialways.joinToString("|")
            val filter = if (mode) "[\"aerialway\"~\"^(" + types + ")$\"]" else "[\"aerialway\"]"
            val query = "[out:json][timeout:30];way" + filter + "(around:30000," + lat + "," + lon + ");out geom;"
            val postBody = "data=" + URLEncoder.encode(query, "UTF-8")
            val endpoints = listOf("https://overpass-api.de/api/interpreter", "https://overpass.kumi.systems/api/interpreter")
            var response: String? = null
            var lastError: Exception? = null
            for (endpoint in endpoints) {
                var connection: HttpURLConnection? = null
                try {
                    connection = (URL(endpoint).openConnection() as HttpURLConnection).apply {
                        requestMethod = "POST"; doOutput = true
                        connectTimeout = 8_000; readTimeout = 40_000
                        setRequestProperty("User-Agent", "AlpineLog/1.1 (Android ski tracker)")
                        setRequestProperty("Accept", "application/json")
                        setRequestProperty("Content-Type", "application/x-www-form-urlencoded; charset=UTF-8")
                    }
                    connection.outputStream.use { it.write(postBody.toByteArray(Charsets.UTF_8)) }
                    val code = connection.responseCode
                    if (code !in 200..299) {
                        val detail = connection.errorStream?.bufferedReader()?.use { it.readText() }.orEmpty()
                        throw IllegalStateException("Lift server HTTP " + code + " " + detail.take(120))
                    }
                    response = connection.inputStream.bufferedReader().use { it.readText() }
                    break
                } catch (e: Exception) { lastError = e }
                finally { connection?.disconnect() }
            }
            val json = response ?: throw (lastError ?: IllegalStateException("No lift-data server responded"))
            val elements = JSONObject(json).optJSONArray("elements") ?: JSONArray()
            val resultLines = mutableListOf<LiftLine>()
            for (i in 0 until elements.length()) {
                val item = elements.optJSONObject(i) ?: continue
                if (item.optString("type") != "way") continue
                val tags = item.optJSONObject("tags") ?: JSONObject()
                val aerialway = tags.optString("aerialway", "")
                if (aerialway.isBlank() || (mode && aerialway !in skiAerialways)) continue
                val geometry = item.optJSONArray("geometry") ?: continue
                val coordinates = mutableListOf<Pair<Double, Double>>()
                for (j in 0 until geometry.length()) {
                    val point = geometry.optJSONObject(j) ?: continue
                    if (point.has("lat") && point.has("lon")) coordinates += point.getDouble("lat") to point.getDouble("lon")
                }
                if (coordinates.size >= 2) {
                    val name = tags.optString("name").takeIf { it.isNotBlank() }
                        ?: aerialway.replace('_', ' ').replaceFirstChar { it.uppercase() }
                    resultLines += LiftLine(name, aerialway, coordinates)
                }
            }
            val cache = JSONObject().put("fetched", System.currentTimeMillis()).put("lat", lat).put("lon", lon).put("skiOnly", mode)
            val array = JSONArray()
            for (line in resultLines) {
                val coords = JSONArray()
                line.coordinates.forEach { coords.put(JSONArray().put(it.first).put(it.second)) }
                array.put(JSONObject().put("name", line.name).put("type", line.aerialway).put("coords", coords))
            }
            cache.put("lines", array)
            val temp = File(cacheFile.parentFile, "lift-data.json.tmp")
            temp.writeText(cache.toString())
            if (!temp.renameTo(cacheFile)) { cacheFile.writeText(cache.toString()); temp.delete() }
            lines = resultLines
            lastFetchMs = cache.getLong("fetched")
            fetchedLat = lat; fetchedLon = lon; cachedSkiOnly = mode
            Result.success(resultLines.size)
        } catch (e: Exception) { Result.failure(e) }
    }
}
'''
repo_path.write_text(repo_source)

content = main_path.read_text()
def replace_once(old, new, description):
    global content
    if old not in content:
        if new in content: return
        raise SystemExit("Could not apply lift UI patch: " + description)
    content = content.replace(old, new, 1)

replace_once("    private var liftLoadInProgress = false",
             "    private var liftLoadInProgress = false\n    private var liftLoadingIndicator: android.widget.ProgressBar? = null",
             "loading indicator state")

old_nearest = '''            if (nearest != null && nearest.distanceM <= 500.0) {
                popup.addView(text("@@{nearest.name} · @@{nearest.distanceM.toInt()} m", 12f, Color.WHITE, false).apply { setPadding(0, dp(5), 0, 0) })
            } else popup.addView(text("No mapped lift within 500 m", 11f, 0xFFFBEAEA.toInt(), false).apply { setPadding(0, dp(5), 0, 0) })'''.replace("@@", "$")
new_nearest = '''            if (nearest != null) {
                popup.addView(text("Nearest lift: " + nearest.name + " · " + nearest.distanceM.toInt() + " m", 12f, Color.WHITE, false).apply { setPadding(0, dp(5), 0, 0) })
            } else {
                val status = if (liftLoadInProgress) "Loading lift data…" else "No lift data loaded yet"
                popup.addView(text(status, 11f, 0xFFFBEAEA.toInt(), false).apply { setPadding(0, dp(5), 0, 0) })
            }'''
replace_once(old_nearest, new_nearest, "nearest lift distance display")

replace_once(
'''        menu.addView(text("Nearby lift lines are downloaded automatically over Wi-Fi within 30 km. Map tiles load only for the area you view and are cached locally.", 13f, MUTED, false).apply { setPadding(0, dp(8), 0, dp(4)) })''',
'''        menu.addView(text("Lift data", 15f, BLACK, true).apply { setPadding(0, dp(12), 0, dp(5)) })
        val liftModeRow = text(
            if (lifts.skiOnly) "Ski lifts only  ✓" else "All mapped aerialways  ✓",
            14f, BLACK, true
        ).apply {
            setPadding(dp(12), dp(12), dp(12), dp(12))
            background = rounded(0xFFF1F1F1.toInt(), 12)
            setOnClickListener {
                val nextSkiOnly = !lifts.skiOnly
                lifts.setSkiOnly(nextSkiOnly)
                mapView?.setLiftLines(emptyList())
                lastLiftCheckAt = 0L
                lastLiftCheckLat = Double.NaN
                lastLiftCheckLon = Double.NaN
                dialog?.dismiss()
                maybeLoadLiftsOnWifi(force = true)
                Toast.makeText(this@MainActivity, if (nextSkiOnly) "Loading ski lifts only" else "Loading all mapped aerialways", Toast.LENGTH_SHORT).show()
            }
        }
        menu.addView(liftModeRow)
        menu.addView(text("Lift lines are downloaded over Wi-Fi within 30 km. Ski-lifts-only mode excludes cargo and other non-ski aerialways.", 13f, MUTED, false).apply { setPadding(0, dp(6), 0, dp(4)) })''',
    "lift filter mode option"
)

anchor = "    private fun maybeLoadLiftsOnWifi(force: Boolean = false) {"
helper = '''    private fun setLiftLoadingIndicator(visible: Boolean) {
        if (!visible) {
            liftLoadingIndicator?.let { root.removeView(it) }
            liftLoadingIndicator = null
            return
        }
        if (liftLoadingIndicator != null) return
        val spinner = android.widget.ProgressBar(this).apply {
            isIndeterminate = true
            setPadding(dp(5), dp(5), dp(5), dp(5))
            background = rounded(0xEEFFFFFF.toInt(), 10)
            elevation = dp(5).toFloat()
            contentDescription = "Loading ski lift data"
        }
        val params = FrameLayout.LayoutParams(dp(30), dp(30), Gravity.TOP or Gravity.END)
        params.setMargins(0, dp(72) + systemTopInsetPx, dp(18), 0)
        root.addView(spinner, params)
        liftLoadingIndicator = spinner
    }

'''
replace_once(anchor, helper + anchor, "loading indicator helper")

replace_once(
'''                liftLoadInProgress = false
                result.onSuccess {
                    mapView?.setLiftLines(lifts.all())
                    updateHeaderAndButtons()
                }''',
'''                liftLoadInProgress = false
                setLiftLoadingIndicator(false)
                result.onSuccess {
                    lastLiftCheckAt = System.currentTimeMillis()
                    mapView?.setLiftLines(lifts.all())
                    updateHeaderAndButtons()
                    if (locationPopup != null) {
                        root.removeView(locationPopup)
                        locationPopup = null
                        toggleLocationPopup()
                    }
                }
                result.onFailure {
                    lastLiftCheckAt = System.currentTimeMillis() - 4L * 60L * 1000L
                }''',
    "lift load completion and retry handling"
)
replace_once(
'''        liftLoadInProgress = true
        lastLiftCheckAt = now''',
'''        liftLoadInProgress = true
        setLiftLoadingIndicator(true)
        lastLiftCheckAt = now''',
    "show lift loading indicator"
)
main_path.write_text(content)
print("Applied filtered/retried lift downloads, lift-mode preference, nearest-lift display and map loading spinner.")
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
        section.addView(text("${tracks.size} saved", 13f, MUTED, false))
        content.addView(section)''',
'''        section.addView(text("Tracks", 22f, BLACK, true), LinearLayout.LayoutParams(0, -2, 1f))
        section.addView(text("${tracks.size} saved", 13f, MUTED, false).apply {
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
'contentDescription = "${trackDate(track.startTimeMs)}. Long press to delete this track."',
'contentDescription = "${trackDate(track.startTimeMs)}. Long press for export and delete options."',
"track long-press accessibility text")
replace_once(main_path,
'content.addView(text("Long press a track to delete it. Tracks are stored locally on this phone.", 13f, MUTED, false)',
'content.addView(text("Long press a track to export it or delete it. Use + to import an AlpineLog track.", 13f, MUTED, false)',
"Records help text")

replace_once(main_path,
'''        val layers = text("⚙", 27f, BLACK, true).apply {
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
        return "AlpineLog_${date.ifBlank { track.startTimeMs.toString() }}.$extension"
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
            Toast.makeText(this, "Export failed: ${e.message ?: "storage unavailable"}", Toast.LENGTH_LONG).show()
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
                        Toast.makeText(this, "Export failed: ${e.message ?: "storage unavailable"}", Toast.LENGTH_LONG).show()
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


# Build 40: restore the known-working Overpass GET request and keep lift-type filtering local.
python3 - "$PROJECT_DIR" <<'PY'
from pathlib import Path
import sys
root = Path(sys.argv[1])
repo_path = root / "app/src/main/java/com/alpinelog/skitracker/LiftRepository.kt"
main_path = root / "app/src/main/java/com/alpinelog/skitracker/MainActivity.kt"
repo = repo_path.read_text()
start = repo.find('            val types = skiAerialways.joinToString("|")')
end_marker = '            val elements = JSONObject(json).optJSONArray("elements") ?: JSONArray()'
end = repo.find(end_marker, start)
if start < 0 or end < 0:
    raise SystemExit("Could not locate Build 39 Overpass request block")
request = r'''            // Keep the GET-style Overpass query used by the last working build.
            // Filter aerialway types locally after download.
            val query = "[out:json][timeout:75];(way[\"aerialway\"](around:30000,$lat,$lon););out geom;"
            val endpoints = listOf("https://overpass-api.de/api/interpreter", "https://overpass.kumi.systems/api/interpreter")
            var json: String? = null
            var lastError: Exception? = null
            for (endpoint in endpoints) {
                var connection: HttpURLConnection? = null
                try {
                    val requestUrl = endpoint + "?data=" + URLEncoder.encode(query, "UTF-8")
                    connection = (URL(requestUrl).openConnection() as HttpURLConnection).apply {
                        connectTimeout = 15_000
                        readTimeout = 90_000
                        setRequestProperty("User-Agent", "AlpineLog/1.0 (Android ski tracker)")
                        setRequestProperty("Accept", "application/json")
                    }
                    val code = connection.responseCode
                    if (code !in 200..299) throw IllegalStateException("Lift lookup returned HTTP " + code)
                    json = connection.inputStream.bufferedReader().use { it.readText() }
                    break
                } catch (e: Exception) {
                    lastError = e
                } finally {
                    connection?.disconnect()
                }
            }
            val body = json ?: throw (lastError ?: IllegalStateException("No lift-data server responded"))
'''
repo = repo[:start] + request + repo[end:]
repo = repo.replace('if (aerialway.isBlank() || (mode && aerialway !in skiAerialways)) continue',
                    'if (aerialway.isBlank()) continue')
repo = repo.replace('if (points.size >= 2 && (!skiOnly || type in skiAerialways))', 'if (points.size >= 2)')
repo = repo.replace('val elements = JSONObject(json).optJSONArray("elements") ?: JSONArray()',
                    'val elements = JSONObject(body).optJSONArray("elements") ?: JSONArray()')
repo = repo.replace('put("skiOnly", mode)', 'put("skiOnly", false)')
repo = repo.replace('cachedSkiOnly = mode', 'cachedSkiOnly = false')
repo = repo.replace(
    'if (!force && cachedSkiOnly == mode && !moved && System.currentTimeMillis() - lastFetchMs < 8L * 60L * 60L * 1000L)',
    'if (!force && (!cachedSkiOnly || cachedSkiOnly == mode) && !moved && System.currentTimeMillis() - lastFetchMs < 8L * 60L * 60L * 1000L)'
)
repo = repo.replace('fun all(): List<LiftLine> = lines',
                    'fun all(): List<LiftLine> = if (skiOnly) lines.filter { it.aerialway in skiAerialways } else lines')
repo = repo.replace('for (line in lines)', 'for (line in all())')
repo = repo.replace('''        synchronized(downloadLock) {
            lines = emptyList()
            lastFetchMs = 0L
            fetchedLat = Double.NaN
            fetchedLon = Double.NaN
        }''',
'''        // Keep cached data visible while a full aerialways refresh is attempted.
''')
repo_path.write_text(repo)

main = main_path.read_text()
start = main.find('        val liftModeRow = text(')
end_marker = '        menu.addView(text("Lift lines are downloaded'
end = main.find(end_marker, start)
if start < 0 or end < 0:
    raise SystemExit("Could not locate Build 39 lift-mode menu row")
checkbox = '''        val allAerialways = CheckBox(this).apply {
            text = "Load all mapped aerialways"
            textSize = 15f
            setTextColor(BLACK)
            isChecked = !lifts.skiOnly
            setOnCheckedChangeListener { _, checked ->
                lifts.setSkiOnly(!checked)
                mapView?.setLiftLines(lifts.all())
                lastLiftCheckAt = 0L
                lastLiftCheckLat = Double.NaN
                lastLiftCheckLon = Double.NaN
                maybeLoadLiftsOnWifi(force = true)
                Toast.makeText(this@MainActivity,
                    if (checked) "Loading all mapped aerialways" else "Loading ski lifts only",
                    Toast.LENGTH_SHORT).show()
            }
        }
        menu.addView(allAerialways)
'''
main = main[:start] + checkbox + main[end:]

main = main.replace('val importButton = text("+", 28f, RED, true).apply {',
                    'val importButton = text("+", 28f, BLACK, true).apply {')
main = main.replace('background = rounded(0xFFF7E5E5.toInt(), 50)\n            setOnClickListener { importNativeTrack() }',
                    'background = rounded(Color.WHITE, 50)\n            elevation = dp(2).toFloat()\n            setOnClickListener { importNativeTrack() }')

menu_start = main.find('    private fun showTrackActions(track: SavedTrack) {')
menu_end = main.find('    private fun exportNativeTrack(track: SavedTrack) {', menu_start)
if menu_start < 0 or menu_end < 0:
    raise SystemExit("Could not locate track action menu")
menu_function = '''    private fun showTrackActions(track: SavedTrack) {
        val panel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(18), dp(14), dp(18), dp(10))
        }
        lateinit var actionsDialog: AlertDialog
        fun addAction(label: String, foreground: Int, backgroundColor: Int, action: () -> Unit) {
            val button = text(label, 15f, foreground, true).apply {
                gravity = Gravity.CENTER
                setPadding(dp(12), dp(13), dp(12), dp(13))
                background = rounded(backgroundColor, 12)
                setOnClickListener {
                    actionsDialog.dismiss()
                    action()
                }
            }
            panel.addView(button, LinearLayout.LayoutParams(-1, dp(50)).apply {
                bottomMargin = dp(9)
            })
        }
        addAction("Export AlpineLog track (.ski)", BLACK, 0xFFF0F0F0.toInt()) { exportNativeTrack(track) }
        addAction("Export GPX (.gpx)", BLACK, 0xFFF0F0F0.toInt()) { exportGpxTrack(track) }
        addAction("Delete track", Color.WHITE, RED) { confirmDeleteTrack(track) }
        actionsDialog = AlertDialog.Builder(this)
            .setTitle(trackDate(track.startTimeMs))
            .setView(panel)
            .setNegativeButton("Cancel", null)
            .create()
        actionsDialog.show()
        actionsDialog.window?.setBackgroundDrawable(rounded(Color.WHITE, 24))
    }

'''
main = main[:menu_start] + menu_function + main[menu_end:]

weather_line = '        weatherView?.text = "$weatherIcon $temperature     ≋ $wind     ⛰ $danger     ↕ $snow"'
weather_patch = '''        val weatherLine = android.text.SpannableString("$weatherIcon $temperature     \\uFFFC $wind     ⛰ $danger     ↕ $snow")
        val windIndex = weatherLine.indexOf("\\uFFFC")
        val windsock = getDrawable(R.drawable.ic_windsock)?.mutate()
        if (windsock != null && windIndex >= 0) {
            windsock.setTint(if ((weather?.windKmh?.toInt() ?: 0) >= 30) RED else BLACK)
            windsock.setBounds(0, 0, dp(17), dp(17))
            weatherLine.setSpan(android.text.style.ImageSpan(windsock, android.text.style.ImageSpan.ALIGN_BASELINE),
                windIndex, windIndex + 1, android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }
        val dangerLevel = regionSnapshot?.dangerLevel ?: 0
        val mountainIndex = weatherLine.indexOf("⛰")
        if (dangerLevel >= 4 && mountainIndex >= 0) {
            weatherLine.setSpan(android.text.style.ForegroundColorSpan(RED),
                mountainIndex, mountainIndex + 1, android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }
        weatherView?.setTextColor(BLACK)
        weatherView?.text = weatherLine'''
if weather_line not in main:
    raise SystemExit("Could not locate weather header text")
main = main.replace(weather_line, weather_patch, 1)

nav_anchor = '        root.addView(nav, FrameLayout.LayoutParams(-1, dp(66), Gravity.BOTTOM))'
if nav_anchor not in main:
    raise SystemExit("Could not locate bottom navigation view")
main = main.replace(nav_anchor, '        nav.tag = "app_navigation_bar"\n' + nav_anchor, 1)
hide_anchor = '                root.findViewWithTag<View>("statcard_card")?.visibility = visibility'
if hide_anchor not in main:
    raise SystemExit("Could not locate stat-card screenshot visibility block")
main = main.replace(hide_anchor,
    hide_anchor + '\n                root.findViewWithTag<View>("app_navigation_bar")?.visibility = visibility', 1)
main_path.write_text(main)

drawable = root / "app/src/main/res/drawable"
drawable.mkdir(parents=True, exist_ok=True)
(drawable / "ic_windsock.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp" android:height="24dp" android:viewportWidth="24" android:viewportHeight="24">
    <path android:fillColor="#00000000" android:strokeColor="#FF171717" android:strokeWidth="1.7"
        android:strokeLineCap="round" android:pathData="M5,3 L5,22 M2.5,22 L7.5,22" />
    <path android:fillColor="#FF171717" android:pathData="M6,4 L21,2 L18,8 L21,14 L6,11 Z" />
    <path android:fillColor="#FFFFFFFF" android:pathData="M6,6 L17,5 L15.5,8 L17,11 L6,9 Z" />
</vector>
""")
(drawable / "ic_launcher_foreground.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">
    <path android:fillColor="#FFE32636"
        android:pathData="M54,13 C33,13 17,28 17,48 C17,70 54,95 54,95 C54,95 91,70 91,48 C91,28 75,13 54,13 Z" />
    <path android:fillColor="#FFFFFFFF"
        android:pathData="M54,23 C40,23 29,33 29,48 C29,61 54,80 54,80 C54,80 79,61 79,48 C79,33 68,23 54,23 Z" />
    <path android:fillColor="#FFE32636"
        android:pathData="M34,62 L45,47 L53,56 L63,40 L76,62 L68,62 L62,52 L53,66 L45,57 L40,62 Z" />
</vector>
""")
(root / "app/src/main/res/values/ic_launcher_background.xml").write_text(
    '<resources><color name="ic_launcher_background">#FFFFFFFF</color></resources>'
)
print("Applied Build 40 lift rollback/fix and requested Records, weather, icon and stat-card refinements.")
PY

echo "Build 40 lightweight fixes complete."


# Build 43: navigation safe-area polish, corrected windsock, track map icon,
# manual walking/hiking activity and a more inset launcher pin.
python3 - "$PROJECT_DIR" <<'PY'
from pathlib import Path
import re, sys

root = Path(sys.argv[1])
main_path = root / "app/src/main/java/com/alpinelog/skitracker/MainActivity.kt"
main = main_path.read_text()

def replace_once(old, new, description):
    global main
    if old not in main:
        if new in main:
            return
        raise SystemExit("Could not apply Build 43 patch: " + description)
    main = main.replace(old, new, 1)

# Raise only the navigation glyphs and labels, leaving the bar background in place.
replace_once(
    'item.addView(text(symbol, 27f, if (page == target) RED else BLACK, true).apply { gravity = Gravity.CENTER })',
    'item.addView(text(symbol, 27f, if (page == target) RED else BLACK, true).apply { gravity = Gravity.CENTER; translationY = -dp(7).toFloat() })',
    "navigation icon vertical offset"
)
replace_once(
    'item.addView(text(label, 11f, if (page == target) RED else MUTED, page == target).apply { gravity = Gravity.CENTER; setPadding(0, dp(2), 0, 0) })',
    'item.addView(text(label, 11f, if (page == target) RED else MUTED, page == target).apply { gravity = Gravity.CENTER; setPadding(0, dp(2), 0, 0); translationY = -dp(7).toFloat() })',
    "navigation label vertical offset"
)

# A restrained rounded-square import control; no elevation/shadow.
if 'setOnClickListener { importNativeTrack() }' not in main:
    raise SystemExit("Could not locate import tracks button")
main = main.replace(
    'background = rounded(Color.WHITE, 50)\n            elevation = dp(2).toFloat()',
    'background = rounded(0xFFF2F2F2.toInt(), 12)\n            elevation = 0f',
    1
)

# Replace the spreadsheet-like record action glyph with a map symbol.
lines = main.splitlines()
map_line = None
for i, line in enumerate(lines):
    if 'showTrackMap(it)' in line:
        for j in range(i, max(-1, i - 16), -1):
            if re.search(r'val\s+mapButton\s*=\s*text\("', lines[j]):
                map_line = j
                break
        break
if map_line is None:
    raise SystemExit("Could not locate Records map button")
lines[map_line] = re.sub(r'(val\s+mapButton\s*=\s*text\(")[^"]+(")', r'\1🗺\2', lines[map_line], count=1)
main = "\n".join(lines) + "\n"

# Walking/hiking is an explicit manual activity, never added to automatic classifier rules.
options_old = 'val options = arrayOf("Automatic detection", "Skiing / snowboarding", "Waiting / queue", "Lift / gondola / bus")'
options_new = 'val options = arrayOf("Automatic detection", "Skiing / snowboarding", "Waiting / queue", "Lift / gondola / bus", "Walking / hiking")'
if options_old not in main:
    raise SystemExit("Could not locate manual activity choices")
main = main.replace(options_old, options_new, 1)
lift_case = '                    3 -> ActivityKind.LIFT\n                    else -> null'
if lift_case not in main:
    raise SystemExit("Could not locate manual lift activity selection")
main = main.replace(lift_case,
                    '                    3 -> ActivityKind.LIFT\n                    4 -> ActivityKind.WALK\n                    else -> null', 1)
main_path.write_text(main)

# Add a distinct enum value with the next free numeric code. Automatic classifier
# code is deliberately untouched, so this value is only reached via manual choice.
kind_files = []
for p in root.rglob("*.kt"):
    content = p.read_text()
    if re.search(r'\benum\s+class\s+ActivityKind\b', content):
        kind_files.append((p, content))
if len(kind_files) != 1:
    raise SystemExit("Expected exactly one ActivityKind enum; found " + str(len(kind_files)))
kind_path, kind_source = kind_files[0]
enum_match = re.search(r'\benum\s+class\s+ActivityKind\b[^{]*\{', kind_source)
if not enum_match:
    raise SystemExit("Could not parse ActivityKind enum header")
open_brace = kind_source.find("{", enum_match.start())
depth = 0
close_brace = -1
for pos in range(open_brace, len(kind_source)):
    if kind_source[pos] == "{": depth += 1
    elif kind_source[pos] == "}":
        depth -= 1
        if depth == 0:
            close_brace = pos
            break
if close_brace < 0:
    raise SystemExit("Could not find ActivityKind enum closing brace")
enum_body = kind_source[open_brace + 1:close_brace]
if re.search(r'\bWALK\b', enum_body):
    pass
else:
    lift = re.search(
        r'\bLIFT\s*\(\s*(\d+)\s*,\s*"([^"]+)"([^)]*)\)(\s*[,;]?)',
        enum_body
    )
    if not lift:
        print("ActivityKind enum body for review:", repr(enum_body))
        raise SystemExit("Could not identify numeric LIFT enum entry")
    next_code = int(lift.group(1)) + 1
    line_start = enum_body.rfind("\n", 0, lift.start()) + 1
    indent = re.match(r'[ \t]*', enum_body[line_start:]).group(0)
    extra_args = lift.group(3)
    following = enum_body[lift.end():].lstrip()
    needs_semicolon = lift.group(4).strip() == ";" or following.startswith("companion object")
    replacement = (
        'LIFT(' + lift.group(1) + ', "' + lift.group(2) + '"' + extra_args + '),\n'
        + indent + 'WALK(' + str(next_code) + ', "Walking / hiking"' + extra_args + ')'
        + (';' if needs_semicolon else ',')
    )
    enum_body = enum_body[:lift.start()] + replacement + enum_body[lift.end():]
    kind_source = kind_source[:open_brace + 1] + enum_body + kind_source[close_brace:]
    kind_path.write_text(kind_source)
print("Added manual ActivityKind.WALK in", kind_path.relative_to(root))

# Correct windsock: broad at the mast, tapering toward the open end, with
# alternating vertical red/white bands. Tint the whole sock red only in strong wind.
drawable = root / "app/src/main/res/drawable"
drawable.mkdir(parents=True, exist_ok=True)
(drawable / "ic_windsock.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp" android:height="24dp"
    android:viewportWidth="24" android:viewportHeight="24">
    <path android:fillColor="#00000000" android:strokeColor="#FF171717"
        android:strokeWidth="1.7" android:strokeLineCap="round"
        android:pathData="M4,2.5 L4,22 M1.8,22 L6.2,22" />
    <path android:fillColor="#FFE32636"
        android:pathData="M5,5 L21,9 L21,13 L5,18 Z" />
    <path android:fillColor="#FFFFFFFF"
        android:pathData="M9,6 L12,6.8 L12,16.3 L9,17 Z" />
    <path android:fillColor="#FFFFFFFF"
        android:pathData="M15,7.5 L18,8.2 L18,14.1 L15,15 Z" />
    <path android:fillColor="#FF171717" android:strokeColor="#FF171717"
        android:strokeWidth="0.8" android:strokeLineJoin="round"
        android:pathData="M5,5 L21,9 L21,13 L5,18 Z" />
</vector>
""")
tint_old = 'windsock.setTint(if ((weather?.windKmh?.toInt() ?: 0) >= 30) RED else BLACK)'
tint_new = 'if ((weather?.windKmh?.toInt() ?: 0) >= 30) windsock.setTint(RED) else windsock.clearColorFilter()'
if tint_old not in main:
    raise SystemExit("Could not locate windsock tint rule")
main_path.write_text(main.replace(tint_old, tint_new, 1))

# A folded-map pictogram for the Records track button.
(drawable / "ic_map.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp" android:height="24dp"
    android:viewportWidth="24" android:viewportHeight="24">
    <path android:fillColor="#00000000" android:strokeColor="#FF171717"
        android:strokeWidth="1.8" android:strokeLineJoin="round" android:strokeLineCap="round"
        android:pathData="M2.5,6.5 L8,3.5 L16,6.5 L21.5,3.5 L21.5,17.5 L16,20.5 L8,17.5 L2.5,20.5 Z" />
    <path android:fillColor="#00000000" android:strokeColor="#FF171717"
        android:strokeWidth="1.6" android:pathData="M8,3.5 L8,17.5 M16,6.5 L16,20.5" />
    <path android:fillColor="#FFE32636"
        android:pathData="M12,7 C9.8,7 8.5,8.6 8.5,10.5 C8.5,13.2 12,16 12,16 C12,16 15.5,13.2 15.5,10.5 C15.5,8.6 14.2,7 12,7 Z" />
    <path android:fillColor="#FFFFFFFF"
        android:pathData="M12,9 C11.2,9 10.6,9.6 10.6,10.4 C10.6,11.2 11.2,11.8 12,11.8 C12.8,11.8 13.4,11.2 13.4,10.4 C13.4,9.6 12.8,9 12,9 Z" />
</vector>
""")
# Replace the button's text with the vector drawable while retaining its click behaviour.
main = main_path.read_text()
map_button_match = re.search(r'val\s+mapButton\s*=\s*text\("[^"]+"', main)
if not map_button_match:
    click_pos = main.find("showTrackMap(it)")
    print("Map button context:", "\n".join(main.splitlines()[max(0, main[:click_pos].count("\n")-12):main[:click_pos].count("\n")+5]))
    raise SystemExit("Could not locate map button declaration for drawable replacement")
button_start = map_button_match.start()
button_end = main.find("\n        header.addView(mapButton)", button_start)
if button_end < 0:
    raise SystemExit("Could not locate Records map button layout insertion")
button_block = main[button_start:button_end]
click = re.search(r'setOnClickListener\s*\{\s*currentTrack\?\.let\s*\{\s*showTrackMap\(it\)\s*\}\s*\}', button_block)
if not click:
    raise SystemExit("Could not preserve Records map button click action")
new_button = '''val mapButton = android.widget.ImageView(this).apply {
            contentDescription = "Show track on map"
            setImageResource(R.drawable.ic_map)
            background = rounded(0xFFF7E5E5.toInt(), 16)
            setPadding(dp(10), dp(10), dp(10), dp(10))
            setOnClickListener { currentTrack?.let { showTrackMap(it) } }
        }'''
main = main[:button_start] + new_button + main[button_end:]
main_path.write_text(main)

# Launcher pin: scaled down for adaptive circular/square masks. The white sky
# ends at the mountain ridge; the mountain silhouette and lower pin tip stay red.
launcher = drawable / "ic_launcher_foreground.xml"
launcher.write_text("""<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp" android:height="108dp"
    android:viewportWidth="108" android:viewportHeight="108">
    <path android:fillColor="#FFE32636"
        android:pathData="M54,17 C37,17 25,29 25,46 C25,65 54,91 54,91 C54,91 83,65 83,46 C83,29 71,17 54,17 Z" />
    <path android:fillColor="#FFFFFFFF"
        android:pathData="M54,25 C42,25 33,34 33,46 L33,54 L45,42 L53,51 L63,38 L75,54 L75,46 C75,34 66,25 54,25 Z" />
</vector>
""")
(root / "app/src/main/res/values/ic_launcher_background.xml").write_text(
    '<resources><color name="ic_launcher_background">#FFFFFFFF</color></resources>'
)

print("Applied Build 43 navigation, windsock, map button, manual walking/hiking and launcher icon updates.")
PY

echo "Build 43 requested changes complete."


# Build 46: treat manually selected walking as a main activity, refine map icons,
# slightly inset the launcher mark, and retry lift loading immediately after GPS permission/fix.
python3 - "$PROJECT_DIR" <<'PY'
from pathlib import Path
import re, sys

root = Path(sys.argv[1])
main_path = root / "app/src/main/java/com/alpinelog/skitracker/MainActivity.kt"
map_path = root / "app/src/main/java/com/alpinelog/skitracker/OsmMapView.kt"
models_path = root / "app/src/main/java/com/alpinelog/skitracker/TrackModels.kt"
drawable = root / "app/src/main/res/drawable"
drawable.mkdir(parents=True, exist_ok=True)

# Walking remains a manual-only activity. Include it anywhere TrackStats groups
# ski/main-activity points, without changing the automatic classifier.
models = models_path.read_text()
models_before = models
models = models.replace("!= ActivityKind.SKI", "!in setOf(ActivityKind.SKI, ActivityKind.WALK)")
models = models.replace("== ActivityKind.SKI", "in setOf(ActivityKind.SKI, ActivityKind.WALK)")
if models == models_before:
    raise SystemExit("Could not find ski-only aggregation in TrackModels.kt")
models_path.write_text(models)

# Draw manually selected walking segments with the same main red track paint.
map_source = map_path.read_text()
map_source, n = re.subn(
    r'lastKind\s*==\s*ActivityKind\.SKI',
    '(lastKind == ActivityKind.SKI || lastKind == ActivityKind.WALK)',
    map_source
)
if n < 2:
    raise SystemExit(f"Expected both track path paint decisions; changed {n}")
map_path.write_text(map_source)

# Replace the Track tab glyph with a crisp monochrome folded-map icon.
main = main_path.read_text()
nav_line = 'item.addView(text(symbol, 27f, if (page == target) RED else BLACK, true).apply { gravity = Gravity.CENTER; translationY = -dp(7).toFloat() })'
nav_replacement = '''if (label.equals("Track", ignoreCase = true) || label.equals("Tracks", ignoreCase = true)) {
                item.addView(android.widget.ImageView(this).apply {
                    contentDescription = "Track"
                    setImageResource(R.drawable.ic_nav_map)
                    scaleType = android.widget.ImageView.ScaleType.FIT_CENTER
                }, LinearLayout.LayoutParams(dp(27), dp(27)))
            } else {
                item.addView(text(symbol, 27f, if (page == target) RED else BLACK, true).apply { gravity = Gravity.CENTER })
            }'''
if nav_line not in main:
    raise SystemExit("Could not locate navigation icon insertion point")
main = main.replace(nav_line, nav_replacement, 1)

# Ensure the first GPS fix triggers a lift lookup; on a failed request, do not
# impose the five-minute retry delay. The existing Wi-Fi-only policy is retained.
if 'override fun onRequestPermissionsResult(' not in main:
    anchor = '    override fun onResume() {'
    permission_callback = '''    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_LOCATION_ONLY && grantResults.isNotEmpty() &&
            grantResults.any { it == PackageManager.PERMISSION_GRANTED }) {
            startPassiveLocation()
            // LocationManager may need a moment to produce the first fix.
            handler.postDelayed({ maybeLoadLiftsOnWifi(force = true) }, 1_500L)
            handler.postDelayed({ maybeLoadLiftsOnWifi(force = true) }, 5_000L)
        }
    }

'''
    if anchor not in main:
        raise SystemExit("Could not locate onResume() for permission callback")
    main = main.replace(anchor, permission_callback + anchor, 1)

# The permission callback above triggers the existing Wi-Fi lift loader; leave
# its completion handling unchanged to avoid coupling this patch to formatting.

(drawable / "ic_nav_map.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="27dp" android:height="27dp"
    android:viewportWidth="24" android:viewportHeight="24">
    <path android:fillColor="#00000000" android:strokeColor="#FF171717"
        android:strokeWidth="1.8" android:strokeLineJoin="round" android:strokeLineCap="round"
        android:pathData="M2.5,6.5 L8,3.5 L16,6.5 L21.5,3.5 L21.5,17.5 L16,20.5 L8,17.5 L2.5,20.5 Z" />
    <path android:fillColor="#00000000" android:strokeColor="#FF171717"
        android:strokeWidth="1.7" android:pathData="M8,3.5 L8,17.5 M16,6.5 L16,20.5" />
    <path android:fillColor="#FFFFFFFF" android:pathData="M10,8 L14,8 L14,14 L10,14 Z" />
</vector>
""")

# Zoom the adaptive pin out a little further while retaining its mountain/white-sky design.
launcher = drawable / "ic_launcher_foreground.xml"
launcher.write_text("""<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp" android:height="108dp"
    android:viewportWidth="108" android:viewportHeight="108">
    <path android:fillColor="#FFE32636"
        android:pathData="M54,20 C38,20 27,31 27,47 C27,65 54,89 54,89 C54,89 81,65 81,47 C81,31 70,20 54,20 Z" />
    <path android:fillColor="#FFFFFFFF"
        android:pathData="M54,27 C43,27 34,35 34,47 L34,54 L45,43 L53,51 L63,39 L74,54 L74,47 C74,35 65,27 54,27 Z" />
</vector>
""")
print("Applied Build 46 walking/main-activity, monochrome track icon, launcher inset and lift-load retry changes.")
PY

# Use ZXing's Activity Result API instead of the legacy IntentIntegrator/startActivityForResult path.
# ComponentActivity owns the ActivityResultRegistry; ZXing's CaptureActivity handles camera permission.
python3 - "$MAIN_ACTIVITY" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
s = path.read_text()

def replace_once(old, new, label):
    global s
    if old not in s:
        if new in s:
            return
        raise SystemExit("Could not apply QR scanner patch: " + label)
    s = s.replace(old, new, 1)

replace_once(
    "import com.google.zxing.integration.android.IntentIntegrator",
    "import androidx.activity.ComponentActivity\nimport com.journeyapps.barcodescanner.ScanContract\nimport com.journeyapps.barcodescanner.ScanOptions",
    "scanner imports",
)
replace_once(
    "class MainActivity : Activity() {",
    "class MainActivity : ComponentActivity() {",
    "Activity Result API host activity",
)
replace_once(
    "    private lateinit var friendManager: FriendManager\n",
    """    private lateinit var friendManager: FriendManager
    private val friendQrLauncher = registerForActivityResult(ScanContract()) { result ->
        result.contents?.let { handleFriendQr(it) }
    }
""",
    "register QR result launcher",
)
old_scan = """    private fun scanFriendQr() {
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.CAMERA), REQ_SCAN_QR_CAMERA)
            return
        }
        try {
            // Use ZXing's bundled default CaptureActivity; do not override it with a custom activity.
            IntentIntegrator(this).setDesiredBarcodeFormats(IntentIntegrator.QR_CODE)
                .setPrompt("Scan an AlpineTrack friend QR code")
                .setBeepEnabled(false)
                .setBarcodeImageEnabled(false)
                .setCameraId(0)
                .setOrientationLocked(false)
                .initiateScan()
        } catch (e: Exception) {
            Toast.makeText(this, "Could not open the QR scanner: ${e.localizedMessage ?: "camera unavailable"}", Toast.LENGTH_LONG).show()
        }
    }"""
new_scan = """    private fun scanFriendQr() {
        try {
            val options = ScanOptions().apply {
                setDesiredBarcodeFormats(ScanOptions.QR_CODE)
                setPrompt("Scan an AlpineTrack friend QR code")
                setBeepEnabled(false)
                setBarcodeImageEnabled(false)
                setCameraId(0)
                setOrientationLocked(false)
            }
            friendQrLauncher.launch(options)
        } catch (e: Exception) {
            Toast.makeText(this, "Could not open the QR scanner: ${e.localizedMessage ?: "camera unavailable"}", Toast.LENGTH_LONG).show()
        }
    }"""
replace_once(old_scan, new_scan, "replace legacy scanner launch")
replace_once(
    """        if (requestCode == REQ_SCAN_QR_CAMERA) {
            if (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) scanFriendQr()
            else Toast.makeText(this, "Camera permission is needed to scan a friend's QR code.", Toast.LENGTH_LONG).show()
            return
        }
""",
    "",
    "remove duplicate manual camera permission flow",
)
replace_once(
    "override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray)",
    "override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray)",
    "ComponentActivity permission callback signature",
)
replace_once(
    "        private const val REQ_SCAN_QR_CAMERA = 44\n",
    "",
    "remove obsolete camera request code",
)

if "IntentIntegrator" in s or "REQ_SCAN_QR_CAMERA" in s:
    raise SystemExit("Legacy QR scanner references remain after patch")
path.write_text(s)
print("Replaced legacy QR scan flow with ZXing ScanContract / Activity Result API.")
PY

echo "QR scanner migration complete."

# ScanContract and ComponentActivity are provided by AndroidX Activity.
python3 - "$APP_BUILD" <<'PY'
from pathlib import Path
import sys
path = Path(sys.argv[1])
content = path.read_text()
dependency = '    implementation("androidx.activity:activity-ktx:1.13.1")'
if "androidx.activity:activity-ktx:" not in content:
    if "dependencies {" not in content:
        raise SystemExit("Could not locate app Gradle dependencies block")
    content = content.replace("dependencies {", "dependencies {\n" + dependency, 1)
    path.write_text(content)
print("Ensured AndroidX Activity dependency for ZXing ScanContract.")
PY

# Apply the small stability and UI improvements to the unpacked Android project.
python3 - "$PROJECT_DIR" <<'PY'
from pathlib import Path
import sys
root = Path(sys.argv[1])
main_path = root / "app/src/main/java/com/alpinelog/skitracker/MainActivity.kt"
map_path = root / "app/src/main/java/com/alpinelog/skitracker/OsmMapView.kt"
lift_path = root / "app/src/main/java/com/alpinelog/skitracker/LiftRepository.kt"
service_path = root / "app/src/main/java/com/alpinelog/skitracker/TrackingService.kt"
friend_path = root / "app/src/main/java/com/alpinelog/skitracker/FriendManager.kt"

def replace_once(path, old, new, description):
    content = path.read_text()
    if old not in content:
        if new in content:
            return
        raise SystemExit(f"Could not apply expected patch: {description}")
    path.write_text(content.replace(old, new, 1))

# Android system navigation inset: lift the app navigation only when Android
# reports a visible navigation bar with a real bottom inset.
replace_once(
    main_path,
    "systemBottomInsetPx = insets.getInsets(WindowInsets.Type.navigationBars()).bottom",
    """val navigationInsets = insets.getInsets(WindowInsets.Type.navigationBars())
                systemBottomInsetPx = if (
                    insets.isVisible(WindowInsets.Type.navigationBars()) && navigationInsets.bottom > 0
                ) navigationInsets.bottom else 0""",
    "detect visible Android navigation bar",
)

# The existing preference remains false by default. When enabled, it permits
# both map tiles and nearby lift data to use cellular; otherwise Wi-Fi only.
replace_once(
    main_path,
    """    private fun isWifiConnected(): Boolean {
        val cm = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
        val net = cm.activeNetwork ?: return false
        val caps = cm.getNetworkCapabilities(net) ?: return false
        return caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) || caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
    }""",
    """    private fun isWifiConnected(allowCellular: Boolean = false): Boolean {
        val cm = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
        val net = cm.activeNetwork ?: return false
        val caps = cm.getNetworkCapabilities(net) ?: return false
        return caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) ||
            (allowCellular && caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR))
    }""",
    "allow lift network policy to use the map cellular preference",
)
replace_once(
    main_path,
    """        if (!isWifiConnected() || liftLoadInProgress) return""",
    """        val allowCellular = getSharedPreferences("ui", MODE_PRIVATE).getBoolean("cellular_tiles", false)
        if (!isWifiConnected(allowCellular) || liftLoadInProgress) return""",
    "lift loader cellular gate",
)
replace_once(
    main_path,
    "val result = lifts.loadOnWifi(lat, lon, force)",
    "val result = lifts.loadOnWifi(lat, lon, force, allowCellular)",
    "pass cellular preference to lift repository",
)
replace_once(
    main_path,
    """                mapView?.setAllowCellular(checked)
            }""",
    """                mapView?.setAllowCellular(checked)
                if (checked) maybeLoadLiftsOnWifi()
            }""",
    "trigger lift download when mobile data is enabled",
)
replace_once(
    main_path,
    "Allow map tiles on mobile data",
    "Allow map and lift data on mobile data",
    "clarify mobile data preference",
)
replace_once(
    main_path,
    "Lift lines are downloaded over Wi-Fi within 30 km. Ski-lifts-only mode excludes cargo and other non-ski aerialways.",
    "Map tiles and nearby lift data use Wi-Fi by default. Enable mobile data above to allow both; lift data covers 30 km and is cached locally.",
    "clarify default network policy",
)

replace_once(
    lift_path,
    """    fun loadOnWifi(lat: Double, lon: Double, force: Boolean = false): Result<Int> =
        synchronized(downloadLock) { loadOnWifiLocked(lat, lon, force) }

    private fun isWifiConnected(): Boolean {
        val manager = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val network = manager.activeNetwork ?: return false
        val caps = manager.getNetworkCapabilities(network) ?: return false
        return caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) || caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
    }

    private fun loadOnWifiLocked(lat: Double, lon: Double, force: Boolean): Result<Int> {
        if (!isWifiConnected()) return Result.failure(IllegalStateException("Connect to Wi-Fi to load lift data. GPS tracking itself works offline."))""",
    """    fun loadOnWifi(lat: Double, lon: Double, force: Boolean = false, allowCellular: Boolean = false): Result<Int> =
        synchronized(downloadLock) { loadOnWifiLocked(lat, lon, force, allowCellular) }

    private fun isNetworkAllowed(allowCellular: Boolean): Boolean {
        val manager = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val network = manager.activeNetwork ?: return false
        val caps = manager.getNetworkCapabilities(network) ?: return false
        return caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) ||
            (allowCellular && caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR))
    }

    private fun loadOnWifiLocked(lat: Double, lon: Double, force: Boolean, allowCellular: Boolean): Result<Int> {
        if (!isNetworkAllowed(allowCellular)) return Result.failure(IllegalStateException("Connect to Wi-Fi or enable mobile data for lift downloads. GPS tracking itself works offline."))""",
    "lift repository respects Wi-Fi or explicit cellular preference",
)
replace_once(
    service_path,
    "liftRepository.loadOnWifi(lat, lon)",
    """liftRepository.loadOnWifi(
            lat, lon,
            allowCellular = getSharedPreferences("ui", MODE_PRIVATE).getBoolean("cellular_tiles", false)
        )""",
    "tracking service shares lift network preference",
)

# Make the duration metric follow the selected skiing-only / total mode.
replace_once(
    main_path,
    "    private var metricValues = mutableMapOf<String, TextView>()",
    """    private var metricValues = mutableMapOf<String, TextView>()
    private var metricLabels = mutableMapOf<String, TextView>()""",
    "add metric label references",
)
replace_once(main_path, "        metricValues.clear()\n", "        metricValues.clear()\n        metricLabels.clear()\n", "clear metric label references")
replace_once(
    main_path,
    """        row.addView(text(label, 15f, MUTED, false), LinearLayout.LayoutParams(0, -2, 1f))
        val value = text("—", 17f, BLACK, true).apply { gravity = Gravity.END }""",
    """        val labelView = text(label, 15f, MUTED, false)
        metricLabels[key] = labelView
        row.addView(labelView, LinearLayout.LayoutParams(0, -2, 1f))
        val value = text("—", 17f, BLACK, true).apply { gravity = Gravity.END }""",
    "retain metric labels for mode changes",
)
replace_once(
    main_path,
    """        metricValues["duration"]?.text = formatDuration(stats.durationSec)""",
    """        metricLabels["duration"]?.text = if (showTotals) "Total time tracked" else "Time skied"
        metricValues["duration"]?.text = formatDuration(if (showTotals) stats.durationSec else stats.skiTimeSec)""",
    "switch duration label and value with selected statistics mode",
)

# Keep the ZXing scanner locked to the app's portrait orientation.
replace_once(
    main_path,
    "setOrientationLocked(false)",
    "setOrientationLocked(true)",
    "lock QR scanner to portrait orientation",
)

# Increase the initial/reset map zoom by one level, without changing zoom limits.
map_source = map_path.read_text()
for old, new in (
    ("private var defaultZoom = 14", "private var defaultZoom = 15"),
    ("private var zoom = 14", "private var zoom = 15"),
    ("defaultZoom = 14", "defaultZoom = 15"),
    ("zoom = 14", "zoom = 15"),
):
    map_source = map_source.replace(old, new)
map_path.write_text(map_source)

# Small G-force reliability filter: smooth accepted samples and ignore isolated
# readings above 3 G rather than letting sensor spikes dominate the track peak.
replace_once(
    service_path,
    """        linearG = (sqrt((x * x + y * y + z * z).toDouble()) / SensorManager.GRAVITY_EARTH).coerceIn(0.0, 20.0)
        if (linearG > peakG) peakG = linearG""",
    """        val measuredG = sqrt((x * x + y * y + z * z).toDouble()) / SensorManager.GRAVITY_EARTH
        if (measuredG.isFinite() && measuredG in 0.0..3.0) {
            linearG = (linearG * 0.65 + measuredG * 0.35).coerceAtMost(3.0)
            if (linearG > peakG) peakG = linearG
        }""",
    "smooth G-force and discard implausible spikes",
)

# Keep friend sockets alive and detect dead connections; the existing 15-second
# reconnect scheduler and location update cadence remain unchanged.
replace_once(
    friend_path,
    "OkHttpClient.Builder().connectTimeout(12,TimeUnit.SECONDS).readTimeout(0,TimeUnit.MILLISECONDS).build()",
    "OkHttpClient.Builder().connectTimeout(12,TimeUnit.SECONDS).readTimeout(0,TimeUnit.MILLISECONDS).pingInterval(30,TimeUnit.SECONDS).build()",
    "enable lightweight websocket keepalive",
)

# The previous asynchronous-only disk-cache lookup has been removed. The
# original getCachedTile() reads disk cache synchronously, avoiding blank flashes
# when tiles are evicted from the bounded in-memory LRU cache.
print("Restored the original stable map tile cache lookup.")
PY

# Add a fixed 12-second replay controller to the existing full-screen track map.
python3 - "$PROJECT_DIR" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1])/"app/src/main/java/com/alpinelog/skitracker/MainActivity.kt"
s=p.read_text()
old='''        val info = text("${trackDate(track.startTimeMs)}  ·  ${Geo.formatDistance(track.stats.skiDistanceM)} skied", 15f, BLACK, true).apply {
            gravity = Gravity.CENTER
            background = rounded(0xEFFFFFFF.toInt(), 16)
            setPadding(dp(16), dp(12), dp(16), dp(12))
        }
        holder.addView(info, FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL).apply { bottomMargin = dp(24) + systemBottomInsetPx })'''
new='''        val replayPanel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(14), dp(10), dp(14), dp(10))
            background = rounded(0xEFFFFFFF.toInt(), 18)
            elevation = dp(6).toFloat()
        }
        val info = text("${trackDate(track.startTimeMs)}  ·  ${Geo.formatDistance(track.stats.skiDistanceM)} skied", 14f, BLACK, true).apply {
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, dp(4))
        }
        replayPanel.addView(info, LinearLayout.LayoutParams(-1, -2))
        val replayControls = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val playButton = text("▶", 18f, Color.WHITE, true).apply {
            gravity = Gravity.CENTER
            contentDescription = "Play track replay"
            background = rounded(RED, 50)
        }
        replayControls.addView(playButton, LinearLayout.LayoutParams(dp(44), dp(44)))
        val timeline = android.widget.SeekBar(this).apply {
            max = 12_000
            progress = 0
            contentDescription = "Track replay timeline"
            progressTintList = android.content.res.ColorStateList.valueOf(RED)
            thumbTintList = android.content.res.ColorStateList.valueOf(RED)
        }
        replayControls.addView(timeline, LinearLayout.LayoutParams(0, dp(42), 1f).apply {
            leftMargin = dp(10)
        })
        val replayTime = text("0.0 s / 12.0 s", 11f, MUTED, false).apply {
            gravity = Gravity.END or Gravity.CENTER_VERTICAL
            setPadding(dp(8), 0, 0, 0)
        }
        replayControls.addView(replayTime, LinearLayout.LayoutParams(dp(82), -2))
        replayPanel.addView(replayControls)
        holder.addView(replayPanel, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM).apply {
            setMargins(dp(16), 0, dp(16), dp(18) + systemBottomInsetPx)
        })

        val replayHandler = android.os.Handler(android.os.Looper.getMainLooper())
        var replayPlaying = false
        var replayPositionMs = 0
        var replayStartMs = 0L
        var replayStartOffsetMs = 0
        val replayPoints = track.points
        fun renderReplay(positionMs: Int) {
            if (replayPoints.isEmpty()) return
            val index = if (replayPoints.size <= 1) 0 else
                ((positionMs.coerceIn(0, 12_000) / 12_000.0) * (replayPoints.size - 1))
                    .toInt().coerceIn(0, replayPoints.lastIndex)
            map.showTrack(replayPoints.subList(0, index + 1), false)
            replayPoints[index].let { map.setLocation(it.latitude, it.longitude) }
            replayTime.text = String.format(Locale.US, "%.1f s / 12.0 s", positionMs / 1000.0)
        }
        lateinit var replayTicker: Runnable
        replayTicker = object : Runnable {
            override fun run() {
                if (!replayPlaying) return
                val elapsed = (android.os.SystemClock.uptimeMillis() - replayStartMs).toInt()
                val next = (replayStartOffsetMs + elapsed).coerceAtMost(12_000)
                replayPositionMs = next
                if (timeline.progress != next) timeline.progress = next
                renderReplay(next)
                if (next >= 12_000) {
                    replayPlaying = false
                    playButton.text = "↻"
                    playButton.contentDescription = "Replay track"
                } else replayHandler.postDelayed(this, 16L)
            }
        }
        fun pauseReplay() {
            replayPlaying = false
            replayHandler.removeCallbacks(replayTicker)
            playButton.text = "▶"
            playButton.contentDescription = "Play track replay"
        }
        playButton.setOnClickListener {
            if (replayPlaying) {
                pauseReplay()
            } else {
                if (replayPositionMs >= 12_000) {
                    replayPositionMs = 0
                    timeline.progress = 0
                    renderReplay(0)
                }
                replayPlaying = true
                replayStartOffsetMs = replayPositionMs
                replayStartMs = android.os.SystemClock.uptimeMillis()
                playButton.text = "Ⅱ"
                playButton.contentDescription = "Pause track replay"
                replayHandler.post(replayTicker)
            }
        }
        timeline.setOnSeekBarChangeListener(object : android.widget.SeekBar.OnSeekBarChangeListener {
            override fun onProgressChanged(seekBar: android.widget.SeekBar?, progress: Int, fromUser: Boolean) {
                if (fromUser) {
                    if (replayPlaying) pauseReplay()
                    replayPositionMs = progress
                    renderReplay(progress)
                }
            }
            override fun onStartTrackingTouch(seekBar: android.widget.SeekBar?) {
                if (replayPlaying) pauseReplay()
            }
            override fun onStopTrackingTouch(seekBar: android.widget.SeekBar?) { }
        })
        dialog.setOnDismissListener {
            replayPlaying = false
            replayHandler.removeCallbacks(replayTicker)
        }'''
if old not in s:
    raise SystemExit("Could not locate existing track-map info overlay for replay controls")
p.write_text(s.replace(old,new,1))
print("Added a 12-second track replay with play/pause, draggable timeline and moving position marker.")
PY

# Add locally persisted custom names to Records. Names are metadata keyed by the
# immutable track ID; they never alter filenames, timestamps, or the store's
# existing newest-first ordering.
python3 - "$PROJECT_DIR" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1])/"app/src/main/java/com/alpinelog/skitracker/MainActivity.kt"
s=p.read_text()

def replace_once(old, new, description):
    global s
    if old not in s:
        if new in s: return
        raise SystemExit("Could not apply track rename patch: "+description)
    s=s.replace(old,new,1)

replace_once(
    'details.addView(text(trackDate(track.startTimeMs), 16f, BLACK, true))',
    'details.addView(text(trackDisplayName(track), 16f, BLACK, true))',
    "show custom name in Records list",
)
replace_once(
    'contentDescription = "${trackDate(track.startTimeMs)}. Long press for export and delete options."',
    'contentDescription = "${trackDisplayName(track)}. Long press for rename, export or delete options."',
    "update track action accessibility hint",
)
replace_once(
    'private fun showTrackActions(track: SavedTrack) {\n        val actions = arrayOf("Export AlpineLog track (.ski)", "Export GPX (.gpx)", "Delete track")\n        val dialog = AlertDialog.Builder(this)\n            .setTitle(trackDate(track.startTimeMs))\n            .setItems(actions) { _, which ->\n                when (which) {\n                    0 -> exportNativeTrack(track)\n                    1 -> exportGpxTrack(track)\n                    2 -> confirmDeleteTrack(track)\n                }\n            }',
    'private fun showTrackActions(track: SavedTrack) {\n        val actions = arrayOf("Rename track", "Export AlpineLog track (.ski)", "Export GPX (.gpx)", "Delete track")\n        val dialog = AlertDialog.Builder(this)\n            .setTitle(trackDisplayName(track))\n            .setItems(actions) { _, which ->\n                when (which) {\n                    0 -> renameTrack(track)\n                    1 -> exportNativeTrack(track)\n                    2 -> exportGpxTrack(track)\n                    3 -> confirmDeleteTrack(track)\n                }\n            }',
    "add Rename to existing export/delete menu",
)
replace_once(
    '    private fun showTrackActions(track: SavedTrack) {',
    '''    private fun trackNames() = getSharedPreferences("track_names", MODE_PRIVATE)

    private fun trackDisplayName(track: SavedTrack): String =
        trackNames().getString(track.id, null)?.trim()?.takeIf { it.isNotEmpty() }
            ?: trackDate(track.startTimeMs)

    private fun renameTrack(track: SavedTrack) {
        val input = EditText(this).apply {
            setSingleLine(true)
            maxLines = 1
            filters = arrayOf(android.text.InputFilter.LengthFilter(48))
            setText(trackNames().getString(track.id, null) ?: "")
            hint = trackDate(track.startTimeMs)
            setSelection(text.length)
        }
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(22), dp(8), dp(22), 0)
            addView(input, LinearLayout.LayoutParams(-1, -2))
        }
        val dialog = AlertDialog.Builder(this)
            .setTitle("Rename track")
            .setView(container)
            .setPositiveButton("Save", null)
            .setNegativeButton("Cancel", null)
            .create()
        dialog.setOnShowListener {
            dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
                val name = input.text.toString().trim()
                if (name.isBlank()) {
                    input.error = "Enter a track name"
                    return@setOnClickListener
                }
                trackNames().edit().putString(track.id, name).apply()
                dialog.dismiss()
                renderScreen()
                Toast.makeText(this, "Track renamed", Toast.LENGTH_SHORT).show()
            }
        }
        dialog.show()
        dialog.window?.setBackgroundDrawable(rounded(Color.WHITE, 24))
    }

    private fun showTrackActions(track: SavedTrack) {''',
    "add persistent rename dialog helpers",
)
p.write_text(s)
print("Added persistent track names, rename dialog and Records list display. The store's timestamp-based ordering is untouched.")
PY
