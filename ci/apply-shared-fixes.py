function content(value) {
    const iterate =
      typeof value === "string" ? undefined : value?.[iteratorKey];
    if (typeof iterate !== "function") {
      return emitBlock(value);
    }

    // Reuse the method from a potentially stateful getter, with its original
    // receiver. The for-of loop closes the iterator if the host rejects a block.
    const blocks = { [iteratorKey]: () => apply(iterate, value, []) };
    for (const block of blocks) {
      emitBlock(block);
    }
  }

# Final UI correction pass. Keep these patches after every earlier shared
# patch so the stable and Friends builds receive identical, final controls.
from pathlib import Path
import re

main_path = Path(sys.argv[1]) / "app/src/main/java/com/alpinelog/skitracker/MainActivity.kt"
main = main_path.read_text(encoding="utf-8")


def final_replace(old, new, description):
    global main
    if old not in main:
        if new in main:
            return
        raise SystemExit("Could not apply final UI fix: " + description)
    main = main.replace(old, new, 1)


# Use the actual replay vector as the button artwork. The previous TextView
# glyph was nudged upwards and clipped by its 44dp parent on some font scales.
old_play_button = """        val playButton = text("▶", 18f, Color.WHITE, true).apply {
            gravity = Gravity.CENTER
            includeFontPadding = false
            translationY = -dp(2).toFloat()
            contentDescription = "Play track replay"
            background = rounded(RED, 50)
        }"""
new_play_button = """        val playButton = text("", 1f, Color.TRANSPARENT, true).apply {
            gravity = Gravity.CENTER
            includeFontPadding = false
            setPadding(0, 0, 0, 0)
            contentDescription = "Play track replay"
            background = getDrawable(R.drawable.ic_replay)
        }"""
final_replace(old_play_button, new_play_button, "replay play button artwork")
for old_glyph in ('playButton.text = "↻"', 'playButton.text = "▶"', 'playButton.text = "Ⅱ"'):
    main = main.replace(old_glyph, 'playButton.text = ""')


# Give the timeline more width, make its touch/visual area slightly taller,
# and keep the clock label snug beside the slider instead of reserving 82dp.
final_replace(
    """        replayControls.addView(timeline, LinearLayout.LayoutParams(0, dp(42), 1f).apply {
            leftMargin = dp(10)
        })""",
    """        replayControls.addView(timeline, LinearLayout.LayoutParams(0, dp(46), 1f).apply {
            leftMargin = dp(8)
        })""",
    "replay timeline sizing",
)
final_replace(
    """            setPadding(dp(8), 0, 0, 0)
        }
        replayControls.addView(replayTime, LinearLayout.LayoutParams(dp(82), -2))""",
    """            setPadding(dp(4), 0, 0, 0)
        }
        replayControls.addView(replayTime, LinearLayout.LayoutParams(dp(54), -2))""",
    "replay clock spacing",
)
final_replace(
    """            setMargins(dp(16), 0, dp(16), dp(18) + systemBottomInsetPx)
        })""",
    """            setMargins(dp(10), 0, dp(10), dp(18) + systemBottomInsetPx)
        })""",
    "replay panel width",
)
# A little more usable slider width without making the replay panel visually heavy.
main = main.replace(
    "setPadding(dp(14), dp(10), dp(14), dp(10))",
    "setPadding(dp(12), dp(10), dp(12), dp(10))",
    1,
)


# Accumulate only GPS segments where both adjacent samples are classified as
# SKI. Lifts, waiting and walking are excluded; implausibly large GPS jumps
# are ignored rather than making the replay distance jump.
replay_points_anchor = """        val replayPoints = track.points
        fun renderReplay(positionMs: Int) {"""
replay_points_replacement = """        val replayPoints = track.points
        val replaySkiDistanceAtPoint = DoubleArray(replayPoints.size)
        var replaySkiDistanceMeters = 0.0
        for (pointIndex in replayPoints.indices) {
            if (pointIndex > 0) {
                val previous = replayPoints[pointIndex - 1]
                val current = replayPoints[pointIndex]
                if (previous.activity == ActivityKind.SKI && current.activity == ActivityKind.SKI) {
                    val segmentMeters = Geo.distance(
                        previous.latitude, previous.longitude,
                        current.latitude, current.longitude
                    )
                    if (segmentMeters.isFinite() && segmentMeters > 0.0 && segmentMeters <= 250.0) {
                        replaySkiDistanceMeters += segmentMeters
                    }
                }
            }
            replaySkiDistanceAtPoint[pointIndex] = replaySkiDistanceMeters
        }
        info.text = trackDate(track.startTimeMs) + "  ·  0.00 km skied"
        fun renderReplay(positionMs: Int) {"""
