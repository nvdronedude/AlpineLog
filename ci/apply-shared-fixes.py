#!/usr/bin/env python3
"""Apply fixes shared by the AlpineTrack stable and experimental Android builds."""
from pathlib import Path
import sys

if len(sys.argv) != 2:
    raise SystemExit("Usage: apply_shared_fixes.py <prepared-project-dir>")
root = Path(sys.argv[1]) / "app/src/main/java/com/alpinelog/skitracker"


def patch(name, replacements):
    path = root / name
    source = path.read_text(encoding="utf-8")
    for old, new, description, optional in replacements:
        if new in source:
            continue
        count = source.count(old)
        if optional and count == 0:
            continue
        if count != 1:
            raise SystemExit(f"Expected one target for {description} in {path}, found {count}")
        source = source.replace(old, new, 1)
    path.write_text(source, encoding="utf-8")


patch("TrackStore.kt", [
    ("""            count++
            if (count % 6 == 0) flushDurably()""",
     """            count++
            // Publish the newest sample for live stats; force a durable sync every ~15 seconds.
            out.flush()
            if (count % 3 == 0) flushDurably()""", "live point flush/checkpoint", False),
    ("""    fun recoverInterrupted() {
        dir.listFiles()?.filter { it.extension == "part" }?.forEach { part ->
            val target = File(dir, part.nameWithoutExtension + ".ski")
            try {
                if (part.length() >= HEADER_BYTES + POINT_BYTES) {
                    compress(part, target)
                }
                part.delete()
            } catch (_: Exception) { }
        }
    }""",
     """    /** Finalizes interrupted recordings, but never touches the currently active writer. */
    @Synchronized fun recoverInterrupted(excludeTrackId: String? = null) {
        val parts = dir.listFiles()?.filter {
            it.isFile && it.extension == "part" && it.nameWithoutExtension != excludeTrackId
        } ?: return
        parts.forEach { part ->
            try {
                if (part.length() < HEADER_BYTES + POINT_BYTES) {
                    part.delete()
                    return@forEach
                }
                val parsed = readTrack(part, compressed = false)
                if (parsed == null || parsed.points.isEmpty()) {
                    part.delete()
                    return@forEach
                }
                val target = File(dir, part.nameWithoutExtension + ".ski")
                // Prefer an already-valid completed copy over an orphaned duplicate .part file.
                if (target.isFile && readTrack(target) != null) {
                    part.delete()
                    return@forEach
                }
                compress(part, target)
                if (readTrack(target) != null) part.delete()
            } catch (_: Exception) {
                // Keep the checkpoint file so a later launch can retry recovery.
            }
        }
    }""", "safe interrupted-track recovery", False),
])

patch("TrackingService.kt", [
    ("""        when (intent?.action) {
            ACTION_STOP -> { stopAndSave(); return START_NOT_STICKY }
            ACTION_SET_ACTIVITY -> {
                val code = intent.getIntExtra(EXTRA_ACTIVITY, -1)
                manualActivity = if (code < 0) null else ActivityKind.from(code)
                prefs.edit().putInt("manual_activity", code).apply()
                return START_STICKY
            }
            else -> startTracking()
        }
        return START_STICKY""",
     """        when (intent?.action) {
            ACTION_STOP -> { stopAndSave(); return START_NOT_STICKY }
            ACTION_SET_ACTIVITY -> {
                val code = intent.getIntExtra(EXTRA_ACTIVITY, -1)
                manualActivity = if (code < 0) null else ActivityKind.from(code)
                prefs.edit().putInt("manual_activity", code).apply()
                return START_NOT_STICKY
            }
            else -> startTracking()
        }
        // Never start a fresh recording from a null intent after Android killed the process.
        // The last durable checkpoint is recovered as a saved track the next time the app opens.
        return START_NOT_STICKY""", "do not restart service with a new track", False),
    ("""        running.set(true)
""",
     """        running.set(true)
        isRunningInProcess = true
""", "service process-state marker", False),
    ("""    private fun stopAndSave() {
        if (!running.getAndSet(false)) { stopSelf(); return }""",
     """    private fun stopAndSave() {
        if (!running.getAndSet(false)) { isRunningInProcess = false; stopSelf(); return }
        isRunningInProcess = false""", "service stop state", False),
    ("""    override fun onDestroy() {
        liftRefreshExecutor.shutdownNow()
        if (running.getAndSet(false)) {""",
     """    override fun onDestroy() {
        liftRefreshExecutor.shutdownNow()
        isRunningInProcess = false
        if (running.getAndSet(false)) {""", "service destroy state", False),
    ("""        const val PREFS = "alpinelog_state"
        private const val CHANNEL_ID = "ski_tracking""",
     """        const val PREFS = "alpinelog_state"
        @Volatile private var isRunningInProcess = false
        fun isRunningInProcess(): Boolean = isRunningInProcess
        private const val CHANNEL_ID = "ski_tracking""", "service liveness accessor", False),
])

