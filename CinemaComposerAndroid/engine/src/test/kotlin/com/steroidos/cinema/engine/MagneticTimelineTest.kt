package com.steroidos.cinema.engine

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * The behaviours that make this a Final Cut timeline rather than a track
 * timeline. Ported from the iOS suite so the two platforms are held to the same
 * properties — if they diverge, the same project cuts differently on each.
 */
class MagneticTimelineTest {

    private val rate = FrameRate.FPS_24
    private fun secs(v: Double) = RationalTime.ofSeconds(v, rate)

    private fun clip(name: String, length: Double, role: Role = Role.VIDEO,
                     sourceDuration: RationalTime = RationalTime.ZERO) =
        TimelineItem(
            id = TimelineItem.nextId(),
            name = name,
            content = ItemContent.Media(MediaRef(name, name, sourceDuration = sourceDuration)),
            duration = secs(length),
            role = role,
        )

    private fun sequence(lengths: List<Double>): MagneticTimeline {
        var t = MagneticTimeline(format = TimelineFormat(rate = rate))
        lengths.forEachIndexed { i, len -> t = t.append(clip("C${i + 1}", len)) }
        return t
    }

    // ── magnetic storyline ─────────────────────────────────────────────────

    @Test
    fun `storyline positions are implicit and contiguous`() {
        val t = sequence(listOf(2.0, 3.0, 4.0))
        assertEquals(RationalTime.ZERO, t.spineStart(0))
        assertEquals(secs(2.0), t.spineStart(1))
        assertEquals(secs(5.0), t.spineStart(2))
        assertEquals(secs(9.0), t.duration)
    }

    @Test
    fun `ripple delete closes the gap`() {
        var t = sequence(listOf(2.0, 3.0, 4.0))
        t = t.rippleDelete(t.spine[1].id)
        assertEquals(2, t.spine.size)
        assertEquals(secs(6.0), t.duration)
        assertEquals(secs(2.0), t.spineStart(1))
    }

    @Test
    fun `lift leaves a gap and holds timing`() {
        var t = sequence(listOf(2.0, 3.0, 4.0))
        t = t.lift(t.spine[1].id)
        assertEquals(secs(9.0), t.duration)
        assertTrue(t.spine[1].content.isGap)
        assertEquals(secs(5.0), t.spineStart(2))
    }

    /**
     * The whole point of the magnetic model: sound is attached to its picture,
     * so removing a shot cannot leave the dialogue behind and out of sync.
     */
    @Test
    fun `connected audio travels with its shot`() {
        var t = sequence(listOf(2.0, 3.0, 4.0))
        val dx = clip("DX", 3.0, Role.DIALOGUE).copy(lane = -1)
        t = t.copy(spine = t.spine.toMutableList().also {
            it[1] = it[1].copy(connected = listOf(dx))
        })
        assertEquals(secs(2.0), t.placed(dx.id)?.start)

        // Shorten the clip in front; the dialogue must move with its anchor.
        t = t.rippleTrim(t.spine[0].id, EditEdge.TAIL, secs(1.0))
        assertEquals(secs(1.0), t.placed(dx.id)?.start)
    }

    @Test
    fun `deleting a shot takes its connected audio with it`() {
        var t = sequence(listOf(2.0, 3.0))
        val dx = clip("DX", 3.0, Role.DIALOGUE).copy(lane = -1)
        t = t.copy(spine = t.spine.toMutableList().also {
            it[1] = it[1].copy(connected = listOf(dx))
        })
        t = t.rippleDelete(t.spine[1].id)
        assertNull(t.placed(dx.id))
    }

    // ── blade ──────────────────────────────────────────────────────────────

    @Test
    fun `blade splits without changing total length`() {
        var t = sequence(listOf(6.0))
        val original = t.duration
        t = t.blade(t.spine[0].id, secs(2.0))
        assertEquals(2, t.spine.size)
        assertEquals(original, t.duration)
        assertEquals(secs(2.0), t.spine[0].duration)
        assertEquals(secs(4.0), t.spine[1].duration)
    }

    @Test
    fun `blade advances the tail into its source`() {
        var t = sequence(listOf(6.0))
        t = t.blade(t.spine[0].id, secs(2.0))
        assertEquals(secs(2.0), t.spine[1].sourceIn)
    }

