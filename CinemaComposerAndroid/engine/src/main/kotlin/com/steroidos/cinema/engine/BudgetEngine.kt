package com.steroidos.cinema.engine

/**
 * Money, written the way a producer reads it.
 *
 * A feature budget runs to six figures, so thousands separators are not a
 * nicety, and a negative delta has to read as `-$1,200.00` rather than as the
 * `$-1200.-00` that naive remainder arithmetic produces.
 */
object Money {
    fun format(value: Double): String {
        if (!value.isFinite()) return "—"
        val cents = Math.round(kotlin.math.abs(value) * 100.0)
        val whole = (cents / 100).toString()
        val grouped = buildString {
            whole.forEachIndexed { index, digit ->
                if (index > 0 && (whole.length - index) % 3 == 0) append(',')
                append(digit)
            }
        }
        val sign = if (value < 0.0 && cents != 0L) "-" else ""
        return "$sign$$grouped." + (cents % 100).toString().padStart(2, '0')
    }
}

data class BudgetLineItem(
    val id: String,
    val department: Department,
    val label: String,
    val toolName: String,
    val toolId: String,
    val pricingModel: String,
    val unitLabel: String,
    val units: Double,
    val billableUnits: Double,
    val unitRate: Double,
    val subtotal: Double,
    val note: String? = null,
)

data class DepartmentTotal(
    val department: Department,
    val subtotal: Double,
    val itemCount: Int,
    val sharePercent: Double,
)

data class PhaseWindow(
    val department: Department,
    val cost: Double,
    val startsAt: Double,
    val endsAt: Double,
)

data class UnitEconomics(
    val perRuntimeMinute: Double,
    val perFinishedSecond: Double,
    val perShot: Double,
    val perScene: Double,
    val aiSharePercent: Double,
    val humanSharePercent: Double,
)

/**
 * The producer's output: a budget a person can defend.
 *
 * Carries no timestamp on purpose. The engine never reads the clock, because
 * determinism is the whole claim of the planning layer — the same spec has to
 * produce the same budget, and a budget that differs from itself by the second
 * it was generated cannot be compared against last week's.
 */
data class Budget(
    val project: String,
    val spec: FilmSpec,
    val strategy: PlanningStrategy,
    val shotCount: Int,
    val sceneCount: Int,
    val lineItems: List<BudgetLineItem>,
    val departments: List<DepartmentTotal>,
    val phases: List<PhaseWindow>,
    val assumptions: List<String>,
    val warnings: List<String>,
    val toolsUsed: List<String>,
    val aiSubtotal: Double,
    val subtotal: Double,
    val contingency: Double,
    val contingencyPercent: Double,
    val total: Double,
    val unitEconomics: UnitEconomics,
    val schedule: PlanSchedule,
    val efficiency: EfficiencyReport? = null,
    /** Jobs the rack could not staff. A budget with gaps is a floor, not a quote. */
    val gaps: List<PlanGap> = emptyList(),
) {
    val isComplete: Boolean get() = gaps.isEmpty()
    val runtimeMinutes: Double get() = spec.runtimeMinutes
    val wallClockHours: Double get() = schedule.wallClockSeconds / 3600.0

    fun lineItems(department: Department): List<BudgetLineItem> =
        lineItems.filter { it.department == department }
}

object BudgetEngine {

