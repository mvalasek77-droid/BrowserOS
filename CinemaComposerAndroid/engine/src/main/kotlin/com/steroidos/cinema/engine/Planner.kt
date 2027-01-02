package com.steroidos.cinema.engine

import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * One instruction in the score: a capability, the tool assigned to play it, how
 * much of it there is, what it costs and what it waits on.
 */
data class PlanTask(
    val id: String,
    val department: Department,
    val label: String,
    val capability: String,
    val toolId: String,
    val units: Double,
    val unitLabel: String,
    val billableUnits: Double,
    val cost: Double,
    val workerSeconds: Double,
    val concurrency: Int,
    val dependsOn: List<String> = emptyList(),
    val shotCount: Int = 0,
    val isExplorationPass: Boolean = false,
    val startsAt: Double = 0.0,
    val endsAt: Double = 0.0,
    /**
     * The individual shots this task generates.
     *
     * The task itself is a budgeting unit — "all the hero coverage", nearly
     * 1,800 seconds of it. No vendor accepts that as one request, so execution
     * works from these instead: one shot, one prompt, one clip back. Empty for
     * work that genuinely is one call, like a script pass.
     */
    val renderTargets: List<RenderTarget> = emptyList(),
) {
    /**
     * What the conductor will actually invoke, with shots split to fit the
     * vendor's per-clip ceiling. Cost is apportioned by duration so the ledger
     * still adds up to what the budget predicted.
     */
    fun renderJobs(tool: VendorTool?): List<Pair<RenderTarget, Double>> {
        if (renderTargets.isEmpty()) return emptyList()
        val expanded = renderTargets.flatMap { it.segments(tool?.maxShotSeconds) }
        val totalSeconds = expanded.sumOf { it.seconds }
        if (totalSeconds <= 0.0) return expanded.map { it to 0.0 }
        return expanded.map { it to cost * (it.seconds / totalSeconds) }
    }
}

/**
 * A way of spending less, each of which the planner can switch off so its worth
 * can be measured rather than asserted.
 */
enum class EfficiencyPass(val label: String, val detail: String) {
    DRAFT_LADDER(
        "Draft ladder",
        "Explore takes on the cheap generator, finish only the keeper on the expensive one.",
    ),
    SHOT_REUSE(
        "Shot reuse",
        "Serve repeated coverage from a render you already paid for.",
    ),
    GRANULARITY_FIT(
        "Billing fit",
        "Pack shots to vendor minimums so you stop buying seconds you never use.",
    ),
    QC_GATE(
        "QC gate",
        "Review drafts with a cheap vision pass and kill bad takes before the expensive one.",
    ),
    PROMPT_CACHE(
        "Prompt cache",
        "Re-use context across revision passes instead of re-sending the bible every time.",
    ),
    PARALLELISM(
        "Provider parallelism",
        "Spread work across providers — buys wall clock, not money.",
    ),
}

data class EfficiencySettings(private val disabled: Set<EfficiencyPass> = emptySet()) {
    fun isEnabled(pass: EfficiencyPass): Boolean = !disabled.contains(pass)

    fun with(pass: EfficiencyPass, enabled: Boolean): EfficiencySettings =
        EfficiencySettings(if (enabled) disabled - pass else disabled + pass)

    companion object {
        /** Every pass on — the app's default posture. */
        val ALL = EfficiencySettings()
        val OFF = EfficiencySettings(EfficiencyPass.entries.toSet())
    }
}

data class PlanSchedule(
    val wallClockSeconds: Double,
    val sequentialSeconds: Double,
    val maxConcurrency: Int,
) {
    val speedup: Double get() = if (wallClockSeconds <= 0.0) 1.0 else sequentialSeconds / wallClockSeconds
}

data class PassSaving(
    val pass: EfficiencyPass,
    val applied: Boolean,
    val saved: Double,
    val note: String? = null,
)

data class EfficiencyReport(
    val baselineTotal: Double,
    val optimizedTotal: Double,
    val passSavings: List<PassSaving>,
) {
    val saved: Double get() = baselineTotal - optimizedTotal
    val savedPercent: Double get() = if (baselineTotal <= 0.0) 0.0 else saved / baselineTotal * 100.0
}

/**
 * A job the rack cannot staff.
 *
 * Reported loudly rather than quietly dropped: a budget that silently omits
 * Photography is worse than no budget, because it looks like an answer.
 */
data class PlanGap(
    val capability: String,
    val department: Department,
    val reason: String,
)