    @Test
    fun `blade outside the clip is refused`() {
        val t = sequence(listOf(4.0))
        assertFailsWith<EditException> { t.blade(t.spine[0].id, secs(9.0)) }
        assertFailsWith<EditException> { t.blade(t.spine[0].id, RationalTime.ZERO) }
    }

    // ── the four trims ─────────────────────────────────────────────────────

    @Test
    fun `ripple trim changes sequence length`() {
        var t = sequence(listOf(4.0, 4.0))
        t = t.rippleTrim(t.spine[0].id, EditEdge.TAIL, secs(1.0))
        assertEquals(secs(7.0), t.duration)
        assertEquals(secs(3.0), t.spineStart(1))
    }

    @Test
    fun `roll moves the cut but not the length`() {
        var t = sequence(listOf(4.0, 4.0))
        val total = t.duration
        t = t.roll(t.spine[0].id, secs(1.0))
        assertEquals(total, t.duration)
        assertEquals(secs(5.0), t.spine[0].duration)
        assertEquals(secs(3.0), t.spine[1].duration)
        assertEquals(secs(1.0), t.spine[1].sourceIn)
    }

    @Test
    fun `slip changes source only and moves nothing`() {
        var t = sequence(listOf(4.0, 4.0))
        val total = t.duration
        val id = t.spine[1].id
        val startBefore = t.placed(id)?.start

        t = t.slip(id, secs(1.0))

        assertEquals(total, t.duration)
        assertEquals(startBefore, t.placed(id)?.start)
        assertEquals(secs(4.0), t.item(id)?.duration)
        assertEquals(secs(1.0), t.item(id)?.sourceIn)
    }

    @Test
    fun `slide moves the clip and neighbours absorb it`() {
        var t = sequence(listOf(4.0, 4.0, 4.0))
        val total = t.duration
        val middle = t.spine[1].id

        t = t.slide(middle, secs(1.0))

        assertEquals(total, t.duration)
        assertEquals(secs(5.0), t.placed(middle)?.start)
        assertEquals(secs(4.0), t.item(middle)?.duration)
        assertEquals(secs(5.0), t.spine[0].duration)
        assertEquals(secs(3.0), t.spine[2].duration)
    }

    @Test
    fun `trim cannot consume a whole clip`() {
        val t = sequence(listOf(4.0))
        assertFailsWith<EditException> { t.rippleTrim(t.spine[0].id, EditEdge.TAIL, secs(4.0)) }
    }

    @Test
    fun `trimming into media that does not exist is refused`() {
        var t = MagneticTimeline(format = TimelineFormat(rate = rate))
        // A bounded source fully consumed: no handles either side.
        t = t.append(clip("BOUNDED", 4.0, sourceDuration = secs(4.0)))
        assertFailsWith<EditException> { t.rippleTrim(t.spine[0].id, EditEdge.TAIL, secs(-1.0)) }
    }

    @Test
    fun `a locked clip refuses to be trimmed`() {
        var t = sequence(listOf(4.0, 4.0))
        t = t.copy(spine = t.spine.toMutableList().also { it[0] = it[0].copy(isLocked = true) })
        assertFailsWith<EditException> { t.rippleTrim(t.spine[0].id, EditEdge.TAIL, secs(1.0)) }
    }

    // ── connecting ─────────────────────────────────────────────────────────

    @Test
    fun `connect anchors to the shot under the playhead`() {
        var t = sequence(listOf(4.0, 4.0))
        val title = clip("TITLE", 1.0, Role.TITLES)
        t = t.connect(title, secs(5.0), 1)
        val placed = t.placedItems.firstOrNull { it.item.name == "TITLE" }
        assertNotNull(placed)
        assertEquals(secs(5.0), placed.start)
        assertEquals(t.spine[1].id, placed.anchorId)
    }

    @Test
    fun `lane zero is rejected`() {
        val t = sequence(listOf(4.0))
        assertFailsWith<EditException> { t.connect(clip("X", 1.0), RationalTime.ZERO, 0) }
    }

    // ── auditions carry cost and picture ───────────────────────────────────

