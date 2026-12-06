package com.steroidos.cinema.engine

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit

/** One shot to generate with one tool. */
data class RenderRequest(
    val target: RenderTarget,
    val toolId: String,
)

enum class RunStatus {
    IDLE, RUNNING, COMPLETED, COMPLETED_WITH_ERRORS, BLOCKED, HALTED, CANCELLED;

    val isTerminal: Boolean get() = this != IDLE && this != RUNNING
}

/** What one finished call cost, and what it produced. */
data class LedgerEntry(
    val targetId: String,
    val toolId: String,
    val billableSeconds: Double,
    val attempts: Int,
    val cost: Double,
    val cumulative: Double,
    val localUrl: String?,
    val simulated: Boolean,
)

/** What a run would cost before any of it is spent. */
data class Estimate(
    val calls: Int,
    val shots: Int,
    /** Seconds of footage asked for. */
    val requestedSeconds: Double,
    /** Seconds the vendors will actually bill, which is usually more. */
    val billableSeconds: Double,
    val cost: Double,
    val perTool: Map<String, Double>,
    val unknownTools: List<String>,
) {
    /**
     * How much of the bill is minimum-charge padding rather than footage. Worth
     * surfacing: on a cutaway-heavy sequence against a vendor with a
     * five-second minimum it can be most of the cost.
     */
    val paddingSeconds: Double get() = (billableSeconds - requestedSeconds).coerceAtLeast(0.0)
}

data class RunProgress(
    val status: RunStatus = RunStatus.IDLE,
    val done: Int = 0,
    val total: Int = 0,
    val spend: Double = 0.0,
    val cap: Double = 0.0,
    val currentlyRunning: Set<String> = emptySet(),
    val log: List<String> = emptyList(),
) {
    val fraction: Float get() = if (total <= 0) 0f else done.toFloat() / total.toFloat()
}

data class RunReport(
    val status: RunStatus,
    val simulated: Boolean,
    val completed: Int,
    val failures: Map<String, String>,
    val spend: Double,
    val estimated: Double,
    val ledger: List<LedgerEntry>,
    /** Target id to local file URL, for linking onto the cut. */
    val renders: Map<String, String>,
    val log: List<String>,
) {
    val variancePercent: Double
        get() = if (estimated <= 0.0) 0.0 else (spend - estimated) / estimated * 100.0
}

/**
 * Runs generation across many shots and many vendors.
 *
 * The orchestration is the part that costs money, so its guarantees matter more
 * than its throughput:
 *
 * - **The cap is checked before a call, not after.** A run stops at the last
 *   call that fits and reports `HALTED`; it never discovers the overspend in
 *   the ledger afterwards.
 * - **A refusal is never retried.** A vendor that says "failed" will say it
 *   again, so retrying only buys the same answer twice. Only transport errors,
 *   timeouts, 429s and 5xx are retried.
 * - **Simulation is never silent.** A tool with no endpoint is refused rather
 *   than quietly simulated, and a dry run marks every entry `simulated`, so a
 *   full ledger can never be mistaken for a full disk.
 * - **Partial results are kept.** If nine of ten shots render, those nine files
 *   are in the report and can be linked onto the cut.
 * - **Concurrency respects each vendor's own limit** as well as a global one,
 *   because exceeding a per-vendor cap earns 429s, which cost time and, on a
 *   metered plan, money.
 */
