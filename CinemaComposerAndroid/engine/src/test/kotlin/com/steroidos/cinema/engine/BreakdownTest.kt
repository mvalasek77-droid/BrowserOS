package com.steroidos.cinema.engine

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

class BreakdownTest {

    private val feature = FilmSpec(
        title = "Nightfall",
        runtimeMinutes = 96.0,
        tier = ProductionTier.STANDARD,
        genre = Genre.THRILLER,
        seed = 7L,
    )

    // ── The generator ────────────────────────────────────────────────────────

    @Test
    fun `the same seed yields the same sequence`() {
        val a = SeededRandom(99uL)
        val b = SeededRandom(99uL)
        repeat(50) { assertEquals(a.nextDouble(), b.nextDouble(), 0.0) }
    }

    @Test
    fun `a different seed yields a different sequence`() {
        val a = SeededRandom(99uL)
        val b = SeededRandom(100uL)
        assertNotEquals(a.nextDouble(), b.nextDouble())
    }

    @Test
    fun `draws stay inside the unit interval`() {
        val random = SeededRandom(3uL)
        repeat(10_000) {
            val value = random.nextDouble()
            assertTrue(value >= 0.0 && value < 1.0, "drew $value")
        }
    }

    @Test
    fun `draws spread across the range`() {
        // A generator that returns a constant would pass every test above.
        val random = SeededRandom(11uL)
        val buckets = IntArray(10)
        repeat(10_000) { buckets[(random.nextDouble() * 10).toInt().coerceAtMost(9)]++ }
        for ((index, count) in buckets.withIndex()) {
            assertTrue(count > 700, "bucket $index held only $count of 10,000")
        }
    }

    // ── Shape of the breakdown ───────────────────────────────────────────────

    @Test
    fun `a ninety-six minute thriller breaks down into a feature's worth of shots`() {
        val breakdown = Breakdown.make(feature)
        // 5760s at the thriller's 5.5s average.
        assertEquals(1047, breakdown.shotCount)
        assertEquals(44, breakdown.sceneCount)
        assertEquals(5.5, breakdown.averageShotSeconds, 0.05)
    }

    @Test
    fun `the shots add up to the runtime`() {
        // The whole budget is derived from this total. If the shot list comes in
        // under the runtime, every per-minute figure quietly overstates value.
        for (minutes in listOf(1.0, 7.0, 22.0, 96.0, 150.0)) {
            for (genre in Genre.entries) {
                val breakdown = Breakdown.make(
                    feature.copy(runtimeMinutes = minutes, genre = genre),
                )
                assertEquals(
                    minutes * 60.0, breakdown.totalShotSeconds, 0.011,
                    "$genre at $minutes min summed to ${breakdown.totalShotSeconds}",
                )
            }
        }
    }

    @Test
    fun `no shot is shorter than half a second`() {
        for (minutes in listOf(0.5, 1.0, 96.0)) {
            val breakdown = Breakdown.make(feature.copy(runtimeMinutes = minutes))
            val shortest = breakdown.shots.minOf { it.seconds }
            assertTrue(shortest >= 0.5, "$minutes min produced a ${shortest}s shot")
        }
    }

    @Test
    fun `shot lengths actually vary`() {
        val lengths = Breakdown.make(feature).shots.map { it.seconds }.distinct()
        assertTrue(lengths.size > 100, "only ${lengths.size} distinct shot lengths")
    }

    @Test
    fun `the same spec always produces the same shot list`() {
        // A budget that changes every time you open it is not a budget.
        assertEquals(Breakdown.make(feature).shots, Breakdown.make(feature).shots)
    }

    @Test
    fun `a different seed produces a different shot list`() {
        val a = Breakdown.make(feature)
        val b = Breakdown.make(feature.copy(seed = 8L))
        assertNotEquals(a.shots, b.shots)
        // …but the same amount of film.
        assertEquals(a.totalShotSeconds, b.totalShotSeconds, 0.011)
    }

    @Test
    fun `shot ids are unique and carry their scene`() {
        val breakdown = Breakdown.make(feature)
        assertEquals(breakdown.shotCount, breakdown.shots.map { it.id }.distinct().size)
        for (shot in breakdown.shots) {
            assertTrue(shot.id.startsWith("S" + shot.scene.toString().padStart(3, '0')), shot.id)
        }
        assertEquals("S001-0001", breakdown.shots.first().id)
    }

    @Test
    fun `scenes run in order and cover the film`() {
        val breakdown = Breakdown.make(feature)
        assertEquals(1, breakdown.shots.first().scene)
        assertEquals(breakdown.sceneCount, breakdown.shots.last().scene)
        val scenes = breakdown.shots.map { it.scene }
        assertEquals(scenes.sorted(), scenes, "scene numbers must not go backwards")
    }

    @Test
    fun `an empty runtime breaks down into nothing rather than crashing`() {
        val breakdown = Breakdown.make(feature.copy(runtimeMinutes = 0.0))
        assertEquals(0, breakdown.shotCount)
        assertEquals(0.0, breakdown.averageShotSeconds, 0.0)
        assertEquals(0.0, breakdown.workload.finalVideoSeconds, 0.0)
    }

