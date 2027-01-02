package com.steroidos.cinema.editor

import com.steroidos.cinema.ai.AiStudio
import com.steroidos.cinema.engine.AdvisorAction
import com.steroidos.cinema.engine.Assembly
import com.steroidos.cinema.engine.Breakdown
import com.steroidos.cinema.engine.EfficiencyPass
import com.steroidos.cinema.engine.Genre
import com.steroidos.cinema.engine.ItemContent
import com.steroidos.cinema.engine.PlanningStrategy
import com.steroidos.cinema.engine.Planner
import com.steroidos.cinema.engine.ProductionTier
import com.steroidos.cinema.engine.ToolPack
import com.steroidos.cinema.engine.ToolRegistry
import com.steroidos.cinema.platform.InMemoryKeyVault
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import java.io.File
import java.nio.file.Files
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * Planning as the producer does it: describe the film, read what it costs, take
 * the advice, then lay the shot list into the timeline and generate it.
 */
class PlanningFlowTest {

    private lateinit var mediaRoot: File

    @BeforeTest
    fun setUp() {
        // Unconfined, so the replan coroutine completes before the call returns
        // and the test can read the result without polling.
        Dispatchers.setMain(Dispatchers.Unconfined)
        mediaRoot = Files.createTempDirectory("ccp-plan").toFile()
    }

    @AfterTest
    fun tearDown() {
        Dispatchers.resetMain()
        mediaRoot.deleteRecursively()
    }

    private fun shippedRack(): ToolRegistry {
        var registry = ToolRegistry()
        for (pack in ToolPack.builtIn()) registry = registry.installing(pack).first
        return registry
    }

    private fun model(): EditorViewModel = EditorViewModel(
        AiStudio(InMemoryKeyVault(), mediaRoot, initialRegistry = shippedRack()),
        planningContext = Dispatchers.Unconfined,
    )

    /** A runtime small enough to keep these tests quick but real. */
    private fun EditorViewModel.short(minutes: Double = 4.0) =
        describe(spec.copy(runtimeMinutes = minutes, genre = Genre.THRILLER, seed = 7L))

    // ── The number appears ───────────────────────────────────────────────────

    @Test
    fun `the film is priced as soon as the room opens`() {
        val model = model()
        val budget = model.budget
        assertNotNull(budget, "nothing was priced")
        assertTrue(budget.total > 0.0)
        assertTrue(budget.shotCount > 0)
        assertTrue(model.isPlanning.not(), "still planning after the run completed")
    }

    @Test
    fun `describing a different film reprices it`() {
        val model = model()
        model.short(4.0)
        val short = model.budget!!.total
        model.short(40.0)
        val long = model.budget!!.total
        assertTrue(long > short * 5, "40 min cost $long against 4 min at $short")
    }

    @Test
    fun `changing the strategy reprices without changing the cut`() {
        val model = model()
        model.short()
        model.chooseStrategy(PlanningStrategy.BEST)
        val best = model.budget!!
        model.chooseStrategy(PlanningStrategy.CHEAPEST)
        val cheap = model.budget!!
        assertTrue(cheap.total < best.total)
        assertEquals(best.shotCount, cheap.shotCount, "the film itself did not change")
    }

    @Test
    fun `switching a saving off costs money and switching it back on returns it`() {
        val model = model()
        model.short()
        val before = model.budget!!.total
        model.togglePass(EfficiencyPass.GRANULARITY_FIT)
        assertTrue(model.budget!!.total > before, "turning billing fit off cost nothing")
        model.togglePass(EfficiencyPass.GRANULARITY_FIT)
        assertEquals(before, model.budget!!.total, 1e-6)
    }

    @Test
    fun `quoting the whole rack differs from quoting what this device can run`() {
        val model = model()
        model.short()
        assertTrue(model.budget!!.isComplete, "the whole rack should staff the film")

        model.quoteAgainstWholeRack(false)
        // No keys are stored in this vault, so the key-gated vendors drop out.
        assertTrue(model.budget!!.gaps.isNotEmpty(), "a device with no keys can run everything?")
        assertTrue(model.budget!!.isComplete.not())
    }