patch("MainActivity.kt", [
    ("""        store = TrackStore(this)
        store.recoverInterrupted()
        lifts = LiftRepository(this)""",
     """        store = TrackStore(this)
        val serviceAlive = TrackingService.isRunningInProcess()
        val activeTrackId = prefs.getString("track_id", null)
        // Do not compress a .part file that is still being written by the foreground service.
        runCatching { store.recoverInterrupted(if (serviceAlive) activeTrackId else null) }
        // If the process was killed, no service remains; recover its checkpoint as a saved track.
        if (!serviceAlive && prefs.getBoolean("active", false)) {
            prefs.edit().putBoolean("active", false).putInt("manual_activity", -1).apply()
        }
        lifts = LiftRepository(this)""", "safe activity startup recovery", False),
    ("""        titleView = text(if (selectedTrackId == null) "Today's track" else trackDate(currentTrack?.startTimeMs ?: 0L), 20f, BLACK, true)""",
     """        titleView = text(currentTrack?.let { track -> if (selectedTrackId == null && android.text.format.DateUtils.isToday(track.startTimeMs)) "Today's track" else trackDate(track.startTimeMs) } ?: "No track yet", 20f, BLACK, true)""", "initial track date title", False),
    ('''                title.text = if (selectedTrackId == null) "Today's track" else currentTrack?.let { trackDate(it.startTimeMs) } ?: "Track stats"''',
     '''                title.text = currentTrack?.let { track -> if (selectedTrackId == null && android.text.format.DateUtils.isToday(track.startTimeMs)) "Today's track" else trackDate(track.startTimeMs) } ?: "No track yet"''', "live track date title", False),
    ('''sec<3600 -> "Updated ${sec/60} min ago"; else -> "Last update ${SimpleDateFormat("HH:mm",Locale.getDefault()).format(Date(f.updated))}"''',
     '''sec<3600 -> "Updated ${sec/60} min ago"; sec<86_400 -> "Last update ${SimpleDateFormat("HH:mm",Locale.getDefault()).format(Date(f.updated))}"; else -> "More than a day ago"''', "friend update age", True),
    ("""        val content = LinearLayout(this).apply { tag = "history_content"; orientation = LinearLayout.VERTICAL; setPadding(dp(16), dp(24), dp(16), dp(22)) }""",
     """        val content = LinearLayout(this).apply { tag = "history_content"; orientation = LinearLayout.VERTICAL; setPadding(dp(16), dp(24), dp(16), dp(92) + systemBottomInsetPx) }""", "Records bottom scroll padding", False),
    ("""            (view as? LinearLayout)?.setPadding(dp(16), dp(24) + systemTopInsetPx, dp(16), dp(22) + systemBottomInsetPx)""",
     """            (view as? LinearLayout)?.setPadding(dp(16), dp(24) + systemTopInsetPx, dp(16), dp(92) + systemBottomInsetPx)""", "Records inset-aware padding", False),
    ("""                    Geo.distance(it.first.startLat, it.first.startLon, run.startLat, run.startLon) < 100.0 &&
                        Geo.distance(it.first.endLat, it.first.endLon, run.endLat, run.endLon) < 100.0""",
     """                    Geo.distance(it.first.startLat, it.first.startLon, run.startLat, run.startLon) < 115.0 &&
                        Geo.distance(it.first.endLat, it.first.endLon, run.endLat, run.endLon) < 115.0""", "repeated-run GPS tolerance", False),
    ("""        holder.addView(replayPanel, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM).apply {
            setMargins(dp(16), 0, dp(16), dp(18) + systemBottomInsetPx)
        })

        val replayHandler""",
     """        holder.addView(replayPanel, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM).apply {
            setMargins(dp(16), 0, dp(16), dp(18) + systemBottomInsetPx)
        })

        val speedBadge = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(Color.WHITE) }
            elevation = dp(6).toFloat()
            contentDescription = "Replay speed"
        }
        val speedValue = text("0", 22f, BLACK, true).apply {
            gravity = Gravity.CENTER
            maxLines = 1
            includeFontPadding = false
            setAutoSizeTextTypeUniformWithConfiguration(13, 22, 1, android.util.TypedValue.COMPLEX_UNIT_SP)
        }
        speedBadge.addView(speedValue, LinearLayout.LayoutParams(-1, dp(36)))
        speedBadge.addView(text("km/h", 9f, MUTED, true).apply { gravity = Gravity.CENTER; includeFontPadding = false },
            LinearLayout.LayoutParams(-1, dp(15)))
        holder.addView(speedBadge, FrameLayout.LayoutParams(dp(68), dp(68), Gravity.BOTTOM or Gravity.END).apply {
            setMargins(0, 0, dp(22), dp(116) + systemBottomInsetPx)
        })

        val replayHandler""", "replay speed overlay", False),
    ("""            map.showTrack(replayPoints.subList(0, index + 1), false)
            replayPoints[index].let { map.setLocation(it.latitude, it.longitude) }
            replayTime.text = String.format(Locale.US, "%.1f s / 12.0 s", positionMs / 1000.0)""",
     """            map.showTrack(replayPoints.subList(0, index + 1), false)
            replayPoints[index].let { point ->
                map.setLocation(point.latitude, point.longitude)
                val speedKmh = (point.speed * 3.6).toInt().let {
                    val fractional = point.speed * 3.6 - it
                    if (fractional >= 0.5) it + 1 else it
                }.coerceIn(0, 999)
                speedValue.text = speedKmh.toString()
                speedBadge.contentDescription = "$speedKmh kilometres per hour at replay point"
            }
            replayTime.text = SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(replayPoints[index].timeMs))""", "replay speed and GPS clock label", False),
])