    // ── What the flags mean ──────────────────────────────────────────────────

    @Test
    fun `genre drives how much of the film is dialogue`() {
        fun dialogueShare(genre: Genre): Double {
            val breakdown = Breakdown.make(feature.copy(genre = genre))
            return breakdown.dialogueShotCount.toDouble() / breakdown.shotCount
        }
        // Over a thousand draws these land close to the declared ratio.
        assertEquals(Genre.DOCUMENTARY.dialogueRatio, dialogueShare(Genre.DOCUMENTARY), 0.05)
        assertEquals(Genre.ACTION.dialogueRatio, dialogueShare(Genre.ACTION), 0.05)
        assertTrue(dialogueShare(Genre.DOCUMENTARY) > dialogueShare(Genre.ACTION))
    }

    @Test
    fun `an action film routes far more shots to the hero generator than a drama`() {
        fun heroShare(genre: Genre): Double {
            val breakdown = Breakdown.make(feature.copy(genre = genre))
            return breakdown.heroShotCount.toDouble() / breakdown.shotCount
        }
        assertTrue(
            heroShare(Genre.ACTION) > heroShare(Genre.DRAMA) + 0.25,
            "action ${heroShare(Genre.ACTION)} vs drama ${heroShare(Genre.DRAMA)}",
        )
    }

    @Test
    fun `a hand route beats the heuristic both ways`() {
        val base = Breakdown.make(feature)
        val body = base.shots.first { !it.needsHeroGenerator }
        val hero = base.shots.first { it.needsHeroGenerator }

        val overridden = Breakdown.make(
            feature.copy(forcedHeroShotIds = setOf(body.id), forcedBodyShotIds = setOf(hero.id)),
        )
        assertTrue(overridden.shot(body.id)!!.needsHeroGenerator, "promotion ignored")
        assertTrue(!overridden.shot(hero.id)!!.needsHeroGenerator, "demotion ignored")
    }

    @Test
    fun `an override changes routing without changing the cut`() {
        // The producer re-routes a shot; they do not expect the film to be
        // re-diced underneath them.
        val base = Breakdown.make(feature)
        val target = base.shots.first { !it.needsHeroGenerator }
        val overridden = Breakdown.make(feature.copy(forcedHeroShotIds = setOf(target.id)))
        assertEquals(
            base.shots.map { it.id to it.seconds },
            overridden.shots.map { it.id to it.seconds },
        )
    }

    // ── Workload ────────────────────────────────────────────────────────────

    @Test
    fun `voice and lipsync follow the dialogue shots`() {
        val breakdown = Breakdown.make(feature)
        val dialogueSeconds = breakdown.shots.filter { it.hasDialogue }.sumOf { it.seconds }
        assertEquals(dialogueSeconds, breakdown.workload.lipsyncSeconds, 1e-9)
        assertEquals(dialogueSeconds / 60.0, breakdown.workload.voiceMinutes, 1e-9)
    }

    @Test
    fun `generated footage is the cut times the takes per keeper`() {
        val breakdown = Breakdown.make(feature.copy(takesPerKeeperOverride = 3.0))
        assertEquals(
            breakdown.workload.finalVideoSeconds * 3.0,
            breakdown.workload.generatedVideoSeconds,
            1e-6,
        )
    }

    @Test
    fun `a theatrical master stores far more than an animatic`() {
        val draft = Breakdown.make(feature.copy(tier = ProductionTier.DRAFT)).workload
        val premium = Breakdown.make(feature.copy(tier = ProductionTier.PREMIUM)).workload
        assertTrue(premium.storageGb > draft.storageGb * 8, "4K is 16× the pixels of 540p")
        assertTrue(premium.upscaleSeconds > 0.0)
        assertEquals(0.0, draft.upscaleSeconds, 0.0, "an animatic is not upscaled")
    }

    @Test
    fun `takes per keeper never drops below one`() {
        // You cannot generate a shot fewer than once.
        val breakdown = Breakdown.make(feature.copy(takesPerKeeperOverride = 0.1))
        assertEquals(1.0, breakdown.spec.resolvedTakesPerKeeper, 1e-9)
        assertEquals(
            breakdown.workload.finalVideoSeconds,
            breakdown.workload.generatedVideoSeconds,
            1e-6,
        )
    }

    @Test
    fun `review hours and script passes scale with the tier`() {
        val draft = Breakdown.make(feature.copy(tier = ProductionTier.DRAFT)).workload
        val premium = Breakdown.make(feature.copy(tier = ProductionTier.PREMIUM)).workload
        assertTrue(premium.reviewHours > draft.reviewHours * 5)
        assertTrue(premium.scriptTokens > draft.scriptTokens * 2)
        assertEquals(96.0 * 0.15, draft.reviewHours, 1e-9)
        assertEquals(96.0 * 1.00, premium.reviewHours, 1e-9)
    }
}