    @Test
    fun `picking a take moves what the cut cost`() {
        var t = sequence(listOf(4.0))
        val id = t.spine[0].id
        val cheap = Take("t-cheap", "kling", 10.0, mediaUrl = "file:///m/cheap.mp4")
        val dear = Take("t-dear", "runway", 90.0, mediaUrl = "file:///m/dear.mp4")
        t = t.addTake(cheap, id)
        t = t.addTake(dear, id)

        assertEquals(90.0, t.costOfCut, 0.001)
        assertEquals(10.0, t.costOfUnusedTakes, 0.001)

        t = t.selectTake(cheap.id, id)
        assertEquals(10.0, t.costOfCut, 0.001)
        assertEquals(90.0, t.costOfUnusedTakes, 0.001)
    }

    /** Choosing a take has to change the picture, not only the bill. */
    @Test
    fun `choosing a take swaps the clip's media`() {
        var t = sequence(listOf(4.0))
        val id = t.spine[0].id
        val a = Take("t-a", "runway", 2.38, mediaUrl = "file:///m/take1.mp4")
        val b = Take("t-b", "luma", 1.90, mediaUrl = "file:///m/take2.mp4")
        t = t.addTake(a, id).addTake(b, id)

        t = t.selectTake(a.id, id)
        assertEquals("file:///m/take1.mp4", t.item(id)?.content?.mediaRef?.url)

        t = t.selectTake(b.id, id)
        assertEquals("file:///m/take2.mp4", t.item(id)?.content?.mediaRef?.url)
    }

    @Test
    fun `picking an unrendered take leaves the picture alone`() {
        var t = sequence(listOf(4.0))
        val id = t.spine[0].id
        val rendered = Take("t-r", "runway", 2.38, mediaUrl = "file:///m/a.mp4")
        val pending = Take("t-p", "kling", 1.33)
        t = t.addTake(rendered, id).addTake(pending, id)

        t = t.selectTake(rendered.id, id).selectTake(pending.id, id)
        assertEquals("file:///m/a.mp4", t.item(id)?.content?.mediaRef?.url)
        assertFalse(pending.isRendered)
    }

    // ── linking rendered footage ───────────────────────────────────────────

    @Test
    fun `rendered files attach to the clips they came from`() {
        var t = MagneticTimeline(format = TimelineFormat(rate = rate))
        t = t.append(clip("S001-0001", 4.0)).append(clip("S001-0002", 4.0))
        assertEquals(0, t.mediaCoverage.first)

        val (linked, count) = t.linkMedia(mapOf(
            "S001-0001" to "file:///m/S001-0001-take1.mp4",
            "S001-0002" to "file:///m/S001-0002-take1.mp4",
        ))
        assertEquals(2, count)
        assertEquals(2, linked.mediaCoverage.first)
        assertEquals(2, linked.mediaCoverage.second)
        assertFalse(linked.spine[0].isMissingMedia)
    }

    @Test
    fun `a split shot's segment id does not match the whole shot`() {
        var t = MagneticTimeline(format = TimelineFormat(rate = rate))
        t = t.append(clip("S001-0004", 14.0))
        val (_, segmentLinked) = t.linkMedia(mapOf("S001-0004#1" to "file:///m/a.mp4"))
        assertEquals(0, segmentLinked)
        val (_, directLinked) = t.linkMedia(mapOf("S001-0004" to "file:///m/a.mp4"))
        assertEquals(1, directLinked)
    }

    @Test
    fun `linking reaches connected clips too`() {
        var t = MagneticTimeline(format = TimelineFormat(rate = rate))
        val voice = clip("S001-0001-dx", 4.0, Role.DIALOGUE).copy(lane = -1)
        t = t.append(clip("S001-0001", 4.0).copy(connected = listOf(voice)))
        val (_, linked) = t.linkMedia(mapOf(
            "S001-0001" to "file:///m/a.mp4",
            "S001-0001-dx" to "file:///m/a.mp3",
        ))
        assertEquals(2, linked)
    }

    // ── housekeeping ───────────────────────────────────────────────────────

    @Test
    fun `a valid sequence reports no problems`() {
        var t = sequence(listOf(2.0, 3.0, 4.0))
        t = t.blade(t.spine[1].id, secs(3.0))
        assertTrue(t.validate().isEmpty(), t.validate().toString())
    }

    @Test
    fun `tidy collapses consecutive gaps`() {
        var t = sequence(listOf(2.0, 3.0, 4.0))
        t = t.lift(t.spine[1].id)
        t = t.lift(t.spine[2].id)
        val tidied = t.tidy()
        // The trailing gaps are dropped entirely, leaving just the first clip.
        assertEquals(1, tidied.spine.size)
        assertEquals(secs(2.0), tidied.duration)
    }

