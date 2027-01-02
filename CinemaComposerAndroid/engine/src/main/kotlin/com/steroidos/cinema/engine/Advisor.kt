package com.steroidos.cinema.engine

import kotlin.math.max
import kotlin.math.roundToInt

/**
 * One thing the producer could do about the number, with the money attached.
 *
 * Every recommendation is measured, not guessed: the advisor replans the whole
 * picture with the change applied and reports the real delta. It also states
 * the price of taking it, because a saving with no tradeoff is a lie.
 */
data class Recommendation(
    val id: String,
    val kind: Kind,
    val title: String,
    val detail: String,
    /** Money off the total. Zero for schedule and risk findings. */
    val saving: Double,
    val savingPercent: Double,
    val tradeoff: String,
    val action: AdvisorAction,
) {
    enum class Kind { COST, SCHEDULE, RISK }
}

/**
 * A one-tap change, modelled as data so the UI can apply it without knowing
 * anything about the engine.
 */
sealed interface AdvisorAction {
    val label: String

    data class SetStrategy(val strategy: PlanningStrategy) : AdvisorAction {
        override val label get() = "Switch to ${strategy.label}"
    }

    data class SetTier(val tier: ProductionTier) : AdvisorAction {
        override val label get() = "Drop to ${tier.label}"
    }

    data class SetTakesPerKeeper(val takes: Double) : AdvisorAction {
        override val label get() = "Target ${oneDecimal(takes)} takes"
    }

    data class SetRuntime(val minutes: Double) : AdvisorAction {
        override val label get() = "Cut to ${minutes.roundToInt()} min"
    }

    data class SetVfxRatio(val ratio: Double) : AdvisorAction {
        override val label get() = "Rebalance hero shots"
    }

    data class EnablePass(val pass: EfficiencyPass) : AdvisorAction {
        override val label get() = "Turn on ${pass.label}"
    }

    data class SetSupervisorHourly(val rate: Double) : AdvisorAction {
        override val label get() = "Review at ${Money.format(rate)}/h"
    }

    data class SetConcurrency(val jobs: Int) : AdvisorAction {
        override val label get() = "Run $jobs jobs in parallel"
    }

    data object OpenKeys : AdvisorAction {
        override val label get() = "Add keys"
    }

    /** Nothing to apply — the finding is where to spend attention, not money. */
    data object Noted : AdvisorAction {
        override val label get() = "Noted"
    }

    companion object {
        internal fun oneDecimal(value: Double): String =
            (Math.round(value * 10.0) / 10.0).toString()
    }
}

/** The producer's second opinion. */
object Advisor {

