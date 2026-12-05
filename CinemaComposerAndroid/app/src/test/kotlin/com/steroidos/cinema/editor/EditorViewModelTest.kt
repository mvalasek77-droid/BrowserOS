package com.steroidos.cinema.editor

import com.steroidos.cinema.engine.EditEdge
import com.steroidos.cinema.engine.ItemContent
import com.steroidos.cinema.engine.RationalTime
import com.steroidos.cinema.engine.RoleKind
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

/**
 * The editor's behaviour, driven exactly as the buttons drive it.
 *
 * This is a JVM test, not an instrumented one: the view model holds engine
 * values and Compose state, neither of which needs a device. So the magnetic
 * behaviour an editor depends on — a delete closing its own hole, a connected
 * title travelling with its anchor, a refused trim costing nothing — is checked
 * in seconds rather than on an emulator.
 */
class EditorViewModelTest {

    private fun model() = EditorViewModel()

    // ── the cut the app opens on ───────────────────────────────────────────

    @Test
    fun `the demo cut validates`() {
        assertEquals(emptyList(), model().timeline.validate())
    }

    @Test
    fun `the demo cut has a storyline, a title above it and music below`() {
        val timeline = model().timeline
        assertEquals(4, timeline.spine.size)

        val lanes = timeline.placedItems.groupBy { it.lane }
        assertEquals(4, lanes.getValue(0).size)
        assertEquals(1, lanes.getValue(1).size)
        assertEquals(1, lanes.getValue(-1).size)
        assertEquals(RoleKind.TITLE, lanes.getValue(1).single().item.role.kind)
        assertEquals(RoleKind.AUDIO, lanes.getValue(-1).single().item.role.kind)
    }

    /** Implicit position is the point of a storyline: no gaps to maintain. */
    @Test
    fun `storyline clips butt up against each other`() {
        val spine = model().timeline.placedItems.filter { it.lane == 0 }.sortedBy { it.start.seconds }
        spine.zipWithNext { left, right ->
            assertEquals(left.end.seconds, right.start.seconds, 1e-9,
                         "a gap opened between ${left.item.name} and ${right.item.name}")
        }
    }

    @Test
    fun `every shot carries handles, so trims have somewhere to go`() {
        val timeline = model().timeline
        timeline.spine.forEach { item ->
            assertTrue(item.sourceIn.seconds > 0.0, "${item.name} has no head handle")
            val tail = timeline.availableTail(item)
            assertNotNull(tail, "${item.name} has no known tail")
            assertTrue(tail.seconds > 0.0, "${item.name} has no tail handle")
        }
    }

    // ── navigation ─────────────────────────────────────────────────────────

    @Test
    fun `the playhead is clamped to the cut`() {
        val m = model()
        m.stepFrames(-100)
        assertTrue(m.playhead.isZero, "the playhead went negative")

        m.movePlayhead(RationalTime.ofSeconds(9999.0, m.timeline.rate))
        assertEquals(m.timeline.contentEnd.seconds, m.playhead.seconds, 1e-9)
    }

    @Test
    fun `next and previous edit land on cut points, not on arbitrary times`() {
        val m = model()
        val cutPoints = m.timeline.placedItems.map { it.start.seconds }.toSet()

        m.goToNextEdit()
        val first = m.playhead.seconds
        assertTrue(first > 0.0, "next edit did not move off zero")
        assertTrue(cutPoints.any { kotlin.math.abs(it - first) < 1e-6 },
                   "landed at $first, which is not a cut point")

        m.goToPreviousEdit()
        assertTrue(m.playhead.isZero, "previous edit did not come back to the head")
    }

    @Test
    fun `the playhead snaps to whole frames`() {
        val m = model()
        // A deliberately off-grid time: 1/7 of a second is not a 24fps frame.
        m.movePlayhead(RationalTime.of(1, 7))
        val frames = m.playhead.frameCount(m.timeline.rate)
        assertEquals(
            m.playhead.seconds,
            (m.timeline.rate.frameDuration * frames).seconds,
            1e-12,
            "the playhead landed between frames",
        )
    }

    // ── blade ──────────────────────────────────────────────────────────────

    @Test
    fun `blade at the playhead splits the clip under it`() {
        val m = model()
        val before = m.timeline.spine.size
        m.movePlayhead(RationalTime.ofSeconds(2.0, m.timeline.rate))   // inside shot 1
        m.bladeAtPlayhead()

        assertEquals(before + 1, m.timeline.spine.size, m.notice ?: "blade did nothing")
        assertNull(m.notice)
        // Splitting must not change how long the cut runs.
        assertEquals(model().timeline.duration.seconds, m.timeline.duration.seconds, 1e-9)
    }