patch("OsmMapView.kt", [
    ("""        color = RED; style = Paint.Style.STROKE; strokeWidth = dp(2.2f)
        pathEffect = DashPathEffect(floatArrayOf(dp(5f), dp(4f)), 0f)""",
     """        color = RED; style = Paint.Style.STROKE; strokeWidth = dp(3.0f)
        pathEffect = DashPathEffect(floatArrayOf(dp(6f), dp(4f)), 0f)""", "lift line readability", False),
    ("""        color = RED; style = Paint.Style.STROKE; strokeWidth = dp(3f)""",
     """        color = RED; style = Paint.Style.STROKE; strokeWidth = dp(4f)""", "ski line readability", False),
    ("""        color = 0xFF8A8A8A.toInt(); style = Paint.Style.STROKE; strokeWidth = dp(2.5f)""",
     """        color = 0xFF8A8A8A.toInt(); style = Paint.Style.STROKE; strokeWidth = dp(3.3f)""", "other line readability", False),
    ("""    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFF444444.toInt(); textSize = dp(9f) }""",
     """    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFF333333.toInt(); textSize = dp(11f); typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL) }""", "map attribution readability", False),
    ("""        canvas.drawText(attribution, width - dp(if (style == Style.TERRAIN) 178f else if (drawPistes) 252f else 152f), height - dp(7f), textPaint)""",
     """        canvas.drawText(attribution, width - dp(8f) - textPaint.measureText(attribution), height - dp(8f), textPaint)""", "map attribution alignment", False),
    ("""        canvas.drawCircle(x, y, dp(9f), haloPaint)
        canvas.drawCircle(x, y, dp(6f), dotPaint)""",
     """        canvas.drawCircle(x, y, dp(12f), haloPaint)
        canvas.drawCircle(x, y, dp(8f), dotPaint)""", "live location marker size", False),
    ("""            if(x < -dp(24f) || y < -dp(32f) || x > width+dp(24f) || y > height+dp(24f)) return@forEach""",
     """            if(x < -dp(30f) || y < -dp(38f) || x > width+dp(30f) || y > height+dp(30f)) return@forEach""", "friend marker clipping", True),
    ("""            val pin=Path().apply { moveTo(x-dp(5f),y+dp(2f)); lineTo(x,y+dp(13f)); lineTo(x+dp(5f),y+dp(2f)); close() }
            canvas.drawPath(pin,haloPaint); canvas.drawCircle(x,y,dp(10f),haloPaint); canvas.drawPath(pin,paint); canvas.drawCircle(x,y,dp(7f),paint)
            canvas.drawCircle(x,y,dp(2.5f),haloPaint)""",
     """            val pin=Path().apply { moveTo(x-dp(6f),y+dp(2f)); lineTo(x,y+dp(17f)); lineTo(x+dp(6f),y+dp(2f)); close() }
            canvas.drawPath(pin,haloPaint); canvas.drawCircle(x,y,dp(12f),haloPaint); canvas.drawPath(pin,paint); canvas.drawCircle(x,y,dp(8.5f),paint)
            canvas.drawCircle(x,y,dp(3.2f),haloPaint)""", "friend marker size", True),
    ("""            val label=Paint(Paint.ANTI_ALIAS_FLAG).apply { color=Color.BLACK; textSize=dp(13f); typeface=Typeface.create("sans-serif-medium",Typeface.BOLD) }
            val tw=label.measureText(name); val left=(pos.first-tw/2-dp(9f)).coerceIn(dp(4f),width-tw-dp(22f)); val top=(pos.second-dp(38f)).coerceAtLeast(dp(6f))
            canvas.drawRoundRect(left,top,left+tw+dp(18f),top+dp(27f),dp(8f),dp(8f),paint)
            canvas.drawText(name,left+dp(9f),top+dp(18f),label)""",
     """            val label=Paint(Paint.ANTI_ALIAS_FLAG).apply { color=Color.BLACK; textSize=dp(15f); typeface=Typeface.create("sans-serif-medium",Typeface.BOLD) }
            val tw=label.measureText(name); val left=(pos.first-tw/2-dp(10f)).coerceIn(dp(4f),width-tw-dp(24f)); val top=(pos.second-dp(43f)).coerceAtLeast(dp(6f))
            canvas.drawRoundRect(left,top,left+tw+dp(20f),top+dp(31f),dp(9f),dp(9f),paint)
            canvas.drawText(name,left+dp(10f),top+dp(21f),label)""", "friend label size", True),
])