    /**
     * [minimumSaving] filters out advice not worth a tap — a recommendation
     * that saves eleven dollars on a six-figure budget is noise.
     */
    fun recommendations(
        spec: FilmSpec,
        registry: ToolRegistry,
        strategy: PlanningStrategy = PlanningStrategy.BALANCED,
        passes: EfficiencySettings = EfficiencySettings.ALL,
        overhead: OverheadRates = OverheadRates(),
        availableKeys: Set<String>? = null,
        maxConcurrency: Int = 8,
        minimumSaving: Double = 1.0,
    ): List<Recommendation> {

        // One plan per candidate. Pass-by-pass measurement is skipped here; it
        // would multiply the work by eight for a number nobody reads.
        fun total(
            of: FilmSpec = spec,
            using: PlanningStrategy = strategy,
            with: EfficiencySettings = passes,
            rates: OverheadRates = overhead,
        ): Double = BudgetEngine.budget(
            spec = of,
            registry = registry,
            strategy = using,
            availableKeys = availableKeys,
            passes = with,
            maxConcurrency = maxConcurrency,
            overhead = rates,
            measure = false,
        ).total

        val baseline = total()
        if (baseline <= 0.0) return emptyList()

        val breakdown = Breakdown.make(spec)
        val plan = Planner.plan(
            breakdown = breakdown,
            registry = registry,
            strategy = strategy,
            availableKeys = availableKeys,
            passes = passes,
            maxConcurrency = maxConcurrency,
            measure = false,
        )

        val found = mutableListOf<Recommendation>()

        fun propose(
            id: String,
            kind: Recommendation.Kind,
            title: String,
            detail: String,
            saving: Double,
            tradeoff: String,
            action: AdvisorAction,
        ) {
            if (kind == Recommendation.Kind.COST && saving < minimumSaving) return
            val clamped = max(0.0, saving)
            found += Recommendation(
                id = id, kind = kind, title = title, detail = detail,
                saving = clamped, savingPercent = clamped / baseline * 100.0,
                tradeoff = tradeoff, action = action,
            )
        }

        fun percent(value: Double): String = "${(value * 100).roundToInt()}%"

        // ── Gaps first: an incomplete budget is not a cheap one ──────────────
        for (gap in plan.gaps) {
            propose(
                "gap.${gap.capability}", Recommendation.Kind.RISK,
                "${gap.department.label} is unplanned",
                gap.reason,
                saving = 0.0,
                tradeoff = "The total is a floor, not a quote — ${gap.department.label} " +
                    "is missing from it entirely.",
                action = AdvisorAction.OpenKeys,
            )
        }

        // ── Strategy ─────────────────────────────────────────────────────────
        for (candidate in PlanningStrategy.entries) {
            if (candidate == strategy) continue
            val tradeoff = when (candidate) {
                PlanningStrategy.CHEAPEST -> "Picture quality drops to the tier floor on every shot."
                PlanningStrategy.BALANCED -> "Slightly slower than Fastest, slightly softer than Best look."
                PlanningStrategy.FASTEST ->
                    "Buys wall clock with money — usually the wrong trade unless you have a date."
                PlanningStrategy.BEST ->
                    "Every job goes to the best tool on the rack, whatever it charges."
            }
            propose(
                "strategy.${candidate.name}", Recommendation.Kind.COST,
                "Plan for ${candidate.label.lowercase()} instead",
                "Re-scores every job under ${candidate.label} weights.",
                saving = baseline - total(using = candidate),
                tradeoff = tradeoff,
                action = AdvisorAction.SetStrategy(candidate),
            )
        }

        // ── Tier ─────────────────────────────────────────────────────────────
        val tierIndex = ProductionTier.entries.indexOf(spec.tier)
        if (tierIndex > 0) {
            val lower = ProductionTier.entries[tierIndex - 1]
            propose(
                "tier.${lower.name}", Recommendation.Kind.COST,
                "Finish at ${lower.label} instead",
                "Fewer takes per keeper, fewer boards, a ${lower.resolutionLabel} master.",
                saving = baseline - total(of = spec.copy(tier = lower)),
                tradeoff = "You cannot un-ship a tier. Do this for a proof of concept, " +
                    "not a theatrical run.",
                action = AdvisorAction.SetTier(lower),
            )
        }

        // ── Takes per keeper: usually the single biggest lever ───────────────
        val takes = spec.resolvedTakesPerKeeper
        if (takes > 1.3) {
            val target = max(1.2, Math.round((takes - 0.6) * 10.0) / 10.0)
            propose(
                "takes.$target", Recommendation.Kind.COST,
                "Get to a keeper in ${AdvisorAction.oneDecimal(target)} takes, " +
                    "not ${AdvisorAction.oneDecimal(takes)}",
                "Tighter prompts, locked seeds and character sheets before photography, " +
                    "so fewer generations get thrown away.",
                saving = baseline - total(of = spec.copy(takesPerKeeperOverride = target)),
                tradeoff = "Front-loads work into previs. If the prompts are not actually " +
                    "better, you will just shoot the shortfall later.",
                action = AdvisorAction.SetTakesPerKeeper(target),
            )
        }

        // ── Hero-shot share ──────────────────────────────────────────────────
        val heroShare = breakdown.heroShotCount.toDouble() / max(1, breakdown.shotCount)
        if (heroShare > 0.25) {
            val rebalanced = max(0.05, spec.resolvedVfxRatio - 0.15)
            propose(
                "hero.share", Recommendation.Kind.COST,
                "Route ${(breakdown.shotCount * 0.15).toInt()} fewer shots to the hero generator",
                "${percent(heroShare)} of the film currently earns the expensive model. " +
                    "Coverage, inserts and reactions rarely need it.",
                saving = baseline - total(of = spec.copy(vfxRatio = rebalanced)),
                tradeoff = "Some of those shots will come back looking cheaper. Promote them " +
                    "back one at a time in the cutting room.",
                action = AdvisorAction.SetVfxRatio(rebalanced),
            )
        }

        // ── Runtime ──────────────────────────────────────────────────────────
        if (spec.runtimeMinutes > 20.0) {
            val shorter = Math.round(spec.runtimeMinutes - 6.0).toDouble()
            propose(
                "runtime.trim", Recommendation.Kind.COST,
                "Lose six minutes in the script, not the edit",
                "Cost scales almost linearly with runtime — six minutes is roughly " +
                    "${percent(6.0 / spec.runtimeMinutes)} of the picture.",
                saving = baseline - total(of = spec.copy(runtimeMinutes = shorter)),
                tradeoff = "It is still six minutes of your film. Cheaper to cut on the page " +
                    "than after you have generated it.",
                action = AdvisorAction.SetRuntime(shorter),
            )
        }

        // ── Passes left switched off ─────────────────────────────────────────
        for (pass in EfficiencyPass.entries) {
            if (passes.isEnabled(pass) || pass == EfficiencyPass.PARALLELISM) continue
            propose(
                "pass.${pass.name}", Recommendation.Kind.COST,
                "Turn ${pass.label} back on",
                pass.detail,
                saving = baseline - total(with = passes.with(pass, true)),
                tradeoff = "None worth the money — this pass is off, and it is costing you.",
                action = AdvisorAction.EnablePass(pass),
            )
        }

        // ── Supervision ──────────────────────────────────────────────────────
        val supervision = breakdown.workload.reviewHours * overhead.supervisorHourly
        if (supervision > baseline * 0.25) {
            val cheaper = max(0.0, overhead.supervisorHourly * 0.6)
            propose(
                "supervision.rate", Recommendation.Kind.COST,
                "Human review is ${percent(supervision / baseline)} of this budget",
                "${breakdown.workload.reviewHours.toInt()} hours at " +
                    "${Money.format(overhead.supervisorHourly)}/h. On an AI production the " +
                    "people are usually the biggest line — worth deciding deliberately rather " +
                    "than by default.",
                saving = baseline - total(rates = overhead.copy(supervisorHourly = cheaper)),
                tradeoff = "Less supervision means more of the model's taste in the finished film.",
                action = AdvisorAction.SetSupervisorHourly(cheaper),
            )
        }

        // ── Schedule ─────────────────────────────────────────────────────────
        if (maxConcurrency < WIDE_CONCURRENCY) {
            val faster = Planner.plan(
                breakdown = breakdown, registry = registry, strategy = strategy,
                availableKeys = availableKeys, passes = passes,
                maxConcurrency = WIDE_CONCURRENCY, measure = false,
            )
            val hoursSaved =
                (plan.schedule.wallClockSeconds - faster.schedule.wallClockSeconds) / 3600.0
            if (hoursSaved > 0.5) {
                propose(
                    "schedule.concurrency", Recommendation.Kind.SCHEDULE,
                    "Finish ${AdvisorAction.oneDecimal(hoursSaved)} h sooner for the same money",
                    "Raising parallel jobs to $WIDE_CONCURRENCY shortens the critical path from " +
                        "${hours(plan.schedule.wallClockSeconds)} to " +
                        "${hours(faster.schedule.wallClockSeconds)}. Vendor concurrency caps " +
                        "still apply per tool.",
                    saving = 0.0,
                    tradeoff = "More concurrent calls means more rate-limit retries, " +
                        "and every retry bills.",
                    action = AdvisorAction.SetConcurrency(WIDE_CONCURRENCY),
                )
            }
        }

        // ── Where the money actually is ──────────────────────────────────────
        // Measured against what the vendors are paid, not against the budget
        // total. On a real feature the largest single line is human review, so
        // a share taken against the total would put every generation task under
        // a fifth of it and this finding would never once appear.
        val generationSpend = plan.total
        val heaviest = plan.tasks.maxByOrNull { it.cost }
        if (heaviest != null && generationSpend > 0.0 && heaviest.cost > generationSpend * 0.2) {
            propose(
                "insight.heaviest", Recommendation.Kind.RISK,
                "${heaviest.label} is ${percent(heaviest.cost / generationSpend)} of " +
                    "what you pay the vendors",
                "${Math.round(heaviest.units)} ${heaviest.unitLabel} on ${heaviest.toolId}. " +
                    "Anything you change here moves the total more than everything else combined.",
                saving = 0.0,
                tradeoff = "Nothing to apply — this is where to spend your attention.",
                action = AdvisorAction.Noted,
            )
        }

        // Risks first, because they change what the number means; then money,
        // largest saving first; then time.
        val order = listOf(
            Recommendation.Kind.RISK, Recommendation.Kind.COST, Recommendation.Kind.SCHEDULE,
        )
        return found.sortedWith(
            compareBy<Recommendation> { order.indexOf(it.kind) }.thenByDescending { it.saving },
        )
    }

    private const val WIDE_CONCURRENCY = 16

    private fun hours(seconds: Double): String = when {
        seconds < 90.0 -> "${seconds.roundToInt()}s"
        seconds < 5400.0 -> "${(seconds / 60.0).roundToInt()} min"
        else -> "${AdvisorAction.oneDecimal(seconds / 3600.0)} h"
    }
}