    /** Cmd-B and Cmd-Shift-B are different commands, and users rely on that. */
    @Test
    fun `blade leaves other lanes alone where blade all does not`() {
        val plain = model()
        plain.movePlayhead(RationalTime.ofSeconds(2.0, plain.timeline.rate))
        plain.bladeAtPlayhead()
        assertEquals(1, plain.timeline.placedItems.count { it.lane == -1 },
                     "plain blade cut the music bed")

        val all = model()
        all.movePlayhead(RationalTime.ofSeconds(2.0, all.timeline.rate))
        all.bladeAllAtPlayhead()
        assertEquals(2, all.timeline.placedItems.count { it.lane == -1 },
                     "blade all left the music bed uncut")
        assertNull(all.notice)
    }

    @Test
    fun `blade off a clip is refused rather than guessed at`() {
        val m = model()
        m.movePlayhead(m.timeline.contentEnd)
        val before = m.timeline
        m.bladeAtPlayhead()
        assertSame(before, m.timeline, "the cut changed despite there being nothing to blade")
        assertNotNull(m.notice)
    }

    // ── the magnetic part ──────────────────────────────────────────────────

    /** The behaviour the whole design exists for. */
    @Test
    fun `ripple delete closes its own hole`() {
        val m = model()
        val original = m.timeline.duration.seconds
        val removed = m.timeline.spine[1]

        m.select(removed.id)
        m.rippleDeleteSelected()

        assertEquals(3, m.timeline.spine.size)
        assertEquals(original - removed.duration.seconds, m.timeline.duration.seconds, 1e-9)
        // and no gap was left behind
        val spine = m.timeline.placedItems.filter { it.lane == 0 }.sortedBy { it.start.seconds }
        spine.zipWithNext { l, r -> assertEquals(l.end.seconds, r.start.seconds, 1e-9) }
    }

    @Test
    fun `lift leaves a gap where ripple delete would not`() {
        val m = model()
        val original = m.timeline.duration.seconds

        m.select(m.timeline.spine[1].id)
        m.liftSelected()

        assertEquals(original, m.timeline.duration.seconds, 1e-9,
                     "lift must not change the running time")
        assertTrue(m.timeline.spine.any { it.content is ItemContent.Gap },
                   "lift left no gap")
    }

    /** A connected title belongs to its shot, not to a timecode. */
    @Test
    fun `a connected clip travels with its anchor`() {
        val m = model()
        val titleBefore = m.timeline.placed("t1")
        assertNotNull(titleBefore)

        // Remove the shot *before* the title's anchor; everything downstream
        // shifts earlier, and the title must shift with it.
        val first = m.timeline.spine[0]
        m.select(first.id)
        m.rippleDeleteSelected()

        val titleAfter = m.timeline.placed("t1")
        assertNotNull(titleAfter, "the title was lost")
        assertEquals(
            titleBefore.start.seconds - first.duration.seconds,
            titleAfter.start.seconds,
            1e-9,
            "the title did not travel with its anchor",
        )
    }

    @Test
    fun `deleting an anchor takes its connected clips with it`() {
        val m = model()
        m.select("s2")          // the shot the title hangs off
        m.rippleDeleteSelected()
        assertNull(m.timeline.placed("t1"), "the title outlived its anchor")
    }

    // ── trims ──────────────────────────────────────────────────────────────

    @Test
    fun `a ripple trim shortens the clip and the cut by the same amount`() {
        val m = model()
        val before = m.timeline
        val item = before.spine[1]
        m.select(item.id)
        m.trimSelected(EditEdge.TAIL, -1)

        assertNull(m.notice)
        val frame = before.rate.frameDuration.seconds
        assertEquals(item.duration.seconds - frame,
                     m.timeline.item(item.id)!!.duration.seconds, 1e-9)
        assertEquals(before.duration.seconds - frame, m.timeline.duration.seconds, 1e-9)
    }

    /**
     * The arrow direction has to mean the same thing as dragging that edge:
     * moving an out point later makes the clip longer. The engine's own
     * parameter is the amount to remove, so the view model inverts it at the
     * tail — this is the test that keeps that inversion honest.
     */
    @Test
    fun `moving an edge later or earlier does what the arrow says`() {
        val frame = model().timeline.rate.frameDuration.seconds

        val outLater = model()
        val item = outLater.timeline.spine[1]
        outLater.select(item.id)
        outLater.trimSelected(EditEdge.TAIL, 1)
        assertNull(outLater.notice)
        assertEquals(item.duration.seconds + frame,
                     outLater.timeline.item(item.id)!!.duration.seconds, 1e-9,
                     "moving the out point later should lengthen the clip")

        val inLater = model()
        inLater.select(item.id)
        inLater.trimSelected(EditEdge.HEAD, 1)
        assertNull(inLater.notice)
        assertEquals(item.duration.seconds - frame,
                     inLater.timeline.item(item.id)!!.duration.seconds, 1e-9,
                     "moving the in point later should shorten the clip")
        assertEquals(item.sourceIn.seconds + frame,
                     inLater.timeline.item(item.id)!!.sourceIn.seconds, 1e-9)
    }