final_replace(replay_points_anchor, replay_points_replacement, "cumulative replay ski distance")
replay_clock_line = '            replayTime.text = SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(replayPoints[index].timeMs))'
replay_clock_replacement = """            info.text = trackDate(track.startTimeMs) + "  ·  " +
                String.format(Locale.US, "%.2f km", replaySkiDistanceAtPoint[index] / 1000.0) + " skied"
            replayTime.text = SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(replayPoints[index].timeMs))"""
final_replace(replay_clock_line, replay_clock_replacement, "live replay ski-distance label")


# Round both dialogs at the Window and decor-view level. The latter clips the
# platform's internal panel to the same outline, which the previous window-only
# background change did not reliably do on all Android versions.
def find_method_bounds(source, marker_index):
    starts = [
        source.rfind("\n    private fun ", 0, marker_index),
        source.rfind("\n    fun ", 0, marker_index),
        source.rfind("\n    override fun ", 0, marker_index),
    ]
    start = max(starts)
    if start < 0:
        start = 0
    ends = [
        pos for pos in (
            source.find("\n    private fun ", marker_index + 1),
            source.find("\n    fun ", marker_index + 1),
            source.find("\n    override fun ", marker_index + 1),
        ) if pos >= 0
    ]
    return start, min(ends) if ends else len(source)


def round_dialog_method(source, marker, description):
    idx = source.find(marker)
    if idx < 0:
        raise SystemExit("Could not find dialog for rounding: " + description)
    start, end = find_method_bounds(source, idx)
    block = source[start:end]
    if "window?.decorView?.clipToOutline = true" in block:
        return source
    existing = "window?.setBackgroundDrawable(rounded(Color.WHITE, 24))"
    if existing in block:
        expanded = existing + (
            "\n            window?.decorView?.background = rounded(Color.WHITE, 24)" +
            "\n            window?.decorView?.clipToOutline = true"
        )
        block = block.replace(existing, expanded, 1)
    else:
        variable_show = re.search(r"\b([A-Za-z_]\w*)\.show\(\)", block)
        if variable_show:
            variable = variable_show.group(1)
            end_pos = variable_show.end()
            style = (
                "\n        " + variable + ".window?.setBackgroundDrawable(rounded(Color.WHITE, 24))" +
                "\n        " + variable + ".window?.decorView?.background = rounded(Color.WHITE, 24)" +
                "\n        " + variable + ".window?.decorView?.clipToOutline = true"
            )
            block = block[:end_pos] + style + block[end_pos:]
        else:
            show = re.search(r"\.show\(\)", block)
            if not show:
                raise SystemExit("No AlertDialog show() found for " + description)
            block = block[:show.start()] + (
                ".show().apply {\n"
                "            window?.setBackgroundDrawable(rounded(Color.WHITE, 24))\n"
                "            window?.decorView?.background = rounded(Color.WHITE, 24)\n"
                "            window?.decorView?.clipToOutline = true\n"
                "        }"
            ) + block[show.end():]
    return source[:start] + block + source[end:]


main = round_dialog_method(
    main,
    "private fun confirmDeleteTrack(track: SavedTrack)",
    "delete this track dialog",
)
manual_options_marker = 'val options = arrayOf("Automatic detection"'
main = round_dialog_method(main, manual_options_marker, "select activity manually dialog")


# The previous Records icon patch matched showTrackMap(it) on the stat-card,
# not the separate Records row, whose click handler passes the SavedTrack.
# Replace the nearest map-action glyph/image in every showTrackMap click target
# with the exact same red replay vector used by the stat-card.
def find_kotlin_matching_brace(source, opening):
    depth = 0
    in_string = False
    in_char = False
    escape = False
    line_comment = False
    block_comment = False
    i = opening
    while i < len(source):
        ch = source[i]
        nxt = source[i + 1] if i + 1 < len(source) else ""
        if line_comment:
            if ch == "\n":
                line_comment = False
        elif block_comment:
            if ch == "*" and nxt == "/":
                block_comment = False
                i += 1
        elif in_string:
            if escape:
                escape = False
            elif ch == "\\":
                escape = True
            elif ch == '"':
                in_string = False
        elif in_char:
            if escape:
                escape = False
            elif ch == "\\":
                escape = True
            elif ch == "'":
                in_char = False
        elif ch == "/" and nxt == "/":
            line_comment = True
            i += 1
        elif ch == "/" and nxt == "*":
            block_comment = True
            i += 1
        elif ch == '"':
            in_string = True
        elif ch == "'":
            in_char = True
        elif ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return -1


