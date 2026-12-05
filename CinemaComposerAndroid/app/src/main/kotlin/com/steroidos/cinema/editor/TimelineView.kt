package com.steroidos.cinema.editor

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.steroidos.cinema.engine.ItemContent
import com.steroidos.cinema.engine.MagneticTimeline
import com.steroidos.cinema.engine.PlacedItem
import com.steroidos.cinema.engine.RationalTime
import com.steroidos.cinema.engine.RoleKind
import com.steroidos.cinema.ui.Ink
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.roundToInt

private val RulerHeight = 26.dp
private val SpineHeight = 64.dp
private val LaneHeight = 44.dp
private val LaneGap = 3.dp

/**
 * The magnetic timeline.
 *
 * Not a track sheet. The primary storyline is one continuous row with no gaps
 * to manage, and everything else hangs off it on a lane at an offset from its
 * anchor — so deleting a shot closes the hole and the title attached to it
 * travels with it. That behaviour lives in the engine; this draws the result
 * and turns gestures back into engine edits.
 */
@Composable
fun TimelineView(
    model: EditorViewModel,
    modifier: Modifier = Modifier,
) {
    val timeline = model.timeline
    val scroll = rememberScrollState()
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current

    val lanes = timeline.laneOrder
    val heightDp = RulerHeight + lanes.sumOf { lane ->
        (if (lane == 0) SpineHeight.value else LaneHeight.value).toDouble()
    }.dp + (LaneGap * max(0, lanes.size - 1))

    // A little past the end, so there is somewhere to drop a clip after the cut.
    val contentSeconds = max(timeline.contentEnd.seconds, 1.0) + 4.0
    val contentWidthDp = with(density) {
        (contentSeconds * model.pixelsPerSecond).toFloat().toDp()
    }

    Box(
        modifier
            .fillMaxWidth()
            .background(Ink.Panel)
            .horizontalScroll(scroll),
    ) {
        Canvas(
            Modifier
                .width(contentWidthDp)
                .height(heightDp)
                .pointerInput(model.pixelsPerSecond, timeline) {
                    detectTapGestures { offset ->
                        val time = timeAt(offset.x, model.pixelsPerSecond)
                        if (offset.y <= RulerHeight.toPx()) {
                            model.movePlayhead(time)
                        } else {
                            val hit = hitTest(timeline, lanes, offset, model.pixelsPerSecond,
                                              this@pointerInput.density)
                            model.select(hit?.item?.id)
                            if (hit != null) model.movePlayhead(time)
                        }
                    }
                }
                .pointerInput(model.pixelsPerSecond, timeline) {
                    // Dragging anywhere scrubs, which is how a touch editor has
                    // to work: there is no separate playhead handle to grab on
                    // a surface where a finger covers eight frames.
                    detectDragGestures { change, _ ->
                        model.movePlayhead(timeAt(change.position.x, model.pixelsPerSecond))
                    }
                },
        ) {
            val pps = model.pixelsPerSecond
            drawRuler(timeline, pps, measurer, density.density)

            var y = RulerHeight.toPx()
            for (lane in lanes) {
                val rowHeight = (if (lane == 0) SpineHeight else LaneHeight).toPx()
                drawLane(
                    timeline = timeline,
                    lane = lane,
                    top = y,
                    rowHeight = rowHeight,
                    pps = pps,
                    selectedId = model.selectedId,
                    measurer = measurer,
                )
                y += rowHeight + LaneGap.toPx()
            }

            drawPlayhead(model.playhead, pps, size)
        }
    }
}

// ── geometry ───────────────────────────────────────────────────────────────

private fun timeAt(x: Float, pps: Float): RationalTime =
    RationalTime.approximating((x / pps).toDouble().coerceAtLeast(0.0))

private fun xOf(time: RationalTime, pps: Float): Float = (time.seconds * pps).toFloat()

/**
 * Which clip is under a finger.
 *
 * Searched from the top lane down, because connected clips are drawn above the
 * storyline and should win a tap where they overlap it.
 */
private fun hitTest(
    timeline: MagneticTimeline,
    lanes: List<Int>,
    offset: Offset,
    pps: Float,
    density: Float,
): PlacedItem? {
    var y = RulerHeight.value * density
    for (lane in lanes) {
        val rowHeight = (if (lane == 0) SpineHeight.value else LaneHeight.value) * density
        if (offset.y in y..(y + rowHeight)) {
            return timeline.placedItems
                .filter { it.lane == lane }
                .firstOrNull { placed ->
                    val left = xOf(placed.start, pps)
                    val right = max(left + MinClipPx, xOf(placed.end, pps))
                    offset.x in left..right
                }
        }
        y += rowHeight + LaneGap.value * density
    }
    return null
}

private const val MinClipPx = 6f

// ── drawing ────────────────────────────────────────────────────────────────