data class ProductionPlan(
    val spec: FilmSpec,
    val strategy: PlanningStrategy,
    val tasks: List<PlanTask>,
    val warnings: List<String>,
    val schedule: PlanSchedule,
    val efficiency: EfficiencyReport? = null,
    val reusedShots: Int = 0,
    val reusedSeconds: Double = 0.0,
    /** Reused shot id → the shot whose render serves it. */
    val reuseSources: Map<String, String> = emptyMap(),
    val gaps: List<PlanGap> = emptyList(),
) {
    /**
     * False when some department could not be staffed. The total is then a
     * floor, not an estimate, and the UI has to say so.
     */
    val isComplete: Boolean get() = gaps.isEmpty()

    val total: Double get() = tasks.sumOf { it.cost }
    val toolsUsed: List<String> get() = tasks.map { it.toolId }.distinct().sorted()

    fun tasks(department: Department): List<PlanTask> = tasks.filter { it.department == department }

    fun task(id: String): PlanTask? = tasks.firstOrNull { it.id == id }
}

/**
 * The conductor's score.
 *
 * Assigns a tool to every job, then squeezes the plan with a stack of
 * efficiency passes — each of which is *measured* by replanning without it, so
 * the savings claim is auditable rather than marketing.
 */
object Planner {

    data class Selection(val tool: VendorTool?, val warning: String? = null)

    /**
     * Pick the tool for a job.
     *
     * Scored rather than sorted: cost, wall clock and picture quality are
     * normalised against the best in the pool and then weighted by the
     * strategy, so "cheapest" and "best look" genuinely pick different tools
     * instead of differing only in tie-breaks.
     */
    fun selectTool(
        registry: ToolRegistry,
        capability: String,
        tier: ProductionTier,
        qualityFloor: Double,
        units: Double,
        strategy: PlanningStrategy,
        availableKeys: Set<String>?,
    ): Selection {
        fun pool(restrictTier: Boolean) = registry.candidates(
            capability = capability,
            availableKeys = availableKeys,
            requireCallable = false,
            tier = if (restrictTier) tier else null,
        )

        // Nothing at this tier — widen rather than fail the whole plan.
        var pool = pool(restrictTier = true).ifEmpty { pool(restrictTier = false) }
        if (pool.isEmpty()) {
            return Selection(null, "No tool on the rack provides $capability.")
        }

        var warning: String? = null
        val qualified = pool.filter { it.quality >= qualityFloor }
        if (qualified.isEmpty()) {
            warning = "No $capability tool meets the ${tier.label} quality floor — using the best available."
        } else {
            pool = qualified
        }

        val costs = pool.map { it.estimatedCost(units) }
        val times = pool.map { it.estimatedSeconds(units) }
        val maxCost = max(costs.maxOrNull() ?: 1.0, 1e-6)
        val maxTime = max(times.maxOrNull() ?: 1.0, 1e-6)
        val maxQuality = max(pool.maxOf { it.quality }, 1e-6)

        var best = pool[0]
        var bestScore = Double.MAX_VALUE
        pool.forEachIndexed { index, tool ->
            val score = strategy.costWeight * (costs[index] / maxCost) +
                strategy.timeWeight * (times[index] / maxTime) +
                strategy.qualityWeight * (1.0 - tool.quality / maxQuality)
            if (score < bestScore) {
                bestScore = score
                best = tool
            }
        }
        return Selection(best, warning)
    }

