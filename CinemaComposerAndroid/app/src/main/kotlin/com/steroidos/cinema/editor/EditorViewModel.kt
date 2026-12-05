package com.steroidos.cinema.editor

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import com.steroidos.cinema.engine.EditEdge
import com.steroidos.cinema.engine.EditException
import com.steroidos.cinema.engine.MagneticTimeline
import com.steroidos.cinema.engine.RationalTime

/**
 * The cutting room's state.
 *
 * The engine's timeline is immutable: every edit returns a new one. That makes
 * undo a stack of previous values rather than a diff or a snapshot mechanism,
 * and it means Compose can treat the whole cut as a single piece of state —
 * assignment is the update, and nothing can mutate a timeline out from under a
 * recomposition.
 */
class EditorViewModel : ViewModel() {

    var timeline by mutableStateOf(demoCut())
        private set

    var playhead by mutableStateOf(RationalTime.ZERO)
        private set

    var selectedId by mutableStateOf<String?>(null)
        private set

    /** Pixels per second. The zoom an editor actually reaches for. */
    var pixelsPerSecond by mutableStateOf(48f)
        private set

    var snapToFrames by mutableStateOf(true)

    /** The last refused edit, for the UI to report. Routine, not a fault. */
    var notice by mutableStateOf<String?>(null)
        private set

    private val undoStack = ArrayDeque<MagneticTimeline>()
    private val redoStack = ArrayDeque<MagneticTimeline>()

    val canUndo: Boolean get() = undoStack.isNotEmpty()
    val canRedo: Boolean get() = redoStack.isNotEmpty()

    val selected get() = selectedId?.let { timeline.item(it) }
    val selectedPlacement get() = selectedId?.let { timeline.placed(it) }

    // ── applying edits ─────────────────────────────────────────────────────

    /**
     * Runs an edit and keeps the result only if it succeeded. A refusal — a
     * locked clip, a trim with no handle left — leaves the cut exactly as it
     * was and surfaces a message; it never costs the user their undo stack.
     */
    private fun edit(describe: String, block: (MagneticTimeline) -> MagneticTimeline) {
        val before = timeline
        val after = try {
            block(before)
        } catch (refused: EditException) {
            notice = refused.message ?: "$describe was refused"
            return
        }
        if (after == before) return
        undoStack.addLast(before)
        if (undoStack.size > UNDO_DEPTH) undoStack.removeFirst()
        redoStack.clear()
        timeline = after
        notice = null
    }

    fun undo() {
        val previous = undoStack.removeLastOrNull() ?: return
        redoStack.addLast(timeline)
        timeline = previous
        if (selectedId?.let { timeline.item(it) } == null) selectedId = null
    }

    fun redo() {
        val next = redoStack.removeLastOrNull() ?: return
        undoStack.addLast(timeline)
        timeline = next
        if (selectedId?.let { timeline.item(it) } == null) selectedId = null
    }

    fun dismissNotice() { notice = null }

    // ── navigation ─────────────────────────────────────────────────────────

    fun movePlayhead(to: RationalTime) {
        val clamped = to.coerceIn(RationalTime.ZERO, timeline.contentEnd)
        playhead = if (snapToFrames) clamped.snapped(timeline.rate) else clamped
    }

    fun stepFrames(frames: Long) {
        movePlayhead(playhead + timeline.rate.frameDuration * frames)
    }

    /** The cut points, which is what an editor navigates by rather than time. */
    fun goToNextEdit() {
        val next = editPoints().firstOrNull { it > playhead }
        movePlayhead(next ?: timeline.contentEnd)
    }

    fun goToPreviousEdit() {
        val previous = editPoints().lastOrNull { it < playhead }
        movePlayhead(previous ?: RationalTime.ZERO)
    }

    private fun editPoints(): List<RationalTime> =
        (timeline.placedItems.flatMap { listOf(it.start, it.end) } + RationalTime.ZERO)
            .distinct().sortedBy { it.seconds }

    fun select(itemId: String?) { selectedId = itemId }

    fun zoom(factor: Float) {
        pixelsPerSecond = (pixelsPerSecond * factor).coerceIn(4f, 2000f)
    }

    /** Fit the whole cut into the given width, which is what Shift-Z does. */
    fun zoomToFit(widthPx: Float) {
        val seconds = timeline.contentEnd.seconds
        if (seconds <= 0.0 || widthPx <= 0f) return
        pixelsPerSecond = (widthPx / seconds).toFloat().coerceIn(4f, 2000f)
    }

    // ── the edits ──────────────────────────────────────────────────────────

    /** Blade the storyline under the playhead — Final Cut's Cmd-B. */
    fun bladeAtPlayhead() = blade(acrossLanes = false)

    /**
     * Blade everything the playhead crosses, lanes included — Cmd-Shift-B.
     * A music bed running under four shots gets cut where the playhead is.
     */
    fun bladeAllAtPlayhead() = blade(acrossLanes = true)

    private fun blade(acrossLanes: Boolean) {
        val crossing = timeline.placedItems
            .filter { it.start < playhead && playhead < it.end }
            .filter { acrossLanes || it.lane == 0 }
            .map { it.item.id }
        if (crossing.isEmpty()) {
            notice = if (acrossLanes) "The playhead is not over a clip"
                     else "The playhead is not over a storyline clip"
            return
        }
        edit("Blade") { start -> crossing.fold(start) { acc, id -> acc.blade(id, playhead) } }
    }

    fun rippleDeleteSelected() {
        val id = selectedId ?: return notice("Select a clip first")
        edit("Ripple delete") { it.rippleDelete(id) }
        selectedId = null
    }

    /** Lift leaves a gap, which is the difference an editor cares about. */
    fun liftSelected() {
        val id = selectedId ?: return notice("Select a clip first")
        edit("Lift") { it.lift(id) }
        selectedId = null
    }

    /**
     * Ripple-trim an edge. `frames` is how far to move *that edge in time*:
     * positive is later, negative is earlier, which is what the button under
     * the user's finger says.
     *
     * The engine's own parameter is the amount of material to remove, so the
     * two agree at the head and disagree at the tail — moving an out point
     * later lengthens the clip. Translating here rather than at the call site
     * keeps the sign confusion in one place instead of in every button.
     */
    fun trimSelected(edge: EditEdge, frames: Long) {
        val id = selectedId ?: return notice("Select a clip first")
        val remove = if (edge == EditEdge.HEAD) frames else -frames
        val by = timeline.rate.frameDuration * remove
        edit("Trim") { it.rippleTrim(id, edge, by) }
    }

    fun rollSelected(frames: Long) {
        val id = selectedId ?: return notice("Select a clip first")
        edit("Roll") { it.roll(id, timeline.rate.frameDuration * frames) }
    }

    fun slipSelected(frames: Long) {
        val id = selectedId ?: return notice("Select a clip first")
        edit("Slip") { it.slip(id, timeline.rate.frameDuration * frames) }
    }

    fun slideSelected(frames: Long) {
        val id = selectedId ?: return notice("Select a clip first")
        edit("Slide") { it.slide(id, timeline.rate.frameDuration * frames) }
    }

    private fun notice(message: String) { notice = message }

    private companion object { const val UNDO_DEPTH = 200 }
}