    fun build(
        breakdown: Breakdown,
        plan: ProductionPlan,
        registry: ToolRegistry,
        overhead: OverheadRates = OverheadRates(),
    ): Budget {
        val spec = breakdown.spec
        val work = breakdown.workload

        val lineItems = plan.tasks.map { task ->
            val tool = registry.tool(task.toolId)
            BudgetLineItem(
                id = task.id,
                department = task.department,
                label = task.label,
                toolName = tool?.let { "${it.name} · ${it.vendor} ${it.version}" } ?: task.toolId,
                toolId = task.toolId,
                pricingModel = tool?.pricingModel?.wire ?: "internal",
                unitLabel = task.unitLabel,
                units = task.units,
                billableUnits = task.billableUnits,
                unitRate = tool?.ratePerSecond ?: 0.0,
                subtotal = task.cost,
                note = if (task.isExplorationPass) {
                    "exploration takes on the value generator"
                } else null,
            )
        }.toMutableList()

        val aiSubtotal = lineItems.sumOf { it.subtotal }

        // ── The invoice lines that are not a model call ──────────────────────
        val storage = work.storageGb * overhead.storageGbMonth * overhead.retentionMonths
        val egress = work.egressGb * overhead.egressGb
        val failureWaste = aiSubtotal * (overhead.failureWastePercent / 100.0)
        val supervision = work.reviewHours * overhead.supervisorHourly
        val retainedGbMonths = work.storageGb * overhead.retentionMonths

        lineItems += BudgetLineItem(
            id = "infra.storage", department = Department.INFRASTRUCTURE,
            label = "Asset storage (${overhead.retentionMonths.toInt()} mo retention)",
            toolName = "object storage", toolId = "storage", pricingModel = "per_gb_month",
            unitLabel = "GB-months", units = retainedGbMonths, billableUnits = retainedGbMonths,
            unitRate = overhead.storageGbMonth, subtotal = storage,
        )
        lineItems += BudgetLineItem(
            id = "infra.egress", department = Department.INFRASTRUCTURE,
            label = "Egress & delivery transfer",
            toolName = "object storage", toolId = "storage", pricingModel = "per_gb",
            unitLabel = "GB", units = work.egressGb, billableUnits = work.egressGb,
            unitRate = overhead.egressGb, subtotal = egress,
        )
        lineItems += BudgetLineItem(
            id = "infra.waste", department = Department.INFRASTRUCTURE,
            label = "Failed generations still billed (${overhead.failureWastePercent.toInt()}%)",
            toolName = "various vendors", toolId = "various", pricingModel = "derived",
            unitLabel = "% of AI spend", units = overhead.failureWastePercent,
            billableUnits = overhead.failureWastePercent, unitRate = 0.0, subtotal = failureWaste,
            note = "a refused generation is still a billed generation at most vendors",
        )
        lineItems += BudgetLineItem(
            id = "human.supervision", department = Department.HUMAN_SUPERVISION,
            label = "Creative review & selects",
            toolName = "human", toolId = "human", pricingModel = "per_hour",
            unitLabel = "hours", units = work.reviewHours, billableUnits = work.reviewHours,
            unitRate = overhead.supervisorHourly, subtotal = supervision,
        )

        val subtotal = lineItems.sumOf { it.subtotal }
        val contingency = subtotal * (overhead.contingencyPercent / 100.0)
        val total = subtotal + contingency

        val departments = Department.entries.mapNotNull { department ->
            val items = lineItems.filter { it.department == department }
            if (items.isEmpty()) return@mapNotNull null
            val amount = items.sumOf { it.subtotal }
            DepartmentTotal(
                department = department,
                subtotal = amount,
                itemCount = items.size,
                sharePercent = if (subtotal <= 0.0) 0.0 else amount / subtotal * 100.0,
            )
        }.sortedByDescending { it.subtotal }

        val phases = Department.entries.mapNotNull { department ->
            val tasks = plan.tasks(department)
            if (tasks.isEmpty()) return@mapNotNull null
            PhaseWindow(
                department = department,
                cost = tasks.sumOf { it.cost },
                startsAt = tasks.minOf { it.startsAt },
                endsAt = tasks.maxOf { it.endsAt },
            )
        }.sortedBy { it.startsAt }

        val economics = UnitEconomics(
            perRuntimeMinute = if (spec.runtimeMinutes <= 0.0) 0.0 else total / spec.runtimeMinutes,
            perFinishedSecond = if (spec.runtimeSeconds <= 0.0) 0.0 else total / spec.runtimeSeconds,
            perShot = if (breakdown.shotCount == 0) 0.0 else total / breakdown.shotCount,
            perScene = if (breakdown.sceneCount == 0) 0.0 else total / breakdown.sceneCount,
            aiSharePercent = if (total <= 0.0) 0.0 else aiSubtotal / total * 100.0,
            humanSharePercent = if (total <= 0.0) 0.0 else supervision / total * 100.0,
        )

        return Budget(
            project = spec.title,
            spec = spec,
            strategy = plan.strategy,
            shotCount = breakdown.shotCount,
            sceneCount = breakdown.sceneCount,
            lineItems = lineItems,
            departments = departments,
            phases = phases,
            assumptions = assumptions(breakdown, plan, overhead),
            warnings = plan.warnings,
            toolsUsed = plan.toolsUsed,
            aiSubtotal = aiSubtotal,
            subtotal = subtotal,
            contingency = contingency,
            contingencyPercent = overhead.contingencyPercent,
            total = total,
            unitEconomics = economics,
            schedule = plan.schedule,
            efficiency = plan.efficiency,
            gaps = plan.gaps,
        )
    }