def patch_replay_openers(source):
    call_positions = [
        m.start() for m in re.finditer(r"\bshowTrackMap\s*\(", source)
        if not re.search(r"\bfun\s+$", source[max(0, m.start() - 12):m.start()])
    ]
    patched = 0
    for call_pos in reversed(call_positions):
        window_start = max(0, call_pos - 1500)
        click_pos = source.rfind("setOnClickListener", window_start, call_pos)
        if click_pos < 0:
            continue
        block_start = max(0, click_pos - 1100)
        local = source[block_start:click_pos]

        # ImageView-based replay affordance: replace its existing location icon.
        image_matches = list(re.finditer(r"setImageResource\(R\.drawable\.\w+\)", local))
        if image_matches:
            image = image_matches[-1]
            abs_start = block_start + image.start()
            abs_end = block_start + image.end()
            source = source[:abs_start] + "setImageResource(R.drawable.ic_replay)" + source[abs_end:]
            patched += 1
            continue

        # TextView-based roundel: retain its click action/layout, but render the
        # shared red play vector as its background and suppress the old glyph.
        text_matches = list(re.finditer(
            r'text\(\s*"([^"]+)"\s*,\s*[^,\n]+,\s*[^,\n]+,\s*(?:true|false)\s*\)',
            local
        ))
        candidates = [
            m for m in text_matches
            if len(m.group(1)) <= 4 and not m.group(1).isalnum()
        ]
        if not candidates:
            continue
        chosen = candidates[-1]
        abs_start = block_start + chosen.start()
        abs_end = block_start + chosen.end()
        source = source[:abs_start] + 'text("", 1f, Color.TRANSPARENT, true)' + source[abs_end:]

        # Locate the same view's apply block and set the vector after any old
        # rounded-square background assignment.
        click_pos = source.rfind("setOnClickListener", block_start, call_pos + 100)
        apply_pos = source.rfind(".apply {", abs_start, click_pos)
        if apply_pos >= 0:
            opening = source.find("{", apply_pos)
            closing = find_kotlin_matching_brace(source, opening)
            if closing > click_pos:
                style = (
                    "\n            setTextColor(Color.TRANSPARENT)" +
                    "\n            background = getDrawable(R.drawable.ic_replay)" +
                    "\n            setPadding(0, 0, 0, 0)"
                )
                source = source[:closing] + style + "\n        " + source[closing:]
                patched += 1
                continue

        # Separate val + setOnClickListener form.
        declaration = re.search(r"\bval\s+(\w+)\s*=\s*text\(", source[max(0, abs_start - 160):abs_start])
        if declaration:
            variable = declaration.group(1)
            style = (
                "\n        " + variable + ".setTextColor(Color.TRANSPARENT)" +
                "\n        " + variable + ".background = getDrawable(R.drawable.ic_replay)" +
                "\n        " + variable + ".setPadding(0, 0, 0, 0)\n"
            )
            source = source[:click_pos] + style + source[click_pos:]
            patched += 1
    return source, patched


main, patched_records_replay_icons = patch_replay_openers(main)


# The old nav check only accepted an exact "Track" or "Tracks" label. Match
# common stat/track labels and the old location-roundel glyph as a fallback.
old_nav_condition = 'if (label.equals("Track", ignoreCase = true) || label.equals("Tracks", ignoreCase = true)) {'
new_nav_condition = '''if (
                label.contains("track", ignoreCase = true) ||
                label.contains("stat", ignoreCase = true) ||
                symbol in setOf("◉", "◎", "⊙", "⌖", "⦿", "⦾", "📍", "●", "⊕")
            ) {'''
if old_nav_condition in main:
    main = main.replace(old_nav_condition, new_nav_condition, 1)
elif new_nav_condition not in main:
    raise SystemExit("Could not locate Track/Stats navigation icon condition")


main_path.write_text(main, encoding="utf-8")
print(
    "Applied rounded delete/manual-activity dialogs, vector replay controls, " +
    "live ski-distance replay, Records replay icon and Track/Stats navigation icon. " +
    "Records replay icon targets updated: " + str(patched_records_replay_icons)
)