class Conductor(
    private val client: RenderClient,
    private val registry: ToolRegistry,
) {

    private val _progress = MutableStateFlow(RunProgress())
    val progress: StateFlow<RunProgress> = _progress.asStateFlow()

    // ── before spending ────────────────────────────────────────────────────

    /**
     * What a run would cost. Expands each shot into the calls the vendor's
     * ceiling forces, and bills each call separately — which is why splitting a
     * twelve-second shot across a ten-second ceiling can cost more than twelve
     * seconds: the two-second remainder still attracts the minimum charge.
     */
    fun estimate(requests: List<RenderRequest>): Estimate {
        var calls = 0
        var requested = 0.0
        var billable = 0.0
        var cost = 0.0
        val perTool = mutableMapOf<String, Double>()
        val unknown = mutableListOf<String>()

        for (request in requests) {
            val tool = registry.tool(request.toolId)
            if (tool == null) {
                if (request.toolId !in unknown) unknown += request.toolId
                continue
            }
            for (segment in request.target.segments(tool.maxShotSeconds)) {
                calls += 1
                requested += segment.seconds
                val billed = tool.billableSeconds(segment.seconds)
                billable += billed
                val segmentCost = billed * tool.ratePerSecond
                cost += segmentCost
                perTool[tool.id] = (perTool[tool.id] ?: 0.0) + segmentCost
            }
        }
        return Estimate(
            calls = calls,
            shots = requests.size,
            requestedSeconds = requested,
            billableSeconds = billable,
            cost = cost,
            perTool = perTool,
            unknownTools = unknown,
        )
    }

    /** Keys still needed before any of this can run live. */
    fun missingKeys(requests: List<RenderRequest>, availableKeys: Set<String>): List<String> =
        registry.missingKeys(requests.map { it.toolId }.distinct(), availableKeys)

    // ── running ────────────────────────────────────────────────────────────

    /**
     * @param secretFor resolves a key ref to its secret. Called only for a live
     *   run, and the secret is never logged or put in the report.
     * @param budgetCap hard ceiling on this run's spend.
     * @param dryRun charge the estimate and produce no files, marked simulated.
     */
    suspend fun run(
        requests: List<RenderRequest>,
        secretFor: (String) -> String?,
        budgetCap: Double,
        dryRun: Boolean = false,
        maxRetries: Int = 2,
        maxConcurrency: Int = 4,
    ): RunReport = coroutineScope {
        val estimate = estimate(requests)
        val log = mutableListOf<String>()
        fun note(line: String) {
            synchronized(log) { log += line }
            _progress.value = _progress.value.copy(log = log.toList())
        }

        _progress.value = RunProgress(
            status = RunStatus.RUNNING, done = 0, total = estimate.calls,
            spend = 0.0, cap = budgetCap,
        )

        if (estimate.unknownTools.isNotEmpty()) {
            val detail = "no such tool: ${estimate.unknownTools.joinToString(", ")}"
            note("Blocked — $detail")
            return@coroutineScope blocked(detail, estimate, log)
        }

        if (!dryRun) {
            val missing = missingKeys(requests, availableKeys = keysPresent(requests, secretFor))
            if (missing.isNotEmpty()) {
                val detail = "missing API keys: ${missing.joinToString(", ")}"
                note("Blocked — $detail")
                return@coroutineScope blocked(detail, estimate, log)
            }
            val cannot = requests.mapNotNull { registry.tool(it.toolId) }
                .filter { !it.canCallLive }.map { it.id }.distinct()
            if (cannot.isNotEmpty()) {
                // The one thing this must never do is pretend. A tool with no
                // endpoint cannot run live, and silently simulating it would
                // report a finished film that does not exist.
                val detail = "these tools have no endpoint and cannot run live: " +
                    cannot.joinToString(", ")
                note("Blocked — $detail")
                return@coroutineScope blocked(detail, estimate, log)
            }
        }

        note(
            "Downbeat — ${estimate.calls} call(s) across ${estimate.shots} shot(s), " +
                (if (dryRun) "DRY RUN" else "LIVE") +
                ", estimate ${money(estimate.cost)}, cap ${money(budgetCap)}."
        )

        // Expand to calls, grouped so each vendor's own concurrency limit holds.
        val plan = requests.flatMap { request ->
            val tool = registry.tool(request.toolId)!!
            request.target.segments(tool.maxShotSeconds).map { segment -> Pair(tool, segment) }
        }
        val gate = Semaphore(maxConcurrency.coerceAtLeast(1))
        val perToolGates = plan.map { it.first }.distinctBy { it.id }
            .associate { it.id to Semaphore(it.maxConcurrency.coerceAtLeast(1)) }

        var spend = 0.0
        var halted = false
        val ledger = mutableListOf<LedgerEntry>()
        val failures = linkedMapOf<String, String>()
        val renders = linkedMapOf<String, String>()
        val running = mutableSetOf<String>()
        val spendLock = Any()

        // Admission happens up front and in order, so the cap decides which
        // calls run rather than which ones happen to finish first.
        val admitted = mutableListOf<Pair<VendorTool, RenderTarget>>()
        var projected = 0.0
        for ((tool, segment) in plan) {
            val cost = tool.estimatedCost(segment.seconds)
            if (projected + cost > budgetCap) {
                halted = true
                note(
                    "Halted before ${segment.id}: ${money(projected + cost)} would exceed " +
                        "the ${money(budgetCap)} cap."
                )
                break
            }
            projected += cost
            admitted += Pair(tool, segment)
        }

        val outcomes = admitted.map { (tool, segment) ->
            async {
                gate.withPermit {
                    perToolGates.getValue(tool.id).withPermit {
                        synchronized(running) { running += segment.id }
                        _progress.value = _progress.value.copy(
                            currentlyRunning = synchronized(running) { running.toSet() }
                        )
                        try {
                            attempt(tool, segment, secretFor, dryRun, maxRetries)
                        } finally {
                            synchronized(running) { running -= segment.id }
                        }
                    }
                }
            }
        }.awaitAll()

        for (outcome in outcomes) {
            val tool = outcome.tool
            val segment = outcome.target
            if (outcome.failure != null) {
                failures[segment.id] = outcome.failure
                note("✗ ${segment.id} (${tool.id}): ${outcome.failure}")
                continue
            }
            // Charged for what the vendor will bill, not for the clip's length.
            val billed = tool.billableSeconds(segment.seconds)
            val cost = billed * tool.ratePerSecond
            synchronized(spendLock) { spend += cost }
            ledger += LedgerEntry(
                targetId = segment.id,
                toolId = tool.id,
                billableSeconds = billed,
                attempts = outcome.attempts,
                cost = cost,
                cumulative = spend,
                localUrl = outcome.output?.localUrl,
                simulated = dryRun,
            )
            outcome.output?.localUrl?.let { renders[segment.id] = it }
            note("✓ ${segment.id} ${money(cost)} · running ${money(spend)}")
        }

        val status = when {
            halted -> RunStatus.HALTED
            failures.isNotEmpty() && ledger.isEmpty() -> RunStatus.COMPLETED_WITH_ERRORS
            failures.isNotEmpty() -> RunStatus.COMPLETED_WITH_ERRORS
            else -> RunStatus.COMPLETED
        }

        if (failures.isNotEmpty()) {
            note("${failures.size} of ${admitted.size} call(s) failed; ${renders.size} file(s) kept.")
        }

        _progress.value = _progress.value.copy(
            status = status, done = ledger.size, total = estimate.calls,
            spend = spend, currentlyRunning = emptySet(),
        )

        RunReport(
            status = status,
            simulated = dryRun,
            completed = ledger.size,
            failures = failures,
            spend = spend,
            estimated = estimate.cost,
            ledger = ledger,
            renders = renders,
            log = log.toList(),
        )
    }

    // ── one call, with retries ─────────────────────────────────────────────

    private class Outcome(
        val tool: VendorTool,
        val target: RenderTarget,
        val attempts: Int,
        val output: RenderOutput?,
        val failure: String?,
    )

    private suspend fun attempt(
        tool: VendorTool,
        segment: RenderTarget,
        secretFor: (String) -> String?,
        dryRun: Boolean,
        maxRetries: Int,
    ): Outcome {
        if (dryRun) {
            // Nothing is called and nothing lands on disk. The entry exists so
            // the ledger and the cost are real, and it is marked simulated so
            // it cannot be mistaken for footage.
            return Outcome(
                tool, segment, attempts = 1,
                output = RenderOutput(
                    targetId = segment.id,
                    bytes = 0,
                    simulated = true,
                ),
                failure = null,
            )
        }

        val key = tool.keyRef?.takeIf { it.isNotBlank() }?.let(secretFor)
        var attempts = 0
        var lastFailure = "failed"

        while (attempts <= maxRetries) {
            attempts += 1
            try {
                val output = client.render(tool, segment, key)
                return Outcome(tool, segment, attempts, output, null)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (error: RenderError) {
                lastFailure = error.message ?: "failed"
                if (!error.isRetryable || attempts > maxRetries) {
                    return Outcome(tool, segment, attempts, null, lastFailure)
                }
                // Back off, so a 429 is not answered with another 429.
                delay((500L * attempts * attempts).coerceAtMost(8_000L))
            } catch (unexpected: Throwable) {
                return Outcome(tool, segment, attempts, null, unexpected.message ?: "failed")
            }
        }
        return Outcome(tool, segment, attempts, null, lastFailure)
    }

    // ── helpers ────────────────────────────────────────────────────────────

    private fun keysPresent(
        requests: List<RenderRequest>,
        secretFor: (String) -> String?,
    ): Set<String> = requests
        .mapNotNull { registry.tool(it.toolId)?.keyRef }
        .filter { it.isNotBlank() }
        .filter { !secretFor(it).isNullOrEmpty() }
        .toSet()

    private fun blocked(detail: String, estimate: Estimate, log: List<String>) = RunReport(
        status = RunStatus.BLOCKED,
        simulated = false,
        completed = 0,
        failures = mapOf("run" to detail),
        spend = 0.0,
        estimated = estimate.cost,
        ledger = emptyList(),
        renders = emptyMap(),
        log = log.toList(),
    )

    private companion object {
        fun money(value: Double): String {
            val cents = Math.round(value * 100.0)
            return "$" + (cents / 100) + "." + (cents % 100).toString().padStart(2, '0')
        }
    }
}