    @Test
    fun `lane order draws positive lanes above the storyline`() {
        var t = sequence(listOf(4.0))
        t = t.connect(clip("TITLE", 1.0, Role.TITLES), RationalTime.ZERO, 1)
        t = t.connect(clip("SCORE", 4.0, Role.MUSIC), RationalTime.ZERO, -2)
        assertEquals(listOf(1, 0, -2), t.laneOrder)
    }

    @Test
    fun `an edit returns a new timeline and leaves the old one alone`() {
        val before = sequence(listOf(4.0, 4.0))
        val after = before.rippleTrim(before.spine[0].id, EditEdge.TAIL, secs(1.0))
        assertEquals(secs(8.0), before.duration, "the original must be untouched")
        assertEquals(secs(7.0), after.duration)
    }

    // ── blading across lanes ───────────────────────────────────────────────

    /**
     * Final Cut's Blade All cuts everything the playhead crosses, whatever lane
     * it is on. A music bed running under four shots has to be cuttable where
     * the playhead is, not only at a storyline edit.
     */
    @Test
    fun `a connected clip can be bladed`() {
        val rate = FrameRate.FPS_24
        fun at(seconds: Double) = RationalTime.ofSeconds(seconds, rate)

        val music = TimelineItem(
            id = "music",
            name = "Score",
            content = ItemContent.Media(
                MediaRef("a-music", "score.wav", null, at(30.0),
                         hasVideo = false, hasAudio = true)
            ),
            duration = at(10.0),
            lane = -1,
            offset = at(1.0),
            role = Role.MUSIC,
        )
        val shot = TimelineItem(
            id = "shot",
            name = "Shot",
            content = ItemContent.Media(MediaRef("a-shot", "shot.mp4", null, at(20.0))),
            duration = at(12.0),
            connected = listOf(music),
        )
        val timeline = MagneticTimeline(spine = listOf(shot))

        // The music starts at 1s and runs to 11s; cut it at 4s.
        val bladed = timeline.blade("music", at(4.0))

        val pieces = bladed.placedItems.filter { it.lane == -1 }.sortedBy { it.start.seconds }
        assertEquals(2, pieces.size, "the connected clip did not split in two")

        assertEquals(1.0, pieces[0].start.seconds, 1e-9)
        assertEquals(4.0, pieces[0].end.seconds, 1e-9)
        assertEquals(4.0, pieces[1].start.seconds, 1e-9)
        assertEquals(11.0, pieces[1].end.seconds, 1e-9)

        // The source carries on across the cut rather than restarting.
        assertEquals(
            pieces[0].item.sourceIn.seconds + pieces[0].item.duration.seconds,
            pieces[1].item.sourceIn.seconds,
            1e-9,
        )
        // The storyline is untouched.
        assertEquals(1, bladed.spine.size)
        assertEquals(12.0, bladed.duration.seconds, 1e-9)
    }

    @Test
    fun `blading a connected clip outside its own span is refused`() {
        val rate = FrameRate.FPS_24
        fun at(seconds: Double) = RationalTime.ofSeconds(seconds, rate)

        val music = TimelineItem(
            id = "music", name = "Score",
            content = ItemContent.Media(
                MediaRef("a-music", "score.wav", null, at(30.0), hasVideo = false, hasAudio = true)
            ),
            duration = at(2.0), lane = -1, offset = at(1.0), role = Role.MUSIC,
        )
        val shot = TimelineItem(
            id = "shot", name = "Shot",
            content = ItemContent.Media(MediaRef("a-shot", "shot.mp4", null, at(20.0))),
            duration = at(12.0), connected = listOf(music),
        )
        val timeline = MagneticTimeline(spine = listOf(shot))

        // The music ends at 3s. A blade at 8s crosses the shot, not the music.
        assertFailsWith<EditException> { timeline.blade("music", at(8.0)) }
    }

    @Test
    fun `blading an item that is in no lane at all still fails clearly`() {
        val timeline = MagneticTimeline(spine = listOf(clip("a", 4.0)))
        val error = assertFailsWith<EditException> {
            timeline.blade("nothing-like-this", RationalTime.ofSeconds(1.0, timeline.rate))
        }
        assertTrue(error.message!!.contains("nothing-like-this"), error.message!!)
    }
}