    fun plan(
        breakdown: Breakdown,
        registry: ToolRegistry,
        strategy: PlanningStrategy = PlanningStrategy.BALANCED,
        availableKeys: Set<String>? = null,
        passes: EfficiencySettings = EfficiencySettings.ALL,
        maxConcurrency: Int = 8,
        measure: Boolean = true,
    ): ProductionPlan {
        val spec = breakdown.spec
        val tier = spec.tier
        val work = breakdown.workload
        val warnings = mutableListOf<String>()
        val gaps = mutableListOf<PlanGap>()
        val tasks = mutableListOf<PlanTask>()

        fun choose(capability: String, units: Double, floor: Double = tier.qualityFloor): VendorTool? {
            val selection = selectTool(
                registry, capability, tier, floor, units, strategy, availableKeys,
            )
            selection.warning?.let { if (it !in warnings) warnings += it }
            if (selection.tool == null && gaps.none { it.capability == capability }) {
                gaps += PlanGap(
                    capability = capability,
                    department = Department.owning(capability),
                    reason = if (availableKeys == null) {
                        "Nothing on the rack provides $capability."
                    } else {
                        "No $capability tool you hold a key for. Add one in Keys, " +
                            "import a tool pack, or quote against the whole rack instead."
                    },
                )
            }
            return selection.tool
        }

        fun add(
            id: String,
            department: Department,
            label: String,
            capability: String,
            tool: VendorTool,
            units: Double,
            unitLabel: String? = null,
            dependsOn: List<String> = emptyList(),
            shotCount: Int = 0,
            exploration: Boolean = false,
            targets: List<RenderTarget> = emptyList(),
        ) {
            tasks += PlanTask(
                id = id,
                department = department,
                label = label,
                capability = capability,
                toolId = tool.id,
                units = units,
                unitLabel = unitLabel ?: tool.pricingModel.unitLabel,
                billableUnits = tool.billableUnits(units),
                cost = tool.estimatedCost(units),
                workerSeconds = tool.estimatedSeconds(units),
                concurrency = min(tool.maxConcurrency, maxConcurrency).coerceAtLeast(1),
                dependsOn = dependsOn,
                shotCount = shotCount,
                isExplorationPass = exploration,
                renderTargets = targets,
            )
        }

        /**
         * One target per shot, carrying the prompt that shot is generated from.
         * This is what turns a budget line into work a vendor can do.
         */
        fun targets(shots: List<Shot>, take: Int): List<RenderTarget> = shots.map { shot ->
            RenderTarget(
                id = shot.id,
                seconds = shot.seconds,
                prompt = "${spec.style} — scene ${shot.scene}, shot ${shot.index + 1}",
                take = take,
            )
        }

        // ── Development ──────────────────────────────────────────────────────
        // Cached context is real money on multi-pass rewrites: later passes
        // re-send the bible and the prior draft, and cache reads bill less.
        val cacheFactor = if (passes.isEnabled(EfficiencyPass.PROMPT_CACHE)) 0.68 else 1.0
        choose(Capability.SCRIPT_WRITE, work.scriptTokens)?.let {
            add(
                "dev.script", Department.DEVELOPMENT, "Screenplay + revisions",
                Capability.SCRIPT_WRITE, it, work.scriptTokens * cacheFactor, "tokens",
            )
        }
        choose(Capability.SCRIPT_BREAKDOWN, work.breakdownTokens)?.let {
            add(
                "dev.breakdown", Department.DEVELOPMENT, "Scene & shot breakdown",
                Capability.SCRIPT_BREAKDOWN, it, work.breakdownTokens * cacheFactor, "tokens",
                dependsOn = listOf("dev.script"),
            )
        }
        choose(Capability.SHOT_PROMPT, work.shotPromptTokens, floor = 0.0)?.let {
            add(
                "dev.prompts", Department.DEVELOPMENT, "Shot prompt authoring",
                Capability.SHOT_PROMPT, it, work.shotPromptTokens * cacheFactor, "tokens",
                dependsOn = listOf("dev.breakdown"),
            )
        }

        // ── Previs ───────────────────────────────────────────────────────────
        choose(Capability.IMAGE_CHARACTER, work.characterSheets)?.let {
            add(
                "previs.character", Department.PREVIS,
                "Character sheets, wardrobe & location plates",
                Capability.IMAGE_CHARACTER, it, work.characterSheets, "images",
                dependsOn = listOf("dev.script"),
            )
        }
        choose(Capability.IMAGE_STORYBOARD, work.storyboards)?.let {
            add(
                "previs.boards", Department.PREVIS, "Storyboards / keyframes",
                Capability.IMAGE_STORYBOARD, it, work.storyboards, "images",
                dependsOn = listOf("dev.prompts"),
            )
        }

        // ── Photography ──────────────────────────────────────────────────────
        // Two buckets: hero and vfx shots earn the expensive generator, the body
        // of the film rides the value one. This split is most of the money.
        val reuse = if (passes.isEnabled(EfficiencyPass.SHOT_REUSE)) {
            reuseAnalysis(breakdown.shots)
        } else ReuseAnalysis.EMPTY
        val heroShots = breakdown.shots.filter { it.needsHeroGenerator && it.id !in reuse.reusedIds }
        val bodyShots = breakdown.shots.filter { !it.needsHeroGenerator && it.id !in reuse.reusedIds }
        // A cheap QC gate on drafts kills bad takes before the expensive pass.
        val takes = spec.resolvedTakesPerKeeper *
            (if (passes.isEnabled(EfficiencyPass.QC_GATE)) 0.85 else 1.0)

        // The exploration pass is cheap, not unvetted: a pack that says a tool is
        // not for theatrical work means it for the drafts too, which the
        // director still watches. Without the tier here a premium picture would
        // quietly explore on a generator its own tier excludes.
        val draftGenerator = registry
            .candidates(
                Capability.VIDEO_T2V, availableKeys = availableKeys,
                requireCallable = false, tier = tier,
            )
            .minByOrNull { it.ratePerSecond }

        data class Bucket(
            val key: String,
            val label: String,
            val shots: List<Shot>,
            val floor: Double,
        ) {
            val seconds: Double get() = shots.sumOf { it.seconds }
        }

        val buckets = listOf(
            Bucket("hero", "Hero & vfx shots", heroShots, max(tier.qualityFloor, 0.84)),
            Bucket("body", "Body shots", bodyShots, tier.qualityFloor),
        )

        for (bucket in buckets) {
            if (bucket.seconds <= 0.0) continue
            val tool = choose(Capability.VIDEO_T2V, bucket.seconds * takes, bucket.floor) ?: continue
            val padding = if (passes.isEnabled(EfficiencyPass.GRANULARITY_FIT)) {
                0.0
            } else paddingSeconds(bucket.shots, tool)

            if (passes.isEnabled(EfficiencyPass.DRAFT_LADDER) &&
                draftGenerator != null &&
                draftGenerator.ratePerSecond < tool.ratePerSecond
            ) {
                // Exploration burns the extra takes on the cheap generator; the
                // keeper is generated once on the expensive one.
                val extraTakes = max(0.0, takes - 1.0).roundToInt().coerceAtLeast(1)
                val explorationTargets = (1..extraTakes).flatMap { targets(bucket.shots, it + 1) }
                add(
                    "photo.${bucket.key}.explore", Department.PHOTOGRAPHY,
                    "${bucket.label} — exploration takes",
                    Capability.VIDEO_T2V, draftGenerator,
                    bucket.seconds * max(0.0, takes - 1.0),
                    dependsOn = listOf("previs.boards"),
                    shotCount = bucket.shots.size, exploration = true,
                    targets = explorationTargets,
                )
                add(
                    "photo.${bucket.key}.final", Department.PHOTOGRAPHY, "${bucket.label} — finals",
                    Capability.VIDEO_T2V, tool, bucket.seconds + padding,
                    dependsOn = listOf("photo.${bucket.key}.explore"),
                    shotCount = bucket.shots.size,
                    targets = targets(bucket.shots, 1),
                )
            } else {
                add(
                    "photo.${bucket.key}", Department.PHOTOGRAPHY, bucket.label,
                    Capability.VIDEO_T2V, tool, bucket.seconds * takes + padding,
                    dependsOn = listOf("previs.boards"),
                    shotCount = bucket.shots.size,
                    targets = targets(bucket.shots, 1),
                )
            }
        }
        val photographyIds = tasks.filter { it.department == Department.PHOTOGRAPHY }.map { it.id }

        // ── Sound ────────────────────────────────────────────────────────────
        if (work.voiceMinutes > 0.0) {
            choose(Capability.AUDIO_VOICE, work.voiceMinutes)?.let {
                // Alts and pickups: nobody ships the first read.
                add(
                    "sound.voice", Department.SOUND, "Dialogue performance",
                    Capability.AUDIO_VOICE, it, work.voiceMinutes * 1.35,
                    dependsOn = listOf("dev.script"),
                )
            }
        }
        if (work.musicMinutes > 0.0) {
            choose(Capability.AUDIO_MUSIC, work.musicMinutes)?.let {
                add(
                    "sound.music", Department.SOUND, "Score & stems",
                    Capability.AUDIO_MUSIC, it,
                    work.musicMinutes * (if (passes.isEnabled(EfficiencyPass.PROMPT_CACHE)) 1.15 else 1.4),
                    dependsOn = listOf("dev.breakdown"),
                )
            }
        }
        if (work.sfxEvents > 0.0) {
            choose(Capability.AUDIO_SFX, work.sfxEvents, floor = 0.0)?.let {
                add(
                    "sound.sfx", Department.SOUND, "Foley & effects",
                    Capability.AUDIO_SFX, it, work.sfxEvents, "events",
                    dependsOn = photographyIds,
                )
            }
        }
        if (work.lipsyncSeconds > 0.0) {
            choose(Capability.VIDEO_LIPSYNC, work.lipsyncSeconds, floor = 0.0)?.let {
                val dependencies = photographyIds.toMutableList()
                if (tasks.any { it.id == "sound.voice" }) dependencies += "sound.voice"
                add(
                    "sound.lipsync", Department.SOUND, "Dialogue lipsync",
                    Capability.VIDEO_LIPSYNC, it, work.lipsyncSeconds,
                    dependsOn = dependencies,
                )
            }
        }

        // ── Quality control ──────────────────────────────────────────────────
        // Gating drafts means reviewing more frames — cheaply, and it pays for
        // itself by killing bad takes before the expensive generator runs.
        val qcFrames = work.qcFrames * (if (passes.isEnabled(EfficiencyPass.QC_GATE)) 2.0 else 1.0)
        if (qcFrames > 0.0) {
            choose(Capability.QC_REVIEW, qcFrames, floor = 0.0)?.let {
                add(
                    "qc.review", Department.QUALITY_CONTROL, "Continuity & QC passes",
                    Capability.QC_REVIEW, it, qcFrames, "frames",
                    dependsOn = photographyIds,
                )
            }
        }

        // ── Finishing ────────────────────────────────────────────────────────
        var finishingDependency =
            if (tasks.any { it.id == "qc.review" }) listOf("qc.review") else photographyIds
        if (work.upscaleSeconds > 0.0) {
            choose(Capability.VIDEO_UPSCALE, work.upscaleSeconds, floor = 0.0)?.let {
                add(
                    "finish.upscale", Department.FINISHING, "Upscale to ${tier.resolutionLabel}",
                    Capability.VIDEO_UPSCALE, it, work.upscaleSeconds,
                    dependsOn = finishingDependency,
                )
                finishingDependency = listOf("finish.upscale")
            }
        }
        if (work.gradeSeconds > 0.0) {
            choose(Capability.VIDEO_GRADE, work.gradeSeconds, floor = 0.0)?.let {
                add(
                    "finish.grade", Department.FINISHING, "Look development & grade",
                    Capability.VIDEO_GRADE, it, work.gradeSeconds,
                    dependsOn = finishingDependency,
                )
            }
        }

        // ── Post & delivery — runs on the device, bills nothing ──────────────
        if (work.finalVideoSeconds > 0.0) {
            choose(Capability.LOCAL_ENCODE, work.finalVideoSeconds, floor = 0.0)?.let {
                val upstream = tasks
                    .filter { t -> t.department == Department.SOUND || t.department == Department.FINISHING }
                    .map { t -> t.id }
                add(
                    "post.conform", Department.POST_DELIVERY, "Conform, mix & master encode",
                    Capability.LOCAL_ENCODE, it, work.finalVideoSeconds,
                    dependsOn = upstream,
                )
            }
        }

        val scheduled = schedule(tasks, maxConcurrency, passes.isEnabled(EfficiencyPass.PARALLELISM))

        val plan = ProductionPlan(
            spec = spec,
            strategy = strategy,
            tasks = scheduled.first,
            warnings = warnings,
            schedule = scheduled.second,
            reusedShots = reuse.reusedIds.size,
            reusedSeconds = reuse.reusedSeconds,
            reuseSources = reuse.servedBy,
            gaps = gaps,
        )

        if (!measure) return plan
        return plan.copy(
            efficiency = measureEfficiency(
                breakdown, registry, strategy, availableKeys, passes, maxConcurrency, plan.total,
            ),
        )
    }