# Additional stat-card, replay and map rendering refinements.
patch("MainActivity.kt", [
    ("""    private var showTotals = false""",
     """    private var showTotals = false
    private var statcardModeDescription: TextView? = null""", "stat-card mode description view", False),
    ("""        val toggle = text(if (showTotals) "Σ" else "S", 19f, Color.WHITE, true).apply {""",
     """        val toggle = text(if (showTotals) "S" else "Σ", 19f, Color.WHITE, true).apply {""", "stat-card toggle shows the alternate mode", False),
    ("""                text = if (showTotals) "Σ" else "S" """.rstrip(),
     """                text = if (showTotals) "S" else "Σ" """.rstrip(), "stat-card toggle icon stays in sync", False),
    ("""        val description = text(if (showTotals) "Showing all movement" else "Showing skiing only · tap Σ for total", 13f, MUTED, false).apply { setPadding(0, dp(5), 0, dp(9)) }
        card.addView(description)""",
     """        val description = text("", 13f, MUTED, false).apply { setPadding(0, dp(5), 0, dp(9)) }
        statcardModeDescription = description
        card.addView(description)""", "stat-card mode description binding", False),
    ("""        val repeated = currentTrack?.let { fastestRepeatedRun(listOf(it)) }""",
     """        val repeated = currentTrack?.let { fastestRepeatedRun(listOf(it)) }
        val modeText = if (showTotals) "Showing all movement · tap S for skiing only" else "Showing skiing only · tap Σ for total"
        statcardModeDescription?.text = "$modeText · ${stats.runs.size} runs" """.rstrip(),
     "live stat-card mode and run count", False),
    ("""            post { offsetTrackViewUp(62f * resources.displayMetrics.density) }""",
     """            post { offsetTrackViewUp(90f * resources.displayMetrics.density) }""", "raise track map above stats card", False),
])

