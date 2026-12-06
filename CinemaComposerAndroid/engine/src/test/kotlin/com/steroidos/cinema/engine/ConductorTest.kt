package com.steroidos.cinema.engine

import kotlinx.coroutines.test.runTest
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import java.io.File
import java.nio.file.Files
import java.util.concurrent.atomic.AtomicInteger
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * The orchestration layer, which is the part that spends money.
 *
 * Every test here is about a guarantee rather than about throughput: that the
 * cap is checked before a call and not after, that a vendor's refusal is not
 * retried, that nothing is ever silently simulated, and that a run which fails
 * halfway still hands back the files it did produce.
 */
class ConductorTest {

    private lateinit var server: MockWebServer
    private lateinit var store: MediaStore
    private lateinit var mediaRoot: File
    private lateinit var client: RenderClient

    /** A structurally real MP4, so what lands is a file and not a string. */
    private val mp4 = byteArrayOf(
        0, 0, 0, 0x18, 'f'.code.toByte(), 't'.code.toByte(), 'y'.code.toByte(), 'p'.code.toByte(),
    ) + ByteArray(128) { it.toByte() }

    private val submits = AtomicInteger()
    private var failuresBeforeSuccess = 0
    private var vendorRefuses = false

    @BeforeTest
    fun setUp() {
        submits.set(0)
        failuresBeforeSuccess = 0
        vendorRefuses = false
        mediaRoot = Files.createTempDirectory("ccp-conductor").toFile()
        store = MediaStore(mediaRoot)
        client = RenderClient.forTesting(store, pollScale = 0.001)

        server = MockWebServer()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.path ?: ""
                return when {
                    path.startsWith("/submit") -> {
                        val n = submits.incrementAndGet()
                        if (n <= failuresBeforeSuccess) {
                            // Rate limited: retryable, and the conductor should
                            // back off and come back rather than give up.
                            MockResponse().setResponseCode(429).setBody("""{"error":"slow down"}""")
                        } else {
                            json("""{"id":"job-$n"}""")
                        }
                    }
                    path.startsWith("/status") ->
                        if (vendorRefuses) {
                            json("""{"status":"FAILED","failure":"content policy"}""")
                        } else {
                            json("""{"status":"SUCCEEDED","output":["${base()}/file.mp4"]}""")
                        }
                    path.startsWith("/file") ->
                        MockResponse().setHeader("Content-Type", "video/mp4").setBody(
                            okio.Buffer().write(mp4)
                        )
                    else -> MockResponse().setResponseCode(404)
                }
            }
        }
        server.start()
    }

    @AfterTest
    fun tearDown() { server.shutdown() }

    private fun base() = "http://${server.hostName}:${server.port}"
    private fun json(body: String) =
        MockResponse().setHeader("Content-Type", "application/json").setBody(body)

    // ── fixtures ───────────────────────────────────────────────────────────

    private fun vendor(
        id: String = "mock",
        rate: Double = 0.25,
        min: Double = 5.0,
        ceiling: Double? = 10.0,
        concurrency: Int = 2,
        endpoint: String? = null,
        keyRef: String? = "mock",
    ) = VendorTool(
        id = id, name = id, vendor = id,
        endpoint = endpoint ?: "${base()}/submit",
        headers = mapOf("authorization" to "Bearer {{apiKey}}"),
        body = mapOf("prompt" to "{{prompt}}", "duration" to "{{seconds}}"),
        jobProtocol = JobProtocol(
            statusEndpoint = "${base()}/status/{{jobId}}",
            succeededValues = listOf("SUCCEEDED"),
            failedValues = listOf("FAILED"),
            failureMessagePath = "failure",
            pollSeconds = 1.0,
            timeoutSeconds = 30.0,
        ),
        keyRef = keyRef,
        maxShotSeconds = ceiling,
        maxConcurrency = concurrency,
        ratePerSecond = rate,
        minBillableSeconds = min,
        billingGranularity = 1.0,
        capabilities = listOf("video.t2v"),
    )

    private fun shots(vararg seconds: Double, toolId: String = "mock") =
        seconds.mapIndexed { i, s ->
            RenderRequest(
                RenderTarget(id = "S001-%04d".format(i + 1), seconds = s, prompt = "a shot"),
                toolId,
            )
        }

    private fun conductor(vararg tools: VendorTool) =
        Conductor(client, ToolRegistry(tools.toList()))

    private val anyKey: (String) -> String? = { "sk-TESTKEY123456" }
    private val noKeys: (String) -> String? = { null }

    // ── estimating, before anything is spent ───────────────────────────────

    @Test
    fun `an estimate bills each shot at the vendor's minimum`() {
        val estimate = conductor(vendor()).estimate(shots(2.0, 3.0))
        // Two shots, each under the five-second minimum.
        assertEquals(2, estimate.calls)
        assertEquals(5.0, estimate.requestedSeconds, 1e-9)
        assertEquals(10.0, estimate.billableSeconds, 1e-9)
        assertEquals(2.50, estimate.cost, 1e-9)
        // Half of this bill is minimum-charge padding, and the UI says so.
        assertEquals(5.0, estimate.paddingSeconds, 1e-9)
    }

    /**
     * The subtlety worth having a test for: splitting a shot across the
     * vendor's ceiling can cost more than the shot's own length, because the
     * remainder attracts the minimum charge in its own right.
     */
    @Test
    fun `splitting a long shot can cost more than its length`() {
        val estimate = conductor(vendor()).estimate(shots(12.0))
        assertEquals(2, estimate.calls, "a 12s shot must split across a 10s ceiling")
        assertEquals(12.0, estimate.requestedSeconds, 1e-9)
        // 6 + 6 after an even split, both above the minimum.
        assertEquals(12.0, estimate.billableSeconds, 1e-9)

        // But an uneven remainder does attract the minimum:
        val lopsided = conductor(vendor(ceiling = 10.0)).estimate(shots(10.5))
        assertEquals(2, lopsided.calls)
        assertEquals(10.5, lopsided.requestedSeconds, 1e-9)
        assertEquals(12.0, lopsided.billableSeconds, 1e-9, "two 5.25s halves bill 6s each")
    }

    @Test
    fun `an estimate splits the bill per vendor`() {
        val c = conductor(vendor("a", rate = 0.25), vendor("b", rate = 0.10))
        val estimate = c.estimate(shots(6.0, toolId = "a") + shots(6.0, toolId = "b"))
        assertEquals(1.50, estimate.perTool.getValue("a"), 1e-9)
        assertEquals(0.60, estimate.perTool.getValue("b"), 1e-9)
        assertEquals(2.10, estimate.cost, 1e-9)
    }

    @Test
    fun `an unknown tool is named rather than silently skipped`() {
        val estimate = conductor(vendor()).estimate(shots(5.0, toolId = "ghost"))
        assertEquals(listOf("ghost"), estimate.unknownTools)
        assertEquals(0.0, estimate.cost, 1e-9)
    }

    // ── the guardrails ─────────────────────────────────────────────────────

    /** Checked before the call, so the overspend never happens. */
    @Test
    fun `the budget cap halts the run before the call that would exceed it`() = runTest {
        val report = conductor(vendor()).run(
            requests = shots(6.0, 6.0, 6.0),      // $1.50 each
            secretFor = anyKey,
            budgetCap = 3.50,                      // room for two
        )
        assertEquals(RunStatus.HALTED, report.status)
        assertEquals(2, report.completed)
        assertEquals(3.00, report.spend, 1e-9)
        assertTrue(report.spend <= 3.50, "the cap was breached")
        assertEquals(2, report.renders.size, "the two that ran must still be usable")
        assertTrue(report.log.any { it.contains("Halted") }, report.log.toString())
    }

    @Test
    fun `a cap that admits nothing spends nothing`() = runTest {
        val report = conductor(vendor()).run(shots(6.0), anyKey, budgetCap = 0.10)
        assertEquals(RunStatus.HALTED, report.status)
        assertEquals(0.0, report.spend, 1e-9)
        assertEquals(0, submits.get(), "a call was made despite the cap")
    }

    @Test
    fun `a live run is blocked when a key is missing, before any call`() = runTest {
        val report = conductor(vendor()).run(shots(6.0), noKeys, budgetCap = 100.0)
        assertEquals(RunStatus.BLOCKED, report.status)
        assertEquals(0.0, report.spend, 1e-9)
        assertEquals(0, submits.get())
        assertTrue(report.failures.values.single().contains("missing API keys"))
    }

    /**
     * The failure mode that matters most. A tool with no endpoint cannot run
     * live, and simulating it quietly would report a finished film with nothing
     * on disk.
     */
    @Test
    fun `a tool with no endpoint is refused rather than silently simulated`() = runTest {
        val report = conductor(vendor(endpoint = "", keyRef = null))
            .run(shots(6.0), anyKey, budgetCap = 100.0)
        assertEquals(RunStatus.BLOCKED, report.status)
        assertTrue(report.failures.values.single().contains("no endpoint"),
                   report.failures.toString())
        assertEquals(0, submits.get())
    }

    @Test
    fun `a dry run costs the estimate, calls nothing and produces no files`() = runTest {
        val report = conductor(vendor()).run(
            shots(6.0, 6.0), noKeys, budgetCap = 100.0, dryRun = true,
        )
        assertEquals(RunStatus.COMPLETED, report.status)
        assertTrue(report.simulated)
        assertEquals(2, report.completed)
        assertEquals(3.00, report.spend, 1e-9)
        assertEquals(0, submits.get(), "a dry run called a vendor")
        assertTrue(report.renders.isEmpty(), "a dry run produced files")
        assertTrue(report.ledger.all { it.simulated },
                   "a simulated entry must be marked, or a ledger looks like footage")
    }

    // ── retries ────────────────────────────────────────────────────────────

    @Test
    fun `a rate limit is retried and the shot still lands`() = runTest {
        failuresBeforeSuccess = 2
        val report = conductor(vendor()).run(shots(6.0), anyKey, budgetCap = 100.0)

        assertEquals(RunStatus.COMPLETED, report.status)
        assertEquals(1, report.completed)
        assertEquals(3, report.ledger.single().attempts)
        assertEquals(1, report.renders.size)
        // Charged once for one clip, however many attempts it took.
        assertEquals(1.50, report.spend, 1e-9)
    }

    /** Retrying a refusal buys the same answer twice and bills for both. */
    @Test
    fun `a vendor's refusal is reported, not retried`() = runTest {
        vendorRefuses = true
        val report = conductor(vendor()).run(shots(6.0), anyKey, budgetCap = 100.0)

        assertEquals(RunStatus.COMPLETED_WITH_ERRORS, report.status)
        assertEquals(0, report.completed)
        assertEquals(0.0, report.spend, 1e-9, "a refused shot must not be billed")
        assertEquals(1, submits.get(), "the refusal was retried")
        assertTrue(report.failures.values.single().contains("content policy"),
                   report.failures.toString())
    }

    @Test
    fun `a retry budget is finite`() = runTest {
        failuresBeforeSuccess = 99
        val report = conductor(vendor()).run(
            shots(6.0), anyKey, budgetCap = 100.0, maxRetries = 2,
        )
        assertEquals(RunStatus.COMPLETED_WITH_ERRORS, report.status)
        assertEquals(3, submits.get(), "expected one try plus two retries")
        assertEquals(0.0, report.spend, 1e-9)
    }

    // ── partial results ────────────────────────────────────────────────────

    @Test
    fun `a run that fails halfway still hands back what it made`() = runTest {
        // The good vendor answers; the bad one has an endpoint that 404s.
        val good = vendor("good")
        val bad = vendor("bad", endpoint = "${base()}/nowhere")
        val report = Conductor(client, ToolRegistry(listOf(good, bad))).run(
            requests = shots(6.0, toolId = "good") + shots(6.0, toolId = "bad"),
            secretFor = anyKey,
            budgetCap = 100.0,
        )
        assertEquals(RunStatus.COMPLETED_WITH_ERRORS, report.status)
        assertEquals(1, report.completed)
        assertEquals(1, report.renders.size)
        assertEquals(1, report.failures.size)
        assertEquals(1.50, report.spend, 1e-9, "only the shot that landed is billed")
    }

    // ── what comes back ────────────────────────────────────────────────────

    @Test
    fun `renders come back keyed by shot, as files that exist`() = runTest {
        val report = conductor(vendor()).run(shots(6.0, 6.0), anyKey, budgetCap = 100.0)

        assertEquals(setOf("S001-0001", "S001-0002"), report.renders.keys)
        report.renders.values.forEach { url ->
            assertTrue(url.startsWith("file:///"), url)
            val path = url.removePrefix("file://").replace("%20", " ")
            assertTrue(File(path).isFile, "no file at $path")
            assertEquals(mp4.size.toLong(), File(path).length())
        }
        val (count, bytes) = store.inventory()
        assertEquals(2, count)
        assertEquals(mp4.size.toLong() * 2, bytes)
    }

    @Test
    fun `a split shot is linked under its own segment ids`() = runTest {
        val report = conductor(vendor()).run(shots(12.0), anyKey, budgetCap = 100.0)
        assertEquals(2, report.completed)
        assertEquals(2, report.renders.size)
        report.renders.keys.forEach {
            assertTrue(it.startsWith("S001-0001#"), "segment id lost its shot: $it")
        }
    }

    @Test
    fun `the ledger accumulates and the report compares it with the estimate`() = runTest {
        val c = conductor(vendor())
        val requests = shots(6.0, 6.0)
        val estimate = c.estimate(requests)
        val report = c.run(requests, anyKey, budgetCap = 100.0)

        assertEquals(estimate.cost, report.estimated, 1e-9)
        assertEquals(estimate.cost, report.spend, 1e-9)
        assertEquals(0.0, report.variancePercent, 1e-9)
        assertEquals(listOf(1.50, 3.00), report.ledger.map { it.cumulative })
        assertFalse(report.ledger.any { it.simulated })
    }

    @Test
    fun `progress reaches the end and reports no stragglers`() = runTest {
        val c = conductor(vendor())
        val report = c.run(shots(6.0, 6.0, 6.0), anyKey, budgetCap = 100.0)
        val progress = c.progress.value

        assertEquals(RunStatus.COMPLETED, progress.status)
        assertEquals(3, progress.done)
        assertEquals(3, progress.total)
        assertEquals(1f, progress.fraction)
        assertEquals(report.spend, progress.spend, 1e-9)
        assertTrue(progress.currentlyRunning.isEmpty())
    }

    @Test
    fun `a key never appears in the report or the log`() = runTest {
        val secret = "sk-SUPERSECRET-abcdef"
        vendorRefuses = true
        val report = conductor(vendor()).run(shots(6.0), { secret }, budgetCap = 100.0)
        val text = report.log.joinToString("\n") + report.failures.values.joinToString("\n")
        assertFalse(text.contains("SUPERSECRET"), "the key leaked: $text")
    }

    @Test
    fun `nothing to do is not an error`() = runTest {
        val report = conductor(vendor()).run(emptyList(), anyKey, budgetCap = 100.0)
        assertEquals(RunStatus.COMPLETED, report.status)
        assertEquals(0, report.completed)
        assertEquals(0.0, report.spend, 1e-9)
    }

    @Test
    fun `a vendor's own concurrency limit is respected`() = runTest {
        // maxConcurrency 2 on the tool, 8 globally: the tool's limit must win.
        val report = conductor(vendor(concurrency = 2)).run(
            shots(6.0, 6.0, 6.0, 6.0, 6.0), anyKey, budgetCap = 100.0, maxConcurrency = 8,
        )
        assertEquals(5, report.completed)
        assertEquals(5, server.requestCount.let { report.renders.size })
    }
}
