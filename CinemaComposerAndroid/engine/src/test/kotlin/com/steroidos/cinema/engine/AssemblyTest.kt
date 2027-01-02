package com.steroidos.cinema.engine

import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class AssemblyTest {

    private val feature = FilmSpec(
        title = "Nightfall",
        runtimeMinutes = 96.0,
        tier = ProductionTier.STANDARD,
        genre = Genre.THRILLER,
        seed = 7L,
    )

    private fun shippedRack(): ToolRegistry {
        var registry = ToolRegistry()
        for (pack in ToolPack.builtIn()) registry = registry.installing(pack).first
        return registry
    }

    @Test
    fun `a breakdown becomes a storyline, one clip per shot, in order`() {
        val breakdown = Breakdown.make(feature)
        val cut = Assembly.cut(breakdown)

        assertEquals(breakdown.shotCount, cut.spine.size)
        assertEquals(breakdown.shots.map { it.id }, cut.spine.map { it.id })
        assertEquals(emptyList(), cut.spine.flatMap { it.connected }, "nothing is connected yet")
    }

    @Test
    fun `every clip is as long as the shot it was priced from`() {
        val breakdown = Breakdown.make(feature)
        val cut = Assembly.cut(breakdown, rate = FrameRate.FPS_24)
        val halfFrame = 1.0 / 48.0

        for ((index, item) in cut.spine.withIndex()) {
            val shot = breakdown.shots[index]
            assertTrue(
                abs(item.duration.seconds - shot.seconds) <= halfFrame,
                "${shot.id}: ${shot.seconds}s became ${item.duration.seconds}s",
            )
        }
    }

    @Test
    fun `a short scene assembles to the length it was planned at`() {
        // Over a whole feature each clip is rounded to the nearest frame, so the
        // total drifts by up to half a frame a shot; over one scene it does not.
        val breakdown = Breakdown.make(feature.copy(runtimeMinutes = 2.0))
        val cut = Assembly.cut(breakdown)
        val planned = breakdown.totalShotSeconds
        val assembled = cut.spine.sumOf { it.duration.seconds }
        assertTrue(
            abs(assembled - planned) < 0.5,
            "planned ${planned}s, assembled ${assembled}s",
        )
    }

    @Test
    fun `a clip asks for the render that belongs to it`() {
        // The asset id is what links a finished file back onto the clip. If it
        // drifts from the planner's render target id, a whole run of footage
        // comes back and lands on nothing.
        val breakdown = Breakdown.make(feature)
        val plan = Planner.plan(breakdown, shippedRack(), PlanningStrategy.BEST, measure = false)
        val cut = Assembly.cut(breakdown, plan = plan)

        val assetIds = cut.spine.mapNotNull { (it.content as? ItemContent.Media)?.ref?.assetId }
        assertEquals(breakdown.shotCount, assetIds.size)
        // Every asset is a shot in this breakdown — its own, or the one the plan
        // is serving it from. None is invented.
        val shotIds = breakdown.shots.map { it.id }.toSet()
        assertTrue(assetIds.all { it in shotIds })
        // A shot the plan generates in its own right points at itself.
        for (item in cut.spine) {
            if (item.id in plan.reuseSources) continue
            assertEquals(
                item.id, (item.content as ItemContent.Media).ref.assetId,
                "${item.id} is not reused but does not point at its own render",
            )
        }
    }

    @Test
    fun `a clip knows what it will be generated from and what by`() {
        val breakdown = Breakdown.make(feature)
        val plan = Planner.plan(breakdown, shippedRack(), PlanningStrategy.BEST, measure = false)
        val cut = Assembly.cut(breakdown, plan = plan)

        for (item in cut.spine) {
            assertTrue(!item.provenance.prompt.isNullOrBlank(), "${item.id} has no prompt")
            assertTrue(item.provenance.toolId != null, "${item.id} was not budgeted to any tool")
        }
        // Every hero shot was costed against a generator good enough to be one.
        // Under "best look" that can be the same tool the body of the film uses
        // — the highest-quality generator wins both buckets, and that is the
        // correct answer to "best look", not a routing failure.
        val rack = shippedRack()
        val shotsById = breakdown.shots.associateBy { it.id }
        for (item in cut.spine) {
            if (!shotsById.getValue(item.id).needsHeroGenerator) continue
            val tool = rack.tool(item.provenance.toolId!!)!!
            assertTrue(tool.quality >= 0.84, "${item.id} was costed against ${tool.id}")
        }
    }

    @Test
    fun `a reused shot points at the render that serves it`() {
        val breakdown = Breakdown.make(feature)
        val plan = Planner.plan(breakdown, shippedRack(), PlanningStrategy.BEST, measure = false)
        val cut = Assembly.cut(breakdown, plan = plan)
        assertTrue(plan.reuseSources.isNotEmpty(), "nothing was reused, so nothing to check")

        val shotsById = breakdown.shots.associateBy { it.id }
        for ((reusedId, sourceId) in plan.reuseSources) {
            val item = cut.spine.first { it.id == reusedId }
            val ref = (item.content as ItemContent.Media).ref
            assertEquals(sourceId, ref.assetId, "$reusedId does not point at its source")
            // And it must not ask for more picture than that render contains.
            assertTrue(
                shotsById.getValue(sourceId).seconds >= shotsById.getValue(reusedId).seconds,
                "$reusedId is longer than the $sourceId render serving it",
            )
            assertTrue(
                ref.sourceDuration.seconds + 1e-9 >= item.duration.seconds,
                "$reusedId runs past the end of its footage",
            )
            assertTrue(item.name.contains("reuses $sourceId"), item.name)
        }
    }

    @Test
    fun `one render fills every clip that shares it`() {
        val breakdown = Breakdown.make(feature)
        val plan = Planner.plan(breakdown, shippedRack(), PlanningStrategy.BEST, measure = false)
        val cut = Assembly.cut(breakdown, plan = plan)

        val (reusedId, sourceId) = plan.reuseSources.entries.first().toPair()
        val (linked, count) = cut.linkMedia(mapOf(sourceId to "file:///tmp/$sourceId.mp4"))
        assertTrue(count >= 2, "one render filled only $count clip(s)")

        assertEquals(
            "file:///tmp/$sourceId.mp4",
            (linked.spine.first { it.id == sourceId }.content as ItemContent.Media).ref.url,
        )
        assertEquals(
            "file:///tmp/$sourceId.mp4",
            (linked.spine.first { it.id == reusedId }.content as ItemContent.Media).ref.url,
            "the reused clip was not filled by the render it was costed against",
        )
    }

    @Test
    fun `no clip in an assembled cut is left with nothing to fill it`() {
        // The budget has already deducted the reused shots. If assembly leaves
        // them pointing at an asset no task renders, the producer pays for a
        // film with holes in it.
        val breakdown = Breakdown.make(feature)
        val plan = Planner.plan(breakdown, shippedRack(), PlanningStrategy.BEST, measure = false)
        val cut = Assembly.cut(breakdown, plan = plan)

        val rendered = plan.tasks
            .filter { !it.isExplorationPass }
            .flatMap { task -> task.renderTargets.map { it.id.substringBefore('#') } }
            .toSet()
        val orphans = cut.spine
            .mapNotNull { (it.content as? ItemContent.Media)?.ref?.assetId }
            .filter { it !in rendered }
            .distinct()
        assertEquals(emptyList(), orphans, "${orphans.size} assets are never generated")
    }

    @Test
    fun `without a plan a clip still knows its prompt but claims no tool`() {
        val cut = Assembly.cut(Breakdown.make(feature.copy(runtimeMinutes = 2.0)))
        for (item in cut.spine) {
            assertTrue(!item.provenance.prompt.isNullOrBlank())
            assertNull(item.provenance.toolId, "a tool was claimed with no plan to claim it from")
        }
    }

    @Test
    fun `an assembled cut has no handles, because a generator gives you no handles`() {
        val cut = Assembly.cut(Breakdown.make(feature.copy(runtimeMinutes = 2.0)))
        for (item in cut.spine) {
            val ref = (item.content as ItemContent.Media).ref
            assertEquals(RationalTime.ZERO, item.sourceIn, "${item.id} claims handles it has not got")
            assertEquals(item.duration, ref.sourceDuration, "${item.id} claims unrendered material")
        }
    }

    @Test
    fun `buying handles gives the trims somewhere to go`() {
        val cut = Assembly.cut(
            Breakdown.make(feature.copy(runtimeMinutes = 2.0)), handleSeconds = 0.5,
        )
        for (item in cut.spine) {
            val ref = (item.content as ItemContent.Media).ref
            assertTrue(item.sourceIn.seconds > 0.0)
            assertTrue(
                ref.sourceDuration.seconds >= item.duration.seconds + 0.9,
                "${item.id} has handles on one side only",
            )
        }
    }

    @Test
    fun `negative handles are treated as none rather than as a negative trim`() {
        val cut = Assembly.cut(
            Breakdown.make(feature.copy(runtimeMinutes = 1.0)), handleSeconds = -5.0,
        )
        assertTrue(cut.spine.all { it.sourceIn == RationalTime.ZERO })
    }

    @Test
    fun `a scene can be assembled on its own`() {
        val breakdown = Breakdown.make(feature)
        val cut = Assembly.cut(breakdown, sceneRange = 3..3)

        val expected = breakdown.shots.filter { it.scene == 3 }
        assertEquals(expected.size, cut.spine.size)
        assertTrue(expected.isNotEmpty(), "scene 3 is empty")
        assertEquals(expected.map { it.id }, cut.spine.map { it.id })
        assertTrue(cut.name.contains("scene 3"), cut.name)
        assertEquals(
            Assembly.sceneSeconds(breakdown, 3), expected.sumOf { it.seconds }, 1e-9,
        )
    }

    @Test
    fun `a span of scenes can be assembled together`() {
        val breakdown = Breakdown.make(feature)
        val cut = Assembly.cut(breakdown, sceneRange = 2..4)
        assertEquals(setOf(2, 3, 4), cut.spine.map { it.id.take(4) }.map {
            it.removePrefix("S").toInt()
        }.toSet())
        assertTrue(cut.name.contains("scenes 2"), cut.name)
    }

    @Test
    fun `the sequence is mastered at the tier's resolution`() {
        val draft = Assembly.cut(Breakdown.make(feature.copy(tier = ProductionTier.DRAFT, runtimeMinutes = 1.0)))
        val premium = Assembly.cut(Breakdown.make(feature.copy(tier = ProductionTier.PREMIUM, runtimeMinutes = 1.0)))
        assertEquals(960, draft.format.width)
        assertEquals(540, draft.format.height)
        assertEquals(3840, premium.format.width)
        assertEquals(2160, premium.format.height)
    }

    @Test
    fun `an empty film assembles to an empty sequence rather than failing`() {
        val cut = Assembly.cut(Breakdown.make(feature.copy(runtimeMinutes = 0.0)))
        assertEquals(emptyList(), cut.spine)
        assertEquals(RationalTime.ZERO, cut.duration)
    }

    @Test
    fun `a clip name says what made it expensive`() {
        val breakdown = Breakdown.make(feature)
        val cut = Assembly.cut(breakdown)
        val shotsById = breakdown.shots.associateBy { it.id }

        for (item in cut.spine) {
            val shot = shotsById.getValue(item.id)
            assertEquals(shot.needsHeroGenerator, item.name.contains("hero"), item.name)
            assertEquals(shot.hasDialogue, item.name.contains("dial"), item.name)
        }
    }

    @Test
    fun `dialogue shots carry audio and silent ones do not`() {
        val breakdown = Breakdown.make(feature)
        val cut = Assembly.cut(breakdown)
        val shotsById = breakdown.shots.associateBy { it.id }

        for (item in cut.spine) {
            val ref = (item.content as ItemContent.Media).ref
            assertEquals(shotsById.getValue(item.id).hasDialogue, ref.hasAudio, item.id)
            assertTrue(ref.hasVideo)
        }
    }

    @Test
    fun `an assembled cut is a valid magnetic timeline`() {
        val cut = Assembly.cut(Breakdown.make(feature.copy(runtimeMinutes = 3.0)))
        // The storyline butts up with no gaps: position n ends where n+1 starts.
        var running = RationalTime.ZERO
        for (item in cut.spine) {
            assertEquals(running, cut.placed(item.id)!!.start, "${item.id} is not butted up")
            running += item.duration
        }
        assertEquals(running, cut.duration)
    }

    @Test
    fun `nothing is rendered yet`() {
        // The whole cut is holes of the right length. A clip that claimed a URL
        // here would show as playable and then fail at prepare time.
        val cut = Assembly.cut(Breakdown.make(feature.copy(runtimeMinutes = 2.0)))
        for (item in cut.spine) {
            assertNull((item.content as ItemContent.Media).ref.url, "${item.id} claims footage")
        }
    }
}