    // ── Efficiency ───────────────────────────────────────────────────────────

    /**
     * @param servedBy reused shot id → the shot whose render fills it. Not a
     *   detail: without it a reused shot is simply absent from the plan, and a
     *   saving the budget has already claimed becomes a clip that can never be
     *   filled by anything.
     */
    data class ReuseAnalysis(
        val reusedIds: Set<String>,
        val reusedSeconds: Double,
        val servedBy: Map<String, String> = emptyMap(),
    ) {
        companion object {
            val EMPTY = ReuseAnalysis(emptySet(), 0.0)
        }
    }

    /**
     * Shots an editor would reuse anyway: same scene, simple motion, no
     * dialogue and no vfx — coverage that can be served from one render.
     *
     * The longest shot in each group is the one that gets generated, so every
     * shot served from it is asking for material the render actually contains.
     * Pick any other source and the reused clip runs past the end of its own
     * footage.
     */
    fun reuseAnalysis(shots: List<Shot>): ReuseAnalysis {
        val groups = LinkedHashMap<String, MutableList<Shot>>()
        for (shot in shots) {
            if (shot.hasDialogue || shot.needsHeroGenerator || shot.complexMotion) continue
            val key = "${shot.scene}:${Math.round(shot.seconds)}"
            groups.getOrPut(key) { mutableListOf() } += shot
        }

        val servedBy = LinkedHashMap<String, String>()
        var reusedSeconds = 0.0
        for (group in groups.values) {
            if (group.size < 2) continue
            val source = group.maxByOrNull { it.seconds } ?: continue
            for (shot in group) {
                if (shot.id == source.id) continue
                servedBy[shot.id] = source.id
                reusedSeconds += shot.seconds
            }
        }
        return ReuseAnalysis(servedBy.keys.toSet(), reusedSeconds, servedBy)
    }