patch("OsmMapView.kt", [
    ("""    private val requested = HashSet<String>()""",
     """    private val requested = HashSet<String>()
    private var lastTileCacheTrimAt = 0L""", "tile cache maintenance timestamp", False),
    ("""        drawBaseTiles(canvas)
        if (drawPistes) drawPisteTiles(canvas)""",
     """        val tiles = visibleTiles()
        drawBaseTiles(canvas, tiles)
        if (drawPistes) drawPisteTiles(canvas, tiles)""", "reuse visible tiles within frame", False),
    ("""    private fun drawBaseTiles(canvas: Canvas) {
        tilePaint.colorFilter = transform
        visibleTiles().forEach { tile ->""",
     """    private fun drawBaseTiles(canvas: Canvas, tiles: List<VisibleTile>) {
        tilePaint.colorFilter = transform
        tiles.forEach { tile ->""", "reuse base visible tile list", False),
    ("""    private fun drawPisteTiles(canvas: Canvas) {
        if (zoom < 9) return
        visibleTiles().forEach { tile ->""",
     """    private fun drawPisteTiles(canvas: Canvas, tiles: List<VisibleTile>) {
        if (zoom < 9) return
        tiles.forEach { tile ->""", "reuse piste visible tile list", False),
    ("""    private fun visibleTiles(): List<VisibleTile> {
        val z = zoom
        val n = 1 shl z
        val c = worldPixel(centerLat, centerLon, z)
        val left = floor((c.first - width / 2.0) / TILE).toInt()
        val right = floor((c.first + width / 2.0) / TILE).toInt()
        val top = floor((c.second - height / 2.0) / TILE).toInt()
        val bottom = floor((c.second + height / 2.0) / TILE).toInt()
        val result = mutableListOf<VisibleTile>()
        for (tx in left..right) for (ty in top..bottom) {
            if (ty !in 0 until n) continue
            val x = ((tx % n) + n) % n
            result += VisibleTile(z, x, ty, (tx * TILE - c.first + width / 2.0).toFloat(), (ty * TILE - c.second + height / 2.0).toFloat())
        }
        return result
    }""",
     """    private fun visibleTiles(): List<VisibleTile> {
        // Request the previous raster zoom level, then draw each tile at 2x its
        // normal size. This enlarges baked-in labels and map details while keeping
        // the geographic area in view unchanged. Fewer tiles are needed per frame.
        val tileScale = 2.0
        val z = (zoom - 1).coerceAtLeast(0)
        val n = 1 shl z
        val c = worldPixel(centerLat, centerLon, z)
        val halfWidth = width / (2.0 * tileScale)
        val halfHeight = height / (2.0 * tileScale)
        val left = floor((c.first - halfWidth) / TILE).toInt()
        val right = floor((c.first + halfWidth) / TILE).toInt()
        val top = floor((c.second - halfHeight) / TILE).toInt()
        val bottom = floor((c.second + halfHeight) / TILE).toInt()
        val result = mutableListOf<VisibleTile>()
        for (tx in left..right) for (ty in top..bottom) {
            if (ty !in 0 until n) continue
            val x = ((tx % n) + n) % n
            val leftPx = ((tx * TILE - c.first) * tileScale + width / 2.0).toFloat()
            val topPx = ((ty * TILE - c.second) * tileScale + height / 2.0).toFloat()
            result += VisibleTile(z, x, ty, leftPx, topPx, (TILE * tileScale).toFloat())
        }
        return result
    }""", "enlarge raster tiles while preserving map coverage", False),
    ("""    private data class VisibleTile(val z: Int, val x: Int, val y: Int, val left: Float, val top: Float)""",
     """    private data class VisibleTile(val z: Int, val x: Int, val y: Int, val left: Float, val top: Float, val drawSize: Float)""", "raster tile draw size", False),
    ("""            val rect = RectF(tile.left, tile.top, tile.left + TILE, tile.top + TILE)""",
     """            val rect = RectF(tile.left, tile.top, tile.left + tile.drawSize, tile.top + tile.drawSize)""", "enlarged base tile drawing", False),
    ("""            if (bitmap != null) canvas.drawBitmap(bitmap, null, RectF(tile.left, tile.top, tile.left + TILE, tile.top + TILE), pistePaint)""",
     """            if (bitmap != null) canvas.drawBitmap(bitmap, null, RectF(tile.left, tile.top, tile.left + tile.drawSize, tile.top + tile.drawSize), pistePaint)""", "enlarged piste tile drawing", False),
    ("""    private fun drawPisteTiles(canvas: Canvas, tiles: List<VisibleTile>) {
        if (zoom < 9) return
        tiles.forEach { tile ->""",
     """    private fun drawPisteTiles(canvas: Canvas, tiles: List<VisibleTile>) {
        if (zoom < 10) return
        tiles.forEach { tile ->""", "piste source zoom minimum after raster scaling", False),
    ("""    private fun getCachedTile(key: String): Bitmap? {
        memory.get(key)?.let { return it }
        val file = tileFile(key)
        if (!file.exists()) return null
        return try { BitmapFactory.decodeFile(file.absolutePath)?.also { memory.put(key, it) } } catch (_: Exception) { null }
    }""",
     """    private fun getCachedTile(key: String): Bitmap? {
        memory.get(key)?.let { return it }
        val file = tileFile(key)
        if (!file.exists()) return null
        return try { BitmapFactory.decodeFile(file.absolutePath)?.also { memory.put(key, it) } } catch (_: Exception) { null }
    }""", "preserve synchronous disk cache hits to avoid blank tile flashes", False),
    ("""    private fun fetchTile(key: String, url: String): Bitmap? {
        if (!networkAllowed()) return null
        val file = tileFile(key)
        val meta = metaFile(key)
        val now = System.currentTimeMillis()
        val metadata = if (meta.exists()) meta.readLines() else emptyList()
        val expires = metadata.getOrNull(0)?.toLongOrNull() ?: 0L
        if (file.exists() && expires > now) return BitmapFactory.decodeFile(file.absolutePath)
        val connection = URL(url).openConnection() as HttpURLConnection""",
     """    private fun fetchTile(key: String, url: String): Bitmap? {
        if (!networkAllowed()) return null
        val file = tileFile(key)
        val meta = metaFile(key)
        val now = System.currentTimeMillis()
        val metadata = if (meta.exists()) meta.readLines() else emptyList()
        val expires = metadata.getOrNull(0)?.toLongOrNull() ?: 0L
        if (file.exists() && expires > now) return BitmapFactory.decodeFile(file.absolutePath)
        val connection = URL(url).openConnection() as HttpURLConnection""", "preserve existing tile request behaviour", False),
    ("""                return BitmapFactory.decodeFile(file.absolutePath)
            }
            if (code !in 200..299) return null""",
     """                return BitmapFactory.decodeFile(file.absolutePath)
            }
            if (code !in 200..299) return null""", "preserve existing HTTP 304 handling", False),
    ("""    private fun trimTileCache() {
        try {
            val files = tileDir.listFiles()?.filter { it.extension == "png" } ?: return""",
     """    @Synchronized private fun trimTileCache() {
        val now = System.currentTimeMillis()
        // Download workers can finish several tiles together. Scan/sort the cache at most
        // once every five minutes instead of once for every downloaded tile.
        if (now - lastTileCacheTrimAt < 5L * 60L * 1000L) return
        lastTileCacheTrimAt = now
        try {
            val files = tileDir.listFiles()?.filter { it.extension == "png" } ?: return""", "throttle tile cache scans", False),
])