    /** Spec in, budget out — the one call the UI makes on every edit. */
    fun budget(
        spec: FilmSpec,
        registry: ToolRegistry,
        strategy: PlanningStrategy = PlanningStrategy.BALANCED,
        availableKeys: Set<String>? = null,
        passes: EfficiencySettings = EfficiencySettings.ALL,
        maxConcurrency: Int = 8,
        overhead: OverheadRates = OverheadRates(),
        measure: Boolean = true,
    ): Budget {
        val breakdown = Breakdown.make(spec)
        val plan = Planner.plan(
            breakdown = breakdown,
            registry = registry,
            strategy = strategy,
            availableKeys = availableKeys,
            passes = passes,
            maxConcurrency = maxConcurrency,
            measure = measure,
        )
        return build(breakdown, plan, registry, overhead)
    }

    private fun assumptions(
        breakdown: Breakdown,
        plan: ProductionPlan,
        overhead: OverheadRates,
    ): List<String> {
        val spec = breakdown.spec
        val tier = spec.tier
        val work = breakdown.workload
        fun one(value: Double) = (Math.round(value * 10.0) / 10.0).toString()
        fun whole(value: Double) = Math.round(value).toString()

        return listOf(
            "${whole(spec.runtimeMinutes)} min ${spec.genre.label} at ${tier.label} tier, " +
                "mastered ${tier.resolutionLabel}",
            "${breakdown.shotCount} shots across ${breakdown.sceneCount} scenes, " +
                "averaging ${one(breakdown.averageShotSeconds)}s",
            "${one(spec.resolvedTakesPerKeeper)} generations per keeper shot before the QC gate",
            "${breakdown.dialogueShotCount} dialogue shots → ${one(work.voiceMinutes)} min of " +
                "performance plus lipsync",
            "${breakdown.heroShotCount} shots routed to the hero generator",
            "${plan.reusedShots} shots served from reused coverage (${whole(plan.reusedSeconds)}s)",
            "${whole(work.reviewHours)} h of human review at " +
                "${Money.format(overhead.supervisorHourly)}/h",
            "${overhead.contingencyPercent.toInt()}% contingency and a " +
                "${overhead.failureWastePercent.toInt()}% billed-failure allowance",
            "Vendor rates as listed in the tool rack — confirm them before quoting a client",
        )
    }

    // ── The producer's decision tools ────────────────────────────────────────

    data class CurvePoint(
        val runtimeMinutes: Double,
        val total: Double,
        val perMinute: Double,
        val shots: Int,
        val wallClockHours: Double,
    )

    /** How the money scales with runtime — "what if it's 110 minutes?" */
    fun runtimeCurve(
        spec: FilmSpec,
        registry: ToolRegistry,
        strategy: PlanningStrategy = PlanningStrategy.BALANCED,
        overhead: OverheadRates = OverheadRates(),
        availableKeys: Set<String>? = null,
        runtimes: List<Double> = listOf(5.0, 22.0, 45.0, 90.0, 120.0, 150.0),
    ): List<CurvePoint> = runtimes.map { minutes ->
        val result = budget(
            spec = spec.copy(runtimeMinutes = minutes),
            registry = registry,
            strategy = strategy,
            availableKeys = availableKeys,
            overhead = overhead,
            measure = false,
        )
        CurvePoint(
            runtimeMinutes = minutes,
            total = result.total,
            perMinute = result.unitEconomics.perRuntimeMinute,
            shots = result.shotCount,
            wallClockHours = result.wallClockHours,
        )
    }

    data class MatrixRow(
        val tier: ProductionTier,
        val strategy: PlanningStrategy,
        val total: Double,
        val perMinute: Double,
        val wallClockHours: Double,
        val savedPercent: Double,
    )

    /** Same picture, every tier and strategy — the table you take into the meeting. */
    fun optionsMatrix(
        spec: FilmSpec,
        registry: ToolRegistry,
        overhead: OverheadRates = OverheadRates(),
        availableKeys: Set<String>? = null,
    ): List<MatrixRow> = ProductionTier.entries.flatMap { tier ->
        PlanningStrategy.entries.map { strategy ->
            val result = budget(
                spec = spec.copy(tier = tier),
                registry = registry,
                strategy = strategy,
                availableKeys = availableKeys,
                overhead = overhead,
            )
            MatrixRow(
                tier = tier,
                strategy = strategy,
                total = result.total,
                perMinute = result.unitEconomics.perRuntimeMinute,
                wallClockHours = result.wallClockHours,
                savedPercent = result.efficiency?.savedPercent ?: 0.0,
            )
        }
    }
}