    /** Seconds you pay for but never use, thanks to vendor minimums and steps. */
    fun paddingSeconds(shots: List<Shot>, tool: VendorTool): Double =
        shots.sumOf { (tool.billableUnits(it.seconds) - it.seconds).coerceAtLeast(0.0) }

    /**
     * Longest path over the task graph, honouring per-tool concurrency.
     *
     * Resolved by memoised depth-first search rather than a single forward pass,
     * so the answer does not depend on the order the tasks happen to have been
     * appended in. A dependency that names a task which is not in the plan —
     * because the rack could not staff it — contributes no wait.
     */
    fun schedule(
        tasks: List<PlanTask>,
        maxConcurrency: Int,
        parallel: Boolean,
    ): Pair<List<PlanTask>, PlanSchedule> {
        val byId = tasks.associateBy { it.id }
        val finish = mutableMapOf<String, Double>()
        val visiting = mutableSetOf<String>()

        fun duration(task: PlanTask): Double =
            if (parallel) task.workerSeconds / min(task.concurrency, maxConcurrency).coerceAtLeast(1)
            else task.workerSeconds

        fun finishOf(id: String): Double {
            finish[id]?.let { return it }
            val task = byId[id] ?: return 0.0
            // A cycle would otherwise recurse forever; treat the back edge as
            // no wait and let the rest of the graph resolve.
            if (!visiting.add(id)) return 0.0
            val start = task.dependsOn.maxOfOrNull { finishOf(it) } ?: 0.0
            visiting.remove(id)
            val end = start + duration(task)
            finish[id] = end
            return end
        }

        val placed = tasks.map { task ->
            val end = finishOf(task.id)
            task.copy(startsAt = end - duration(task), endsAt = end)
        }

        return placed to PlanSchedule(
            wallClockSeconds = placed.maxOfOrNull { it.endsAt } ?: 0.0,
            sequentialSeconds = placed.sumOf { it.workerSeconds },
            maxConcurrency = maxConcurrency,
        )
    }