    @Test
    fun `slip moves the source without moving the clip`() {
        val m = model()
        val before = m.timeline
        val item = before.spine[1]
        m.select(item.id)
        m.slipSelected(1)

        assertNull(m.notice)
        val after = m.timeline.item(item.id)!!
        assertEquals(item.duration.seconds, after.duration.seconds, 1e-9,
                     "slip changed the clip's length")
        assertEquals(before.duration.seconds, m.timeline.duration.seconds, 1e-9,
                     "slip changed the cut's length")
        assertTrue(after.sourceIn.seconds > item.sourceIn.seconds,
                   "slip did not move the source")
    }

    @Test
    fun `roll moves a cut point without changing the running time`() {
        val m = model()
        val before = m.timeline
        m.select(before.spine[1].id)
        m.rollSelected(1)

        assertNull(m.notice)
        assertEquals(before.duration.seconds, m.timeline.duration.seconds, 1e-9)
    }

    @Test
    fun `a trim with no handle left is refused and costs nothing`() {
        val m = model()
        val item = m.timeline.spine[1]
        m.select(item.id)
        // Far more than the one second of handle the demo cut gives.
        m.trimSelected(EditEdge.HEAD, -1000)

        assertNotNull(m.notice, "an impossible trim was accepted")
        assertEquals(item.duration.seconds, m.timeline.item(item.id)!!.duration.seconds, 1e-9)
        assertTrue(!m.canUndo, "a refused edit must not consume an undo step")
    }

    @Test
    fun `an edit with nothing selected asks rather than guessing`() {
        val m = model()
        m.select(null)
        m.rippleDeleteSelected()
        assertNotNull(m.notice)
        assertEquals(4, m.timeline.spine.size)
    }

    // ── undo ───────────────────────────────────────────────────────────────

    @Test
    fun `undo and redo walk the cut back and forward`() {
        val m = model()
        val original = m.timeline

        m.select(m.timeline.spine[1].id)
        m.rippleDeleteSelected()
        assertEquals(3, m.timeline.spine.size)
        assertTrue(m.canUndo)

        m.undo()
        assertEquals(original, m.timeline, "undo did not restore the cut exactly")
        assertTrue(m.canRedo)

        m.redo()
        assertEquals(3, m.timeline.spine.size)
    }

    @Test
    fun `undo unwinds several edits in order`() {
        val m = model()
        val original = m.timeline

        m.movePlayhead(RationalTime.ofSeconds(2.0, m.timeline.rate))
        m.bladeAtPlayhead()
        m.select(m.timeline.spine.last().id)
        m.trimSelected(EditEdge.TAIL, -2)

        m.undo(); m.undo()
        assertEquals(original, m.timeline)
        assertTrue(!m.canUndo)
    }

    @Test
    fun `a new edit clears the redo stack`() {
        val m = model()
        m.select(m.timeline.spine[1].id)
        m.rippleDeleteSelected()
        m.undo()
        assertTrue(m.canRedo)

        m.select(m.timeline.spine[0].id)
        m.liftSelected()
        assertTrue(!m.canRedo, "redo survived a divergent edit")
    }

    @Test
    fun `selection is dropped when undo removes the selected clip`() {
        val m = model()
        m.movePlayhead(RationalTime.ofSeconds(2.0, m.timeline.rate))
        m.bladeAtPlayhead()
        // Select the second half, which only exists after the blade.
        m.select(m.timeline.spine[1].id)
        m.undo()
        assertNull(m.selectedId, "the selection pointed at a clip that no longer exists")
    }

    // ── zoom ───────────────────────────────────────────────────────────────

    @Test
    fun `zoom is clamped so the timeline cannot collapse or explode`() {
        val m = model()
        repeat(40) { m.zoom(0.5f) }
        assertTrue(m.pixelsPerSecond >= 4f)
        repeat(60) { m.zoom(2f) }
        assertTrue(m.pixelsPerSecond <= 2000f)
    }

    @Test
    fun `zoom to fit puts the whole cut on screen`() {
        val m = model()
        m.zoomToFit(1200f)
        assertEquals(1200.0, m.timeline.contentEnd.seconds * m.pixelsPerSecond, 1.0)
    }
}