    @Test
    fun `with no generators at all the room says so rather than quoting nothing`() {
        val model = EditorViewModel(
            AiStudio(InMemoryKeyVault(), mediaRoot, initialRegistry = ToolRegistry()),
            planningContext = Dispatchers.Unconfined,
        )
        // An empty rack still produces a budget — human review is not a vendor —
        // but it is all gaps and says so.
        val budget = model.budget
        assertNotNull(budget)
        assertTrue(budget.isComplete.not())
        assertTrue(budget.gaps.size >= 10)
    }

    @Test
    fun `the editor works with no studio and simply does not plan`() {
        val model = EditorViewModel()
        assertNull(model.budget)
        assertNull(model.plan)
        assertEquals(emptyList(), model.advice)
        // …and the cutting half is untouched.
        model.bladeAtPlayhead()
        assertTrue(model.timeline.spine.isNotEmpty())
    }

    // ── Advice ───────────────────────────────────────────────────────────────

    @Test
    fun `taking the advice applies it and reprices`() {
        val model = model()
        model.short()
        model.describe(model.spec.copy(tier = ProductionTier.PREMIUM))
        val before = model.budget!!.total

        val drop = model.advice.firstOrNull { it.action is AdvisorAction.SetTier }
        assertNotNull(drop, "no tier advice on a theatrical picture")
        model.apply(drop.action)

        assertEquals(ProductionTier.STANDARD, model.spec.tier)
        assertTrue(model.budget!!.total < before)
    }

    @Test
    fun `advice that is only a note changes nothing`() {
        val model = model()
        model.short()
        val before = model.spec
        val beforeTotal = model.budget!!.total
        model.apply(AdvisorAction.Noted)
        model.apply(AdvisorAction.OpenKeys)
        assertEquals(before, model.spec)
        assertEquals(beforeTotal, model.budget!!.total, 0.0)
    }

    // ── Assembly ─────────────────────────────────────────────────────────────

    @Test
    fun `assembling lays the planned shots into the timeline`() {
        val model = model()
        model.short()
        val scenes = model.plannedScenes()
        assertTrue(scenes.isNotEmpty())

        model.assemble()
        val firstScene = scenes.first().first
        val expected = Breakdown.make(model.spec).shots.filter { it.scene == firstScene }
        assertEquals(expected.map { it.id }, model.timeline.spine.map { it.id })
        assertEquals(expected.first().id, model.selectedId, "nothing was selected to work on")
    }

    @Test
    fun `an assembled clip already knows what it will be generated from`() {
        val model = model()
        model.short()
        model.assemble()
        for (item in model.timeline.spine) {
            assertTrue(!model.promptFor(item).isBlank(), "${item.id} has no prompt to send")
            assertTrue(item.provenance.toolId != null, "${item.id} was not budgeted")
        }
    }

    @Test
    fun `assembling is one undoable edit`() {
        val model = model()
        model.short()
        val before = model.timeline
        model.assemble()
        assertTrue(model.timeline.spine.size != before.spine.size)
        model.undo()
        assertEquals(before, model.timeline, "assembling could not be undone")
    }

    @Test
    fun `the whole film can be assembled at once`() {
        val model = model()
        model.short()
        val scenes = model.plannedScenes()
        model.assemble(scenes.first().first..scenes.last().first)
        assertEquals(model.budget!!.shotCount, model.timeline.spine.size)
    }

    @Test
    fun `assembling an empty film is refused rather than clearing the cut`() {
        val model = model()
        val before = model.timeline
        model.describe(model.spec.copy(runtimeMinutes = 0.0))
        model.assemble()
        assertEquals(before, model.timeline)
        assertNotNull(model.notice)
    }

    // ── From the plan to a run ───────────────────────────────────────────────

    @Test
    fun `an assembled cut is ready to generate`() {
        val model = model()
        model.short()
        model.assemble()
        model.chooseTool("kling-motion")
        model.pickAllMissing()

        val requests = model.requests()
        assertTrue(requests.isNotEmpty(), "nothing to generate after assembling")
        val assets = model.timeline.spine
            .mapNotNull { (it.content as? ItemContent.Media)?.ref?.assetId }.toSet()
        assertEquals(assets, requests.map { it.target.id }.toSet())

        val estimate = model.estimate()
        assertNotNull(estimate)
        assertTrue(estimate.cost > 0.0)
    }

