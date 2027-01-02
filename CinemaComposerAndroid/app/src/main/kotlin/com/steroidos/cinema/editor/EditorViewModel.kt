package com.steroidos.cinema.editor

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.coroutines.CoroutineContext
import com.steroidos.cinema.ai.AiStudio
import com.steroidos.cinema.engine.Advisor
import com.steroidos.cinema.engine.AdvisorAction
import com.steroidos.cinema.engine.Assembly
import com.steroidos.cinema.engine.Breakdown
import com.steroidos.cinema.engine.Budget
import com.steroidos.cinema.engine.BudgetEngine
import com.steroidos.cinema.engine.Conductor
import com.steroidos.cinema.engine.EfficiencyPass
import com.steroidos.cinema.engine.EfficiencySettings
import com.steroidos.cinema.engine.Estimate
import com.steroidos.cinema.engine.FilmSpec
import com.steroidos.cinema.engine.OverheadRates
import com.steroidos.cinema.engine.Planner
import com.steroidos.cinema.engine.PlanningStrategy
import com.steroidos.cinema.engine.ProductionPlan
import com.steroidos.cinema.engine.Recommendation
import com.steroidos.cinema.engine.ItemContent
import com.steroidos.cinema.engine.RenderRequest
import com.steroidos.cinema.engine.RenderTarget
import com.steroidos.cinema.engine.RunProgress
import com.steroidos.cinema.engine.RunReport
import com.steroidos.cinema.engine.RunStatus
import com.steroidos.cinema.engine.Take
import com.steroidos.cinema.engine.TimelineItem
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
class EditorViewModel(
    /**
     * Null in tests and in a build with no generators configured. Every AI
     * action checks it and says so rather than failing obscurely, which keeps
     * the cutting half of the app testable without a key store or a filesystem.
     */
    private val studio: AiStudio? = null,
    /**
     * Where planning arithmetic runs. A feature is a thousand shots and the
     * advisor prices a dozen variants of it, so in the app this is a background
     * dispatcher and the UI stays responsive while the number lands. Tests pass
     * an immediate one so a replan has finished by the time the call returns.
     */
    private val planningContext: CoroutineContext = Dispatchers.Default,
) : ViewModel() {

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

    // ── generation ─────────────────────────────────────────────────────────

    /** Shots chosen for the next run, by timeline item id. */
    var generationPicks by mutableStateOf<Set<String>>(emptySet())
        private set

    var chosenToolId by mutableStateOf<String?>(null)
        private set

    /** The hard ceiling on the next run. Deliberately low by default. */
    var budgetCap by mutableStateOf(5.0)

    var promptOverrides by mutableStateOf<Map<String, String>>(emptyMap())
        private set

    var runProgress by mutableStateOf(RunProgress())
        private set

    var lastReport by mutableStateOf<RunReport?>(null)
        private set

    var isRunning by mutableStateOf(false)
        private set

    val hasStudio: Boolean get() = studio != null
    val videoTools get() = studio?.allVideoTools().orEmpty()
    val packProblems get() = studio?.packProblems.orEmpty()

    /**
     * Held as state rather than computed, because the key store is not Compose
     * state: without this the keys screen would not redraw after a save.
     */
    var keyStatus by mutableStateOf(studio?.keyStatus().orEmpty())
        private set

    fun saveKey(ref: String, secret: String) {
        studio?.saveKey(ref, secret)
        keyStatus = studio?.keyStatus().orEmpty()
    }

    fun removeKey(ref: String) {
        studio?.removeKey(ref)
        keyStatus = studio?.keyStatus().orEmpty()
    }

    /** Shots that could be generated: media clips with nothing linked yet. */
    val generatable: List<TimelineItem>
        get() = timeline.placedItems.map { it.item }
            .filter { it.content is ItemContent.Media }

    val missingMedia: List<TimelineItem> get() = generatable.filter { it.isMissingMedia }

    fun togglePick(itemId: String) {
        generationPicks = if (itemId in generationPicks) generationPicks - itemId
                          else generationPicks + itemId
    }

    fun pickAllMissing() { generationPicks = missingMedia.map { it.id }.toSet() }
    fun clearPicks() { generationPicks = emptySet() }
    fun chooseTool(toolId: String?) { chosenToolId = toolId }

    fun setPrompt(itemId: String, text: String) {
        promptOverrides = promptOverrides + (itemId to text)
    }

    fun promptFor(item: TimelineItem): String =
        promptOverrides[item.id]
            ?: item.provenance.prompt
            ?: (item.content as? ItemContent.Title)?.text
            ?: item.name

    /**
     * The requests the current picks imply.
     *
     * The target id is the clip's *asset* id rather than its timeline id,
     * because that is what the engine links on — a rendered file has to find
     * its way back onto the clip that asked for it, and timeline ids change
     * when a clip is bladed.
     */
    /**
     * The calls a run would make, one per *asset* rather than one per clip.
     *
     * Two clips can share an asset — that is exactly what the planner's shot
     * reuse does, and what a bladed clip leaves behind — and a render fetched
     * once fills both. Building a request per clip would buy the same footage
     * twice and bill for it twice, which is the kind of mistake a budget tool
     * has no business making. Where clips of different lengths share an asset,
     * the longest wins, because a shorter clip can be served from a longer
     * render but not the other way round.
     */
    fun requests(): List<RenderRequest> {
        val toolId = chosenToolId ?: return emptyList()
        val byAsset = LinkedHashMap<String, RenderRequest>()
        for (item in generatable) {
            if (item.id !in generationPicks) continue
            val ref = item.content.mediaRef ?: continue
            val existing = byAsset[ref.assetId]
            if (existing != null && existing.target.seconds >= item.duration.seconds) continue
            byAsset[ref.assetId] = RenderRequest(
                target = RenderTarget(
                    id = ref.assetId,
                    seconds = item.duration.seconds,
                    prompt = promptFor(item),
                    take = (item.audition?.alternatives?.size ?: 0) + 1,
                ),
                toolId = toolId,
            )
        }
        return byAsset.values.toList()
    }

    fun estimate(): Estimate? = studio?.estimate(requests())

    fun missingKeysForRun(): List<String> = studio?.missingKeys(requests()).orEmpty()

    /**
     * Run generation. `dryRun` calls nothing and spends nothing; it exists so
     * the shape of a run can be checked before any money moves.
     */
    fun generate(dryRun: Boolean) {
        val studio = studio ?: return notice("No generators are configured.")
        if (isRunning) return notice("A run is already going.")
        val requests = requests()
        if (requests.isEmpty()) return notice("Choose at least one shot and a generator.")

        val conductor = studio.newRun()
        isRunning = true
        lastReport = null
        viewModelScope.launch {
            val watcher = launch {
                conductor.progress.collect { runProgress = it }
            }
            try {
                val report = studio.run(conductor, requests, budgetCap, dryRun)
                lastReport = report
                // Partial results are still results: link whatever landed.
                if (report.renders.isNotEmpty()) linkRenders(report)
                notice(summarise(report))
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (failure: Throwable) {
                notice(failure.message ?: "The run failed.")
            } finally {
                watcher.cancel()
                isRunning = false
            }
        }
    }

    private fun summarise(report: RunReport): String = when (report.status) {
        RunStatus.BLOCKED -> report.failures.values.firstOrNull() ?: "Blocked."
        RunStatus.HALTED ->
            "Stopped at the ${money(report.spend)} spent — the cap is ${money(budgetCap)}. " +
                "${report.renders.size} shot(s) landed."
        RunStatus.COMPLETED_WITH_ERRORS ->
            "${report.completed} shot(s) done, ${report.failures.size} failed. " +
                "Spent ${money(report.spend)}."
        RunStatus.COMPLETED ->
            if (report.simulated) "Dry run: ${report.completed} shot(s) would cost ${money(report.spend)}."
            else "${report.completed} shot(s) done for ${money(report.spend)}."
        else -> "Run ended: ${report.status}"
    }

    /** Put the files a run produced onto the clips that asked for them. */
    private fun linkRenders(report: RunReport) {
        // Segment ids carry a "#n" suffix when a shot was split across a
        // vendor's ceiling; the first segment is what the clip points at.
        val byAsset = report.renders.entries
            .sortedBy { it.key }
            .associate { (id, url) -> id.substringBefore('#') to url }

        val before = timeline
        val (after, linked) = before.linkMedia(byAsset)
        if (linked > 0) {
            undoStack.addLast(before)
            redoStack.clear()
            timeline = after
        }

        // Each render is also recorded as a take, so a second pass against a
        // different vendor can be compared rather than overwriting the first.
        for (entry in report.ledger) {
            val assetId = entry.targetId.substringBefore('#')
            val item = generatable.firstOrNull { it.content.mediaRef?.assetId == assetId }
                ?: continue
            val url = report.renders[entry.targetId] ?: continue
            val take = Take(
                id = "${entry.toolId}-${entry.targetId}-${item.audition?.alternatives?.size ?: 0}",
                toolId = entry.toolId,
                cost = entry.cost,
                prompt = promptFor(item),
                mediaUrl = url,
            )
            timeline = runCatching { timeline.addTake(take, item.id, select = true) }
                .getOrDefault(timeline)
        }
    }

    // ── takes ──────────────────────────────────────────────────────────────

    /** Choosing a take has to change the picture, not just the price. */
    fun chooseTake(takeId: String) {
        val id = selectedId ?: return notice("Select a clip first")
        edit("Choose take") { it.selectTake(takeId, id) }
    }

    // ── planning ───────────────────────────────────────────────────────────

    /**
     * The picture as described, before any of it exists.
     *
     * Editing any of these replans the whole film. That is a real amount of
     * arithmetic — a 96-minute thriller is a thousand shots, and the advisor
     * prices a dozen variants of it to measure its own advice — so it runs off
     * the main thread and publishes in two stages: the budget first, because
     * that is the number the producer is waiting for, then the advice.
     */
    var spec by mutableStateOf(FilmSpec())
        private set
    var strategy by mutableStateOf(PlanningStrategy.BALANCED)
        private set
    var passes by mutableStateOf(EfficiencySettings.ALL)
        private set
    var overhead by mutableStateOf(OverheadRates())
        private set
    var maxConcurrency by mutableStateOf(8)
        private set

    /**
     * Whether to quote the whole rack or only what this device can run.
     *
     * Two different questions. A producer writing a quote prices every tool on
     * the rack; a producer about to press Generate needs to know what they hold
     * a key for. Conflating them either invents a budget you cannot execute or
     * reports an empty film on a device with no keys yet.
     */
    var quoteWholeRack by mutableStateOf(true)
        private set

    var plan by mutableStateOf<ProductionPlan?>(null)
        private set
    var budget by mutableStateOf<Budget?>(null)
        private set
    var advice by mutableStateOf<List<Recommendation>>(emptyList())
        private set
    var isPlanning by mutableStateOf(false)
        private set

    private var breakdown: Breakdown? = null
    private var planJob: Job? = null

    private val planningKeys: Set<String>?
        get() = if (quoteWholeRack) null else studio?.availableKeys.orEmpty()

    fun describe(next: FilmSpec) { spec = next; replan() }
    fun chooseStrategy(next: PlanningStrategy) { strategy = next; replan() }
    fun choosePasses(next: EfficiencySettings) { passes = next; replan() }
    fun chooseOverhead(next: OverheadRates) { overhead = next; replan() }
    fun chooseConcurrency(next: Int) { maxConcurrency = next.coerceAtLeast(1); replan() }
    fun quoteAgainstWholeRack(next: Boolean) { quoteWholeRack = next; replan() }

    fun togglePass(pass: EfficiencyPass) {
        choosePasses(passes.with(pass, !passes.isEnabled(pass)))
    }

    /** One tap on a recommendation. The advisor measured it; this applies it. */
    fun apply(action: AdvisorAction) {
        when (action) {
            is AdvisorAction.SetStrategy -> chooseStrategy(action.strategy)
            is AdvisorAction.SetTier -> describe(spec.copy(tier = action.tier))
            is AdvisorAction.SetTakesPerKeeper ->
                describe(spec.copy(takesPerKeeperOverride = action.takes))
            is AdvisorAction.SetRuntime -> describe(spec.copy(runtimeMinutes = action.minutes))
            is AdvisorAction.SetVfxRatio -> describe(spec.copy(vfxRatio = action.ratio))
            is AdvisorAction.EnablePass -> choosePasses(passes.with(action.pass, true))
            is AdvisorAction.SetSupervisorHourly ->
                chooseOverhead(overhead.copy(supervisorHourly = action.rate))
            is AdvisorAction.SetConcurrency -> chooseConcurrency(action.jobs)
            // Both of these are for the user to act on, not for the app to do
            // on their behalf: one needs a key only they have, and the other is
            // a statement about where to spend attention.
            AdvisorAction.OpenKeys, AdvisorAction.Noted -> Unit
        }
    }

    /**
     * Replace the cut with the shot list that was just priced.
     *
     * Defaults to one scene. A thousand clips is the true size of a feature and
     * the engine holds it without complaint, but it is not what anybody wants to
     * be looking at when they tap "assemble", and drawing it costs real frames.
     */
    fun assemble(sceneRange: IntRange? = null) {
        val source = breakdown ?: return notice("Nothing planned yet")
        if (source.shots.isEmpty()) return notice("This runtime has no shots in it")
        val scenes = if (sceneRange != null) sceneRange else {
            val first = source.shots.first().scene
            first..first
        }
        val built = Assembly.cut(source, rate = timeline.rate, sceneRange = scenes, plan = plan)
        if (built.spine.isEmpty()) return notice("No shots in those scenes")
        edit("Assemble") { built }
        selectedId = built.spine.first().id
        playhead = RationalTime.ZERO
    }

    /** The scenes available to assemble, with how long each runs. */
    fun plannedScenes(): List<Pair<Int, Double>> {
        val source = breakdown ?: return emptyList()
        return Assembly.scenes(source).map { it to Assembly.sceneSeconds(source, it) }
    }

    private fun replan() {
        val registry = studio?.registry ?: run {
            // No rack at all: say so rather than reporting a film that costs
            // nothing, which is the one answer guaranteed to be wrong.
            plan = null
            budget = null
            advice = emptyList()
            return
        }
        planJob?.cancel()
        isPlanning = true
        planJob = viewModelScope.launch {
            try {
                val computed = withContext(planningContext) {
                    val made = Breakdown.make(spec)
                    val planned = Planner.plan(
                        breakdown = made, registry = registry, strategy = strategy,
                        availableKeys = planningKeys, passes = passes,
                        maxConcurrency = maxConcurrency,
                    )
                    Triple(
                        made, planned,
                        BudgetEngine.build(made, planned, registry, overhead),
                    )
                }
                breakdown = computed.first
                plan = computed.second
                budget = computed.third
                isPlanning = false

                // The advice costs another dozen plans, so it lands second
                // rather than holding up the number the producer asked for.
                advice = withContext(planningContext) {
                    Advisor.recommendations(
                        spec = spec, registry = registry, strategy = strategy,
                        passes = passes, overhead = overhead,
                        availableKeys = planningKeys, maxConcurrency = maxConcurrency,
                    )
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (failure: Throwable) {
                isPlanning = false
                notice("Could not plan this picture: ${failure.message}")
            }
        }
    }

    init {
        replan()
    }

    private companion object {
        const val UNDO_DEPTH = 200

        fun money(value: Double): String {
            val cents = Math.round(value * 100.0)
            return "$" + (cents / 100) + "." + (cents % 100).toString().padStart(2, '0')
        }
    }
}