    /**
     * What each pass is worth, measured by replanning without it.
     *
     * The baseline is "pick the best model for everything and press go" — the
     * number this app exists to beat. Savings are therefore reported against a
     * plan that was actually computed, not against a percentage someone liked.
     */
    fun measureEfficiency(
        breakdown: Breakdown,
        registry: ToolRegistry,
        strategy: PlanningStrategy,
        availableKeys: Set<String>?,
        passes: EfficiencySettings,
        maxConcurrency: Int,
        optimizedTotal: Double,
    ): EfficiencyReport {
        fun total(with: EfficiencySettings, using: PlanningStrategy): Double = plan(
            breakdown = breakdown,
            registry = registry,
            strategy = using,
            availableKeys = availableKeys,
            passes = with,
            maxConcurrency = maxConcurrency,
            measure = false,
        ).total

        val baseline = total(EfficiencySettings.OFF, PlanningStrategy.BEST)

        val savings = EfficiencyPass.entries.map { pass ->
            when {
                !passes.isEnabled(pass) -> PassSaving(pass, applied = false, saved = 0.0, note = "off")
                pass == EfficiencyPass.PARALLELISM ->
                    PassSaving(pass, applied = true, saved = 0.0, note = "buys wall clock, not money")
                else -> PassSaving(
                    pass = pass,
                    applied = true,
                    saved = total(passes.with(pass, false), strategy) - optimizedTotal,
                )
            }
        }

        return EfficiencyReport(baseline, optimizedTotal, savings)
    }
}