    @Test
    fun `clips that share a render are bought once, not once each`() {
        // This is what the reuse saving rests on. The budget has already
        // deducted the reused shots; if the run then asked for each clip
        // separately, the producer would pay twice for one piece of film and the
        // saving the advisor reported would be fiction.
        val model = model()
        model.describe(model.spec.copy(runtimeMinutes = 20.0, genre = Genre.DRAMA, seed = 7L))
        val plan = model.plan!!
        assertTrue(plan.reuseSources.isNotEmpty(), "nothing was reused, so nothing to check")

        val scenes = model.plannedScenes()
        model.assemble(scenes.first().first..scenes.last().first)
        model.chooseTool("kling-motion")
        model.pickAllMissing()

        val requests = model.requests()
        val clips = model.timeline.spine.size
        assertEquals(
            requests.size, requests.map { it.target.id }.distinct().size,
            "the same asset was requested more than once",
        )
        assertTrue(
            requests.size < clips,
            "$clips clips produced ${requests.size} calls — reuse bought nothing",
        )
        assertEquals(clips - plan.reuseSources.size, requests.size)
    }

    @Test
    fun `a shared render is long enough for the longest clip using it`() {
        val model = model()
        model.describe(model.spec.copy(runtimeMinutes = 20.0, genre = Genre.DRAMA, seed = 7L))
        val scenes = model.plannedScenes()
        model.assemble(scenes.first().first..scenes.last().first)
        model.chooseTool("kling-motion")
        model.pickAllMissing()

        val wanted = model.requests().associate { it.target.id to it.target.seconds }
        for (item in model.timeline.spine) {
            val asset = (item.content as ItemContent.Media).ref.assetId
            val ordered = wanted[asset] ?: continue
            assertTrue(
                ordered + 1e-9 >= item.duration.seconds,
                "${item.id} wants ${item.duration.seconds}s from a ${ordered}s render",
            )
        }
    }

    @Test
    fun `the plan and the assembled cut agree on what each shot costs`() {
        val model = model()
        model.short()
        model.assemble()
        model.chooseTool("kling-motion")
        model.pickAllMissing()

        val estimate = model.estimate()!!
        val breakdown = Breakdown.make(model.spec)
        val scene = model.timeline.spine.map { it.id }.toSet()
        val planned = breakdown.shots.filter { it.id in scene }.sumOf { it.seconds }
        // The estimate may bill more than the footage — vendor minimums — but it
        // can never bill for less than was asked for.
        assertTrue(estimate.billableSeconds >= estimate.requestedSeconds)
        assertTrue(
            estimate.requestedSeconds <= planned + 1.0,
            "asked for ${estimate.requestedSeconds}s of a ${planned}s scene",
        )
    }

    @Test
    fun `the planner and the editor use the same shot ids`() {
        // If these drift, a finished render lands on nothing and the run reports
        // success over an empty timeline.
        val model = model()
        model.short()
        model.assemble()
        val plan = model.plan!!
        val rendered = plan.tasks
            .filter { !it.isExplorationPass }
            .flatMap { task -> task.renderTargets.map { it.id.substringBefore('#') } }
            .toSet()
        for (item in model.timeline.spine) {
            val asset = (item.content as ItemContent.Media).ref.assetId
            assertTrue(asset in rendered, "${item.id} asks for $asset, which nothing renders")
        }
    }

    @Test
    fun `assembly honours the sequence rate rather than imposing its own`() {
        val model = model()
        model.short()
        val rate = model.timeline.rate
        model.assemble()
        assertEquals(rate, model.timeline.rate)
        assertEquals(
            Assembly.cut(Breakdown.make(model.spec), rate = rate, sceneRange = 1..1,
                         plan = Planner.plan(
                             Breakdown.make(model.spec), shippedRack(),
                             strategy = model.strategy, measure = false,
                         )).spine.map { it.duration },
            model.timeline.spine.map { it.duration },
        )
    }
}
