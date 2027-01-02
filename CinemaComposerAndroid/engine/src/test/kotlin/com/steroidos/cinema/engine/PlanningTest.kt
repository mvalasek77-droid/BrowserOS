package com.steroidos.cinema.engine

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class PlanningTest {

    private val feature = FilmSpec(
        title = "Nightfall",
        runtimeMinutes = 96.0,
        tier = ProductionTier.STANDARD,
        genre = Genre.THRILLER,
        seed = 7L,
    )

    /** The rack the app actually ships with. */
    private fun shippedRack(): ToolRegistry {
        var registry = ToolRegistry()
        val packs = ToolPack.builtIn()
        assertTrue(packs.size >= 2, "expected the video and planning packs, got ${packs.size}")
        for (pack in packs) {
            val (next, rejected) = registry.installing(pack)
            assertEquals(emptyList(), rejected, "a bundled pack must not ship invalid tools")
            registry = next
        }
        return registry
    }

    private fun videoOnlyRack(): ToolRegistry =
        ToolRegistry(shippedRack().tools.filter { it.supports(Capability.VIDEO_T2V) })

    // ── The rack can staff a film ────────────────────────────────────────────

    @Test
    fun `the shipped rack can staff every department`() {
        // Without this the planning layer is decorative: every plan would come
        // back as a list of departments it could not fill.
        val plan = Planner.plan(Breakdown.make(feature), shippedRack())
        assertEquals(emptyList(), plan.gaps, "unstaffed: ${plan.gaps.map { it.capability }}")
        assertTrue(plan.isComplete)

        val staffed = plan.tasks.map { it.department }.toSet()
        for (department in listOf(
            Department.DEVELOPMENT, Department.PREVIS, Department.PHOTOGRAPHY,
            Department.SOUND, Department.QUALITY_CONTROL, Department.FINISHING,
            Department.POST_DELIVERY,
        )) {
            assertTrue(staffed.contains(department), "${department.label} got no work")
        }
    }

    @Test
    fun `a video-only rack reports the departments it cannot fill`() {
        val plan = Planner.plan(Breakdown.make(feature), videoOnlyRack())
        assertTrue(plan.gaps.isNotEmpty())
        assertTrue(!plan.isComplete, "a plan with gaps is a floor, not a quote")

        val missing = plan.gaps.map { it.department }.toSet()
        assertTrue(missing.contains(Department.DEVELOPMENT), "no writer, no gap reported")
        assertTrue(missing.contains(Department.PREVIS))
        // …but photography is still planned, so the total is not zero.
        assertTrue(plan.tasks(Department.PHOTOGRAPHY).isNotEmpty())
        assertTrue(plan.total > 0.0)
    }

    @Test
    fun `a gap names its department in words a producer can act on`() {
        val gap = Planner.plan(Breakdown.make(feature), videoOnlyRack()).gaps.first()
        assertTrue(gap.reason.contains(gap.capability), gap.reason)
        assertEquals(Department.owning(gap.capability), gap.department)
    }

    @Test
    fun `an empty rack plans nothing and says so rather than quoting zero`() {
        val plan = Planner.plan(Breakdown.make(feature), ToolRegistry())
        assertEquals(emptyList(), plan.tasks)
        assertEquals(0.0, plan.total, 0.0)
        assertTrue(plan.gaps.size >= 10, "every capability should be reported missing")
        assertTrue(!plan.isComplete)
    }

    // ── Tool selection ───────────────────────────────────────────────────────

    @Test
    fun `cheapest and best look pick differently and cost differently`() {
        val breakdown = Breakdown.make(feature)
        val rack = shippedRack()
        val cheap = Planner.plan(breakdown, rack, PlanningStrategy.CHEAPEST, measure = false)
        val best = Planner.plan(breakdown, rack, PlanningStrategy.BEST, measure = false)

        assertTrue(cheap.total < best.total, "cheapest ${cheap.total} vs best ${best.total}")
        assertTrue(
            cheap.toolsUsed != best.toolsUsed,
            "both strategies picked the same tools: ${cheap.toolsUsed}",
        )
    }

    @Test
    fun `a tool below the tier's quality floor is a warning, not a silent pick`() {
        val cheapAndNasty = VendorTool(
            id = "rough", name = "Rough", vendor = "test", endpoint = "https://x/y",
            ratePerSecond = 0.001, quality = 0.1, capabilities = listOf(Capability.VIDEO_T2V),
        )
        val plan = Planner.plan(
            Breakdown.make(feature.copy(tier = ProductionTier.PREMIUM)),
            ToolRegistry(listOf(cheapAndNasty)),
            measure = false,
        )
        assertTrue(
            plan.warnings.any { it.contains("quality floor") },
            "expected a quality-floor warning, got ${plan.warnings}",
        )
        // It is still planned — a warning, not a refusal.
        assertTrue(plan.tasks(Department.PHOTOGRAPHY).isNotEmpty())
    }

    @Test
    fun `planning against held keys only differs from quoting the whole rack`() {
        val breakdown = Breakdown.make(feature)
        val rack = shippedRack()
        val quote = Planner.plan(breakdown, rack, availableKeys = null, measure = false)
        val runnable = Planner.plan(breakdown, rack, availableKeys = emptySet(), measure = false)

        assertEquals(emptyList(), quote.gaps)
        assertTrue(runnable.gaps.isNotEmpty(), "with no keys, key-gated tools are unavailable")
        assertTrue(
            runnable.gaps.first().reason.contains("key"),
            runnable.gaps.first().reason,
        )
    }

    @Test
    fun `a tool restricted to other tiers is not chosen for this one`() {
        val draftOnly = VendorTool(
            id = "draft.only", name = "Draft only", vendor = "test", endpoint = "https://x/y",
            ratePerSecond = 0.001, quality = 0.99, capabilities = listOf(Capability.VIDEO_T2V),
            tiers = setOf(ProductionTier.DRAFT),
        )
        val anyTier = VendorTool(
            id = "any.tier", name = "Any tier", vendor = "test", endpoint = "https://x/y",
            ratePerSecond = 0.50, quality = 0.90, capabilities = listOf(Capability.VIDEO_T2V),
        )
        val rack = ToolRegistry(listOf(draftOnly, anyTier))
        val premium = Planner.plan(
            Breakdown.make(feature.copy(tier = ProductionTier.PREMIUM)), rack,
            PlanningStrategy.CHEAPEST, measure = false,
        )
        assertTrue(
            premium.tasks(Department.PHOTOGRAPHY).all { it.toolId == "any.tier" },
            "a draft-only tool was used on a theatrical picture",
        )
    }

    // ── The draft ladder ─────────────────────────────────────────────────────

    @Test
    fun `the draft ladder explores cheaply and finishes expensively`() {
        val plan = Planner.plan(
            Breakdown.make(feature), shippedRack(), PlanningStrategy.BEST, measure = false,
        )
        val explore = plan.task("photo.body.explore")
        val finals = plan.task("photo.body.final")
        assertNotNull(explore, "no exploration pass")
        assertNotNull(finals, "no finals pass")
        assertTrue(explore.isExplorationPass)
        assertTrue(!finals.isExplorationPass)

        val exploreTool = shippedRack().tool(explore.toolId)!!
        val finalTool = shippedRack().tool(finals.toolId)!!
        assertTrue(
            exploreTool.ratePerSecond < finalTool.ratePerSecond,
            "exploration went to the expensive generator",
        )
        assertEquals(listOf(explore.id), finals.dependsOn, "finals must wait on the explore pass")
    }

    @Test
    fun `turning the draft ladder off shoots everything on one generator`() {
        val plan = Planner.plan(
            Breakdown.make(feature), shippedRack(), PlanningStrategy.BEST,
            passes = EfficiencySettings.ALL.with(EfficiencyPass.DRAFT_LADDER, false),
            measure = false,
        )
        assertNull(plan.task("photo.body.explore"))
        assertNotNull(plan.task("photo.body"))
    }

    @Test
    fun `hero and body shots are shot separately`() {
        val plan = Planner.plan(
            Breakdown.make(feature), shippedRack(), PlanningStrategy.BEST, measure = false,
        )
        val hero = plan.task("photo.hero.final")!!
        val body = plan.task("photo.body.final")!!
        assertTrue(body.shotCount > hero.shotCount, "a thriller is mostly body shots")
        val heroTool = shippedRack().tool(hero.toolId)!!
        assertTrue(heroTool.quality >= 0.84, "hero shots must clear the hero floor")
    }

    // ── Efficiency, measured rather than asserted ────────────────────────────

    @Test
    fun `the baseline is the number the passes are measured against`() {
        val plan = Planner.plan(Breakdown.make(feature), shippedRack())
        val report = plan.efficiency!!
        assertEquals(plan.total, report.optimizedTotal, 1e-6)
        assertTrue(
            report.baselineTotal > report.optimizedTotal,
            "baseline ${report.baselineTotal} did not beat optimized ${report.optimizedTotal}",
        )
        assertTrue(report.savedPercent > 0.0)
    }

    @Test
    fun `each reported saving is a real replan, not a percentage someone liked`() {
        val breakdown = Breakdown.make(feature)
        val rack = shippedRack()
        val plan = Planner.plan(breakdown, rack)
        val report = plan.efficiency!!

        for (saving in report.passSavings) {
            if (!saving.applied || saving.pass == EfficiencyPass.PARALLELISM) continue
            val without = Planner.plan(
                breakdown, rack,
                passes = EfficiencySettings.ALL.with(saving.pass, false),
                measure = false,
            ).total
            assertEquals(
                without - plan.total, saving.saved, 1e-6,
                "${saving.pass} claimed ${saving.saved}",
            )
        }
    }

    @Test
    fun `parallelism is reported as buying time, not money`() {
        val report = Planner.plan(Breakdown.make(feature), shippedRack()).efficiency!!
        val parallel = report.passSavings.first { it.pass == EfficiencyPass.PARALLELISM }
        assertEquals(0.0, parallel.saved, 0.0)
        assertTrue(parallel.note!!.contains("wall clock"))
    }

    @Test
    fun `a pass switched off reports no saving and is marked off`() {
        val report = Planner.plan(
            Breakdown.make(feature), shippedRack(),
            passes = EfficiencySettings.ALL.with(EfficiencyPass.SHOT_REUSE, false),
        ).efficiency!!
        val reuse = report.passSavings.first { it.pass == EfficiencyPass.SHOT_REUSE }
        assertTrue(!reuse.applied)
        assertEquals("off", reuse.note)
    }

    @Test
    fun `billing fit is worth real money on a film of short shots`() {
        // Every bundled generator charges a five-second minimum, so a thriller's
        // two-second cutaways are where the padding hides.
        val breakdown = Breakdown.make(feature)
        val rack = shippedRack()
        val fitted = Planner.plan(breakdown, rack, measure = false).total
        val unfitted = Planner.plan(
            breakdown, rack,
            passes = EfficiencySettings.ALL.with(EfficiencyPass.GRANULARITY_FIT, false),
            measure = false,
        ).total
        assertTrue(unfitted > fitted, "padding cost nothing: $unfitted vs $fitted")
    }

    @Test
    fun `shot reuse only claims shots an editor would actually reuse`() {
        val shots = Breakdown.make(feature).shots
        val reuse = Planner.reuseAnalysis(shots)
        for (id in reuse.reusedIds) {
            val shot = shots.first { it.id == id }
            assertTrue(!shot.hasDialogue, "${shot.id} has dialogue and cannot be reused")
            assertTrue(!shot.needsHeroGenerator, "${shot.id} is a hero shot")
            assertTrue(!shot.complexMotion, "${shot.id} has complex motion")
        }
        assertTrue(reuse.reusedIds.isNotEmpty(), "nothing was reusable in 1,000 shots")
    }

    // ── Schedule ─────────────────────────────────────────────────────────────

    @Test
    fun `parallelism shortens the critical path without changing the work`() {
        val breakdown = Breakdown.make(feature)
        val rack = shippedRack()
        val serial = Planner.plan(
            breakdown, rack,
            passes = EfficiencySettings.ALL.with(EfficiencyPass.PARALLELISM, false),
            measure = false,
        ).schedule
        val parallel = Planner.plan(breakdown, rack, measure = false).schedule

        assertEquals(serial.sequentialSeconds, parallel.sequentialSeconds, 1e-6)
        assertTrue(parallel.wallClockSeconds < serial.wallClockSeconds)
        assertTrue(parallel.speedup > 1.0)
        assertTrue(parallel.wallClockSeconds <= parallel.sequentialSeconds)
    }

    @Test
    fun `the schedule does not depend on the order the tasks were built in`() {
        val tasks = Planner.plan(Breakdown.make(feature), shippedRack(), measure = false).tasks
        val straight = Planner.schedule(tasks, 8, parallel = true).second
        val shuffled = Planner.schedule(tasks.reversed(), 8, parallel = true).second
        assertEquals(straight.wallClockSeconds, shuffled.wallClockSeconds, 1e-6)
    }

    @Test
    fun `a task starts only once everything it waits on has finished`() {
        val plan = Planner.plan(Breakdown.make(feature), shippedRack(), measure = false)
        for (task in plan.tasks) {
            for (dependency in task.dependsOn) {
                val upstream = plan.task(dependency) ?: continue
                assertTrue(
                    task.startsAt >= upstream.endsAt - 1e-6,
                    "${task.id} starts at ${task.startsAt} before ${upstream.id} ends at ${upstream.endsAt}",
                )
            }
        }
    }

    @Test
    fun `a dependency cycle does not hang the scheduler`() {
        // Nothing in the planner builds one, but a pack or a future edit could,
        // and a UI that never paints again is worse than a wrong number.
        val a = PlanTask(
            id = "a", department = Department.PHOTOGRAPHY, label = "A", capability = "x.y",
            toolId = "t", units = 1.0, unitLabel = "u", billableUnits = 1.0, cost = 1.0,
            workerSeconds = 10.0, concurrency = 1, dependsOn = listOf("b"),
        )
        val b = a.copy(id = "b", dependsOn = listOf("a"))
        val (placed, schedule) = Planner.schedule(listOf(a, b), 8, parallel = false)
        assertEquals(2, placed.size)
        assertTrue(schedule.wallClockSeconds > 0.0)
    }

    // ── From plan to executable work ─────────────────────────────────────────

    @Test
    fun `photography carries one render target per shot`() {
        val breakdown = Breakdown.make(feature)
        val plan = Planner.plan(breakdown, shippedRack(), PlanningStrategy.BEST, measure = false)
        val finals = plan.task("photo.body.final")!!
        assertEquals(finals.shotCount, finals.renderTargets.size)

        val ids = finals.renderTargets.map { it.id }.toSet()
        assertTrue(breakdown.shots.map { it.id }.containsAll(ids))
        assertTrue(finals.renderTargets.all { it.prompt.isNotBlank() }, "a target with no prompt")
        assertTrue(finals.renderTargets.all { it.take == 1 }, "finals are take 1")
    }

    @Test
    fun `render jobs split to the vendor ceiling and still add up to the budget`() {
        val plan = Planner.plan(
            Breakdown.make(feature), shippedRack(), PlanningStrategy.BEST, measure = false,
        )
        val finals = plan.task("photo.body.final")!!
        val tool = shippedRack().tool(finals.toolId)!!
        val ceiling = tool.maxShotSeconds
        assertNotNull(ceiling, "this test needs a vendor with a per-clip ceiling")

        val jobs = finals.renderJobs(tool)
        assertTrue(jobs.size >= finals.renderTargets.size)
        assertTrue(
            jobs.all { it.first.seconds <= ceiling + 1e-6 },
            "a segment exceeds the vendor's ceiling",
        )
        // Cost is apportioned, so the ledger matches what the budget promised.
        assertEquals(finals.cost, jobs.sumOf { it.second }, 1e-6)
    }

    @Test
    fun `a task with nothing to render asks no vendor for anything`() {
        val plan = Planner.plan(Breakdown.make(feature), shippedRack(), measure = false)
        val script = plan.task("dev.script")!!
        assertEquals(emptyList(), script.renderTargets)
        assertEquals(emptyList(), script.renderJobs(shippedRack().tool(script.toolId)))
    }

    // ── Pricing models ───────────────────────────────────────────────────────

    @Test
    fun `a screenplay is priced per thousand tokens, not per second`() {
        val writer = shippedRack().tool("plan.writer.premium")!!
        assertEquals(PricingModel.PER_1K_TOKENS, writer.pricingModel)
        // 200,000 tokens at $0.018/1k is $3.60 — not $3,600.
        assertEquals(3.60, writer.estimatedCost(200_000.0), 1e-9)
    }

    @Test
    fun `on-device encoding is free, and says so`() {
        val encoder = shippedRack().tool("local.encode")!!
        assertEquals(PricingModel.FLAT, encoder.pricingModel)
        assertEquals(0.0, encoder.estimatedCost(5760.0), 0.0)

        val plan = Planner.plan(Breakdown.make(feature), shippedRack(), measure = false)
        assertEquals(0.0, plan.task("post.conform")!!.cost, 0.0)
    }

    @Test
    fun `a flat fee is owed once the tool is used and not at all if it isn't`() {
        val flat = VendorTool(
            id = "f", name = "f", vendor = "t", endpoint = null,
            ratePerSecond = 250.0, pricingModel = PricingModel.FLAT,
        )
        assertEquals(250.0, flat.estimatedCost(1.0), 0.0)
        assertEquals(250.0, flat.estimatedCost(9999.0), 0.0)
        assertEquals(0.0, flat.estimatedCost(0.0), 0.0)
    }

    @Test
    fun `an unknown pricing model loads as per-second but is reported`() {
        val spec = ToolSpec(
            id = "odd", vendor = "test", capabilities = listOf(Capability.VIDEO_T2V),
            pricing = PricingSpec(model = "per_furlong", rate = 1.0),
        )
        assertTrue(spec.validationErrors().any { it.contains("per_furlong") })
        assertEquals(PricingModel.PER_SECOND, spec.toVendorTool().pricingModel)
    }

    @Test
    fun `the planning tools price work but cannot be run`() {
        // They have no endpoint on purpose: a budget line is not a vendor call.
        for (id in listOf("plan.writer.premium", "plan.boards.value", "plan.qc")) {
            val tool = shippedRack().tool(id)!!
            assertTrue(!tool.canCallLive, "$id looks callable and is not")
        }
        val runnable = shippedRack().candidates(Capability.SCRIPT_WRITE, requireCallable = true)
        assertEquals(emptyList(), runnable, "a planning template must not offer itself for a run")
    }

    // ── Budget ───────────────────────────────────────────────────────────────

    @Test
    fun `the budget adds up`() {
        val budget = BudgetEngine.budget(feature, shippedRack())
        assertEquals(budget.subtotal, budget.lineItems.sumOf { it.subtotal }, 1e-6)
        assertEquals(budget.subtotal * 0.12, budget.contingency, 1e-6)
        assertEquals(budget.subtotal + budget.contingency, budget.total, 1e-6)
        assertTrue(budget.total > 0.0)
    }

    @Test
    fun `the departments account for all of it`() {
        val budget = BudgetEngine.budget(feature, shippedRack())
        assertEquals(100.0, budget.departments.sumOf { it.sharePercent }, 1e-6)
        assertEquals(budget.subtotal, budget.departments.sumOf { it.subtotal }, 1e-6)
        assertEquals(
            budget.lineItems.size, budget.departments.sumOf { it.itemCount },
            "a line item belongs to exactly one department",
        )
        // Sorted heaviest first, because that is where attention belongs.
        assertEquals(
            budget.departments.sortedByDescending { it.subtotal }, budget.departments,
        )
    }

    @Test
    fun `the costs everyone forgets are on the invoice`() {
        val budget = BudgetEngine.budget(feature, shippedRack())
        val ids = budget.lineItems.map { it.id }
        for (id in listOf("infra.storage", "infra.egress", "infra.waste", "human.supervision")) {
            assertTrue(ids.contains(id), "$id is missing from the budget")
        }
        val waste = budget.lineItems.first { it.id == "infra.waste" }
        assertEquals(budget.aiSubtotal * 0.06, waste.subtotal, 1e-6)
    }

    @Test
    fun `unit economics divide the total the way a producer reads it`() {
        val budget = BudgetEngine.budget(feature, shippedRack())
        val economics = budget.unitEconomics
        assertEquals(budget.total, economics.perRuntimeMinute * 96.0, 1e-6)
        assertEquals(budget.total, economics.perShot * budget.shotCount, 1e-6)
        assertEquals(budget.total, economics.perScene * budget.sceneCount, 1e-6)
        assertEquals(budget.total / 5760.0, economics.perFinishedSecond, 1e-9)
        assertTrue(economics.aiSharePercent in 0.0..100.0)
        assertTrue(economics.humanSharePercent in 0.0..100.0)
    }

    @Test
    fun `the same spec always produces the same budget`() {
        // No clock is read anywhere in the engine, so two builds are identical.
        assertEquals(
            BudgetEngine.budget(feature, shippedRack()),
            BudgetEngine.budget(feature, shippedRack()),
        )
    }

    @Test
    fun `a budget with gaps says so`() {
        val budget = BudgetEngine.budget(feature, videoOnlyRack())
        assertTrue(!budget.isComplete)
        assertTrue(budget.gaps.isNotEmpty())
    }

    @Test
    fun `phases run in the order the film is made in`() {
        val budget = BudgetEngine.budget(feature, shippedRack())
        val order = budget.phases.map { it.department }
        assertEquals(Department.DEVELOPMENT, order.first())
        assertTrue(
            order.indexOf(Department.PREVIS) < order.indexOf(Department.PHOTOGRAPHY),
            "boards came after photography: $order",
        )
        assertEquals(budget.phases.sortedBy { it.startsAt }, budget.phases)
    }

    @Test
    fun `an empty film costs nothing without dividing by zero`() {
        val budget = BudgetEngine.budget(feature.copy(runtimeMinutes = 0.0), shippedRack())
        assertEquals(0, budget.shotCount)
        assertEquals(0.0, budget.unitEconomics.perShot, 0.0)
        assertEquals(0.0, budget.unitEconomics.perRuntimeMinute, 0.0)
        assertTrue(budget.total.isFinite())
    }

    @Test
    fun `cost climbs with runtime, and per minute it barely moves`() {
        val curve = BudgetEngine.runtimeCurve(feature, shippedRack())
        for (i in 1 until curve.size) {
            assertTrue(
                curve[i].total > curve[i - 1].total,
                "${curve[i].runtimeMinutes} min cost less than ${curve[i - 1].runtimeMinutes} min",
            )
            assertTrue(curve[i].shots > curve[i - 1].shots)
        }
        // There is almost no economy of scale to find here, and the advisor says
        // so when it offers to cut six minutes. Nothing in an AI production is
        // meaningfully fixed: review hours, takes and storage all scale with
        // runtime, and the only genuinely fixed line — character sheets — is
        // worth a few dollars. So a short costs very nearly the same per minute
        // as a feature, and the honest lever is length, not volume.
        val perMinute = curve.map { it.perMinute }
        val spread = (perMinute.max() - perMinute.min()) / perMinute.min()
        assertTrue(spread < 0.05, "per-minute cost varied by ${spread * 100}% across the curve")
    }

    @Test
    fun `the options matrix covers every tier and strategy`() {
        val matrix = BudgetEngine.optionsMatrix(feature, shippedRack())
        assertEquals(ProductionTier.entries.size * PlanningStrategy.entries.size, matrix.size)
        val draft = matrix.first {
            it.tier == ProductionTier.DRAFT && it.strategy == PlanningStrategy.CHEAPEST
        }
        val theatrical = matrix.first {
            it.tier == ProductionTier.PREMIUM && it.strategy == PlanningStrategy.BEST
        }
        assertTrue(
            theatrical.total > draft.total * 2,
            "theatrical ${theatrical.total} vs animatic ${draft.total}",
        )
    }

    // ── Advisor ──────────────────────────────────────────────────────────────

    @Test
    fun `advice is ordered risk first, then by what it saves`() {
        val advice = Advisor.recommendations(feature, videoOnlyRack())
        assertTrue(advice.isNotEmpty())

        val kinds = advice.map { it.kind }
        assertEquals(kinds.sortedBy { listOf(
            Recommendation.Kind.RISK, Recommendation.Kind.COST, Recommendation.Kind.SCHEDULE,
        ).indexOf(it) }, kinds)

        val costs = advice.filter { it.kind == Recommendation.Kind.COST }.map { it.saving }
        assertEquals(costs.sortedDescending(), costs)
    }

    @Test
    fun `an unstaffed department is raised as a risk before any saving`() {
        val advice = Advisor.recommendations(feature, videoOnlyRack())
        val risk = advice.first()
        assertEquals(Recommendation.Kind.RISK, risk.kind)
        assertTrue(risk.tradeoff.contains("floor"), risk.tradeoff)
        assertEquals(AdvisorAction.OpenKeys, risk.action)
    }

    @Test
    fun `a claimed saving is the real replan delta`() {
        val rack = shippedRack()
        val advice = Advisor.recommendations(feature, rack)
        val tier = advice.first { it.action is AdvisorAction.SetTier }
        val lower = (tier.action as AdvisorAction.SetTier).tier

        val before = BudgetEngine.budget(feature, rack, measure = false).total
        val after = BudgetEngine.budget(feature.copy(tier = lower), rack, measure = false).total
        assertEquals(before - after, tier.saving, 1e-6)
        assertTrue(tier.saving > 0.0)
    }

    @Test
    fun `no advice claims a negative saving`() {
        for (strategy in PlanningStrategy.entries) {
            for (item in Advisor.recommendations(feature, shippedRack(), strategy = strategy)) {
                assertTrue(item.saving >= 0.0, "${item.id} claimed ${item.saving}")
                assertTrue(item.savingPercent >= 0.0)
                assertTrue(item.tradeoff.isNotBlank(), "${item.id} promised a free lunch")
            }
        }
    }

    @Test
    fun `advice below the threshold is not shown`() {
        val all = Advisor.recommendations(feature, shippedRack(), minimumSaving = 1.0)
        val big = Advisor.recommendations(feature, shippedRack(), minimumSaving = 100_000.0)
        assertTrue(big.size < all.size)
        assertTrue(
            big.none { it.kind == Recommendation.Kind.COST },
            "a sub-threshold saving survived the filter",
        )
    }

    @Test
    fun `a pass left switched off is offered back with what it would save`() {
        val advice = Advisor.recommendations(
            feature, shippedRack(),
            passes = EfficiencySettings.ALL.with(EfficiencyPass.DRAFT_LADDER, false),
        )
        val offer = advice.firstOrNull { it.action == AdvisorAction.EnablePass(EfficiencyPass.DRAFT_LADDER) }
        assertNotNull(offer, "the draft ladder was off and nobody mentioned it")
        assertTrue(offer.saving > 0.0)
    }

    @Test
    fun `the advisor points at the single heaviest line`() {
        val advice = Advisor.recommendations(feature, shippedRack())
        val insight = advice.firstOrNull { it.id == "insight.heaviest" }
        assertNotNull(insight, "nothing identified where the money is")
        assertEquals(AdvisorAction.Noted, insight.action)
        assertEquals(0.0, insight.saving, 0.0)
    }

    @Test
    fun `an empty rack is reported as unplannable, not quoted as cheap`() {
        // The budget is not zero even with no tools — human review and
        // contingency do not come off a rack — so the advisor has a baseline to
        // work from and must spend it saying what cannot be made.
        val advice = Advisor.recommendations(feature, ToolRegistry())
        assertTrue(advice.isNotEmpty(), "an unplannable film drew no comment")

        val risks = advice.filter { it.kind == Recommendation.Kind.RISK }
        assertTrue(risks.size >= 10, "every unstaffed capability should be named")
        assertTrue(risks.all { it.action == AdvisorAction.OpenKeys })
        assertTrue(risks.all { it.saving == 0.0 })
        assertEquals(advice.take(risks.size), risks, "the risks must come first")

        // What is left is still real advice: with nothing on the rack the whole
        // budget is human review and contingency, and shortening the film or
        // reviewing it more cheaply does genuinely reduce it. The advisor is not
        // wrong to say so — but it cannot offer a single generation saving,
        // because there is nothing generating.
        val cost = advice.filter { it.kind == Recommendation.Kind.COST }
        assertTrue(
            cost.none { it.action is AdvisorAction.SetStrategy },
            "strategy cannot matter with no tools to choose between",
        )
        assertTrue(cost.any { it.action is AdvisorAction.SetSupervisorHourly })
    }

    @Test
    fun `a film nobody can price produces no advice rather than dividing by zero`() {
        val free = OverheadRates(
            supervisorHourly = 0.0, contingencyPercent = 0.0, failureWastePercent = 0.0,
            storageGbMonth = 0.0, egressGb = 0.0,
        )
        assertEquals(
            emptyList(),
            Advisor.recommendations(feature, ToolRegistry(), overhead = free),
        )
    }

    // ── Money ────────────────────────────────────────────────────────────────

    @Test
    fun `money reads the way a producer reads it`() {
        assertEquals("$0.00", Money.format(0.0))
        assertEquals("$0.07", Money.format(0.07))
        assertEquals("$1.50", Money.format(1.5))
        assertEquals("$999.99", Money.format(999.99))
        assertEquals("$1,000.00", Money.format(1000.0))
        assertEquals("$12,345.68", Money.format(12345.678))
        assertEquals("$1,234,567.00", Money.format(1234567.0))
    }

    @Test
    fun `a negative delta reads as a negative, not as punctuation soup`() {
        assertEquals("-$1,200.00", Money.format(-1200.0))
        assertEquals("-$0.05", Money.format(-0.05))
        // Rounds to nothing, so it is nothing — not "-$0.00".
        assertEquals("$0.00", Money.format(-0.001))
    }

    @Test
    fun `money never prints a number that is not one`() {
        assertEquals("—", Money.format(Double.NaN))
        assertEquals("—", Money.format(Double.POSITIVE_INFINITY))
    }
}