# The bottom Track tab already uses the monochrome ic_nav_map asset. Reserve
# the new red play icon for actions that open the 12-second replay view.
project = Path(sys.argv[1])
main_path = project / "app/src/main/java/com/alpinelog/skitracker/MainActivity.kt"
main = main_path.read_text(encoding="utf-8")
main = main.replace("setImageResource(R.drawable.ic_map)", "setImageResource(R.drawable.ic_replay)")
main = main.replace(
    """            setImageResource(R.drawable.ic_replay)
            background = rounded(0xFFF7E5E5.toInt(), 16)
            setPadding(dp(10), dp(10), dp(10), dp(10))""",
    """            setImageResource(R.drawable.ic_replay)
            background = null
            setPadding(0, 0, 0, 0)"""
)
main_path.write_text(main, encoding="utf-8")

drawable = project / "app/src/main/res/drawable"
drawable.mkdir(parents=True, exist_ok=True)
(drawable / "ic_replay.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="36dp"
    android:height="36dp"
    android:viewportWidth="24"
    android:viewportHeight="24">
    <path android:fillColor="#FFE32636"
        android:pathData="M12,1 C5.925,1 1,5.925 1,12 C1,18.075 5.925,23 12,23 C18.075,23 23,18.075 23,12 C23,5.925 18.075,1 12,1 Z" />
    <path android:fillColor="#FFFFFFFF"
        android:pathData="M9,6.6 L18,12 L9,17.4 Z" />
</vector>
""", encoding="utf-8")

# Match the rounded visual treatment of the rest of the app for the final
# destructive confirmation, after the system dialog has been shown.
start = main.find("private fun confirmDeleteTrack(track: SavedTrack)")
if start >= 0:
    next_method = main.find("\n    private fun ", start + 1)
    if next_method < 0:
        next_method = len(main)
    block = main[start:next_method]
    if "setBackgroundDrawable(rounded(Color.WHITE, 24))" not in block:
        show_pos = block.find(".show()")
        if show_pos >= 0:
            block = block[:show_pos] + ".show().apply { window?.setBackgroundDrawable(rounded(Color.WHITE, 24)) }" + block[show_pos+7:]
            main = main[:start] + block + main[next_method:]
            main_path.write_text(main, encoding="utf-8")
elif "confirmDeleteTrack(track: SavedTrack)" not in main:
    raise SystemExit("Could not locate delete confirmation dialog to round its corners")

print("Applied map cache/rendering, stat-card, replay icon/time and dialog refinements.")

print("Applied shared tracking recovery, live-stat, replay, map, Records, and run-matching fixes.")


# Final cross-variant UI consistency and statcard-only run counting.
# This runs after the Friends overlay is applied, so stable and sharing builds
# receive the same weather/replay/statcard presentation.
import re

main_path = root / "MainActivity.kt"
main = main_path.read_text(encoding="utf-8")

def replace_exact(source, old, new, description):
    count = source.count(old)
    if count == 0 and new in source:
        return source
    if count != 1:
        raise SystemExit(f"Expected one target for {description}, found {count}")
    return source.replace(old, new, 1)

# Keep the clear/sunny icon identical in both APK variants. Use text glyphs,
# not the emoji returned by older weather-icon mappings.
weather_pattern = r"(?ms)^        val weatherIcon = .*?(?=^        val wind =)"
weather_matches = list(re.finditer(weather_pattern, main))
if len(weather_matches) != 1:
    raise SystemExit(f"Could not uniquely locate weather icon mapping: {len(weather_matches)}")
weather_block = """        val weatherIcon = weather?.let {
            when (it.weatherCode) {
                0 -> "☀︎"
                1, 2 -> "⛅︎"
                3 -> "☁︎"
                45, 48 -> "≋"
                in 51..67, in 80..82 -> "☂︎"
                in 71..77, in 85..86 -> "❄︎"
                in 95..99 -> "ϟ"
                else -> "☁︎"
            }
        } ?: "☁︎"
"""
m = weather_matches[0]
main = main[:m.start()] + weather_block + main[m.end():]

# The progress bar remains 12 seconds long, but its label always shows the
# wall-clock time of the current/first GPS point, including before playback.
main = replace_exact(
    main,
    'val replayTime = text("0.0 s / 12.0 s", 11f, MUTED, false).apply {',
    'val replayTime = text(SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(track.points.firstOrNull()?.timeMs ?: track.startTimeMs)), 11f, MUTED, false).apply {',
    "initial replay GPS time label",
)

# Nudge the play glyph up slightly to visually centre it in its red circle.
play_anchor = '''        val playButton = text("▶", 18f, Color.WHITE, true).apply {
            gravity = Gravity.CENTER
'''
play_replacement = '''        val playButton = text("▶", 18f, Color.WHITE, true).apply {
            gravity = Gravity.CENTER
            includeFontPadding = false
            translationY = -dp(2).toFloat()
'''
main = replace_exact(main, play_anchor, play_replacement, "replay play-button centring")

# Use the same red play control on the track-statcard and Records entry point.
main = main.replace("setImageResource(R.drawable.ic_map)", "setImageResource(R.drawable.ic_replay)")
main = main.replace(
    """            setImageResource(R.drawable.ic_replay)
            background = rounded(0xFFF7E5E5.toInt(), 16)
            setPadding(dp(10), dp(10), dp(10), dp(10))""",
    """            setImageResource(R.drawable.ic_replay)
            background = null
            setPadding(0, 0, 0, 0)""",
)
main = replace_exact(
    main,
    "header.addView(mapButton)",
    "header.addView(mapButton, LinearLayout.LayoutParams(dp(42), dp(42)))",
    "42dp statcard replay button",
)

# The S/Σ control is 42dp. Match the replay image's intrinsic size as well.
drawable = Path(sys.argv[1]) / "app/src/main/res/drawable"
replay_icon = drawable / "ic_replay.xml"
if not replay_icon.is_file():
    raise SystemExit("Replay icon drawable is missing")
icon_source = replay_icon.read_text(encoding="utf-8")
icon_source = icon_source.replace('android:width="36dp"', 'android:width="42dp"')
icon_source = icon_source.replace('android:height="36dp"', 'android:height="42dp"')
replay_icon.write_text(icon_source, encoding="utf-8")

# Move the run count into the statcard title. Keep the skiing/total explanation
# separate and calculate this display-only count from raw activity points.
main = replace_exact(
    main,
    "    private var statcardModeDescription: TextView? = null",
    "    private var statcardModeDescription: TextView? = null\n    private var statcardTitleView: TextView? = null",
    "statcard title view",
)
main = replace_exact(
    main,
    '        cardTop.addView(text("TRACK STATS", 13f, MUTED, true), LinearLayout.LayoutParams(0, -2, 1f))',
    '''        val statcardTitle = text("TRACK STATS", 13f, MUTED, true)
        statcardTitleView = statcardTitle
        cardTop.addView(statcardTitle, LinearLayout.LayoutParams(0, -2, 1f))''',
    "statcard title binding",
)
main = replace_exact(
    main,
    'statcardModeDescription?.text = "$modeText · ${stats.runs.size} runs"',
    "statcardModeDescription?.text = modeText",
    "separate run count from mode description",
)
run_helper = '''    private fun statcardRunCount(track: SavedTrack?): Int {
        val points = track?.points ?: return 0
        var count = 0
        var inSkiRun = false
        var lastSkiPointTimeMs: Long? = null
        var pauseStartedAt: Long? = null
        var pauseIsWaitOnly = true
        for (point in points) {
            if (point.activity == ActivityKind.SKI) {
                if (!inSkiRun) {
                    val pauseMs = pauseStartedAt?.let { (point.timeMs - it).coerceAtLeast(0L) }
                    // Measure from the last ski sample, so GPS sampling gaps do not shorten a stop.
                    // Merge only short WAIT intervals; even a short LIFT/WALK is a new descent.
                    val isShortWait = pauseStartedAt != null &&
                        pauseIsWaitOnly && pauseMs != null && pauseMs <= 120_000L
                    if (count == 0 || !isShortWait) count++
                    inSkiRun = true
                    pauseStartedAt = null
                    pauseIsWaitOnly = true
                }
                lastSkiPointTimeMs = point.timeMs
            } else if (inSkiRun) {
                inSkiRun = false
                pauseStartedAt = lastSkiPointTimeMs ?: point.timeMs
                pauseIsWaitOnly = point.activity == ActivityKind.WAIT
            } else if (pauseStartedAt != null && point.activity != ActivityKind.WAIT) {
                pauseIsWaitOnly = false
            }
        }
        return count
    }

'''
main = replace_exact(
    main,
    "    private fun updateMetricValues() {",
    run_helper + "    private fun updateMetricValues() {",
    "display-only short-stop run counter",
)
main = replace_exact(
    main,
    "        val stats = currentTrack?.stats ?: TrackStats()",
    "        val stats = currentTrack?.stats ?: TrackStats()\n        statcardTitleView?.text = \"TRACK STATS · ${statcardRunCount(currentTrack)} RUNS\"",
    "run count next to statcard title",
)
main_path.write_text(main, encoding="utf-8")

# The sharing overlay supplies FriendManager.kt only in the experimental build.
# Keep friend locations (and their tap targets) restricted to home-map mode.
friend_manager = root / "FriendManager.kt"
if friend_manager.is_file():
    map_path = root / "OsmMapView.kt"
    map_source = map_path.read_text(encoding="utf-8")
    map_source = replace_exact(
        map_source,
        "        drawFriendLocations(canvas)",
        "        if (!drawTrack) drawFriendLocations(canvas)",
        "draw friend locations only on home map",
    )
    map_source = replace_exact(
        map_source,
        "            val hit=friendLocations.firstOrNull { f ->",
        "            val hit = if (drawTrack) null else friendLocations.firstOrNull { f ->",
        "friend hit testing only on home map",
    )
    map_path.write_text(map_source, encoding="utf-8")

# Keep the navigation Track icon as the former folded map/pin pictogram,
# monochrome and without a background. The replay icon is now separate.
(drawable / "ic_nav_map.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="27dp" android:height="27dp"
    android:viewportWidth="24" android:viewportHeight="24">
    <path android:fillColor="#00000000" android:strokeColor="#FF171717"
        android:strokeWidth="1.8" android:strokeLineJoin="round" android:strokeLineCap="round"
        android:pathData="M2.5,6.5 L8,3.5 L16,6.5 L21.5,3.5 L21.5,17.5 L16,20.5 L8,17.5 L2.5,20.5 Z" />
    <path android:fillColor="#00000000" android:strokeColor="#FF171717"
        android:strokeWidth="1.6" android:pathData="M8,3.5 L8,17.5 M16,6.5 L16,20.5" />
    <path android:fillColor="#FF171717"
        android:pathData="M12,7 C9.8,7 8.5,8.6 8.5,10.5 C8.5,13.2 12,16 12,16 C12,16 15.5,13.2 15.5,10.5 C15.5,8.6 14.2,7 12,7 Z" />
    <path android:fillColor="#FFFFFFFF"
        android:pathData="M12,9 C11.2,9 10.6,9.6 10.6,10.4 C10.6,11.2 11.2,11.8 12,11.8 C12.8,11.8 13.4,11.2 13.4,10.4 C13.4,9.6 12.8,9 12,9 Z" />
</vector>
""", encoding="utf-8")

print("Applied cross-variant weather, replay, statcard-run and Friends map-scope fixes.")