private fun DrawScope.drawRuler(
    timeline: MagneticTimeline,
    pps: Float,
    measurer: TextMeasurer,
    density: Float,
) {
    val height = RulerHeight.value * density
    drawRect(Ink.PanelHigh, size = Size(size.width, height))
    drawLine(Ink.Line, Offset(0f, height), Offset(size.width, height), strokeWidth = 1f)

    // Tick spacing that stays readable at every zoom: the smallest step from the
    // ladder that still leaves ~64px between labels.
    val step = TickLadder.firstOrNull { it * pps >= 64f } ?: TickLadder.last()
    val count = ceil(size.width / (step * pps)).toInt()

    for (i in 0..count) {
        val seconds = i * step
        val x = seconds.toFloat() * pps
        if (x > size.width) break
        drawLine(Ink.Line, Offset(x, height * 0.35f), Offset(x, height), strokeWidth = 1f)

        val label = RationalTime.ofSeconds(seconds, timeline.rate).timecode(timeline.rate)
        val laid = measurer.measure(label, RulerTextStyle)
        drawText(laid, topLeft = Offset(x + 4f, 3f))
    }
}

private val TickLadder = listOf(
    0.04, 0.1, 0.2, 0.5, 1.0, 2.0, 5.0, 10.0, 15.0, 30.0,
    60.0, 120.0, 300.0, 600.0, 1800.0, 3600.0,
)

private val RulerTextStyle = TextStyle(
    color = Ink.TextDim, fontSize = 9.sp, fontFamily = FontFamily.Monospace,
)

private val ClipTextStyle = TextStyle(
    color = Color.White, fontSize = 11.sp,
)

private fun DrawScope.drawLane(
    timeline: MagneticTimeline,
    lane: Int,
    top: Float,
    rowHeight: Float,
    pps: Float,
    selectedId: String?,
    measurer: TextMeasurer,
) {
    // The storyline gets a visible bed, so it reads as the spine rather than as
    // one track among several.
    if (lane == 0) {
        drawRect(Ink.PanelHigh, topLeft = Offset(0f, top), size = Size(size.width, rowHeight))
    }

    for (placed in timeline.placedItems.filter { it.lane == lane }) {
        val left = xOf(placed.start, pps)
        val right = max(left + MinClipPx, xOf(placed.end, pps))
        val width = right - left
        if (right < 0f || left > size.width) continue

        val item = placed.item
        val base = when {
            item.isMissingMedia -> Ink.Missing
            item.content is ItemContent.Gap -> Ink.Gap
            item.role.kind == RoleKind.TITLE -> Ink.Title
            item.role.kind == RoleKind.AUDIO -> Ink.Audio
            else -> Ink.Video
        }
        val body = if (item.isEnabled) base else base.copy(alpha = 0.35f)
        val rect = Rect(left + 1f, top + 2f, right - 1f, top + rowHeight - 2f)

        drawRoundRect(
            color = body,
            topLeft = Offset(rect.left, rect.top),
            size = Size(rect.width, rect.height),
            cornerRadius = CornerRadius4,
        )

        // Audio gets a baseline band rather than a waveform: drawing a real one
        // means decoding the file, which belongs in the media layer, and a fake
        // waveform would be a lie about what has been analysed.
        if (item.hasAudio && item.role.kind != RoleKind.AUDIO && rect.height > 30f) {
            drawRect(
                color = Ink.Audio.copy(alpha = 0.55f),
                topLeft = Offset(rect.left, rect.bottom - rect.height * 0.28f),
                size = Size(rect.width, rect.height * 0.28f),
            )
        }

        if (item.isLocked) {
            drawRect(
                color = Ink.Void.copy(alpha = 0.35f),
                topLeft = Offset(rect.left, rect.top),
                size = Size(rect.width, rect.height),
            )
        }

        if (item.id == selectedId) {
            drawRoundRect(
                color = Ink.Selection,
                topLeft = Offset(rect.left, rect.top),
                size = Size(rect.width, rect.height),
                cornerRadius = CornerRadius4,
                style = Stroke(width = 2.5f),
            )
        }

        if (width > 44f) {
            val laid = measurer.measure(
                item.name, ClipTextStyle,
                maxLines = 1,
                constraints = androidx.compose.ui.unit.Constraints(
                    maxWidth = (width - 10f).roundToInt().coerceAtLeast(1),
                ),
            )
            drawText(laid, topLeft = Offset(rect.left + 5f, rect.top + 4f))
        }
    }
}

private val CornerRadius4 = androidx.compose.ui.geometry.CornerRadius(4f, 4f)

private fun DrawScope.drawPlayhead(playhead: RationalTime, pps: Float, canvas: Size) {
    val x = xOf(playhead, pps)
    if (x < -2f || x > canvas.width + 2f) return
    drawLine(Ink.Playhead, Offset(x, 0f), Offset(x, canvas.height), strokeWidth = 2f)
    // A head wide enough to see at a glance without covering the frame under it.
    drawRect(Ink.Playhead, topLeft = Offset(x - 5f, 0f), size = Size(10f, 5f))
}

private fun Dp.toPx(density: Float): Float = value * density

private operator fun Dp.times(count: Int): Dp = Dp(value * count)

@Suppress("unused")
private fun unusedGuard() = abs(0)
