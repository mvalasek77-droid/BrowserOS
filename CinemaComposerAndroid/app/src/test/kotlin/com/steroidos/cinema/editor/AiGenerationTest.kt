package com.steroidos.cinema.editor

import com.steroidos.cinema.ai.AiStudio
import com.steroidos.cinema.engine.JobProtocol
import com.steroidos.cinema.engine.RunStatus
import com.steroidos.cinema.engine.ToolRegistry
import com.steroidos.cinema.engine.VendorTool
import com.steroidos.cinema.platform.InMemoryKeyVault
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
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
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * Generation as the app actually does it: pick shots, pick a vendor, see the
 * bill, run it, and have the files come back onto the cut.
 *
 * Driven against a real socket rather than a stub, because the vendor driver's
 * whole job is to survive the shapes real APIs reply in, and because the thing
 * most worth proving is that a file ends up on disk and on the clip that asked
 * for it.
 */
class AiGenerationTest {

    private lateinit var server: MockWebServer
    private lateinit var mediaRoot: File
    private val submits = AtomicInteger()
    private var refuse = false

    private val mp4 = byteArrayOf(0, 0, 0, 0x18, 'f'.code.toByte(), 't'.code.toByte(),
                                  'y'.code.toByte(), 'p'.code.toByte()) + ByteArray(96)

    @BeforeTest
    fun setUp() {
        // Unconfined, so a launched run starts on the calling thread and the
        // real HTTP underneath it proceeds on its own dispatcher.
        Dispatchers.setMain(Dispatchers.Unconfined)
        submits.set(0)
        refuse = false
        mediaRoot = Files.createTempDirectory("ccp-ai").toFile()

        server = MockWebServer()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.path ?: ""
                return when {
                    path.startsWith("/submit") ->
                        json("""{"id":"job-${submits.incrementAndGet()}"}""")
                    path.startsWith("/status") -> if (refuse) {
                        json("""{"status":"FAILED","failure":"content policy"}""")
                    } else {
                        json("""{"status":"SUCCEEDED","output":["${base()}/file.mp4"]}""")
                    }
                    path.startsWith("/file") -> MockResponse()
                        .setHeader("Content-Type", "video/mp4")
                        .setBody(okio.Buffer().write(mp4))
                    else -> MockResponse().setResponseCode(404)
                }
            }
        }
        server.start()
    }

    @AfterTest
    fun tearDown() {
        server.shutdown()
        Dispatchers.resetMain()
    }

    private fun base() = "http://${server.hostName}:${server.port}"
    private fun json(body: String) =
        MockResponse().setHeader("Content-Type", "application/json").setBody(body)

    // ── fixtures ───────────────────────────────────────────────────────────

    private fun tool(id: String, rate: Double = 0.25, quality: Double = 0.8) = VendorTool(
        id = id, name = id, vendor = id,
        endpoint = "${base()}/submit",
        headers = mapOf("authorization" to "Bearer {{apiKey}}"),
        body = mapOf("prompt" to "{{prompt}}", "duration" to "{{seconds}}"),
        jobProtocol = JobProtocol(
            statusEndpoint = "${base()}/status/{{jobId}}",
            succeededValues = listOf("SUCCEEDED"),
            failedValues = listOf("FAILED"),
            failureMessagePath = "failure",
            // Fast but still the real state machine: submit, poll, download.
            pollSeconds = 0.01, timeoutSeconds = 2.0,
        ),
        keyRef = id,
        maxShotSeconds = 10.0, maxConcurrency = 2,
        ratePerSecond = rate, minBillableSeconds = 5.0, billingGranularity = 1.0,
        quality = quality, capabilities = listOf("video.t2v"),
        status = "stable",
    )

    private fun model(
        keys: Map<String, String> = mapOf("v1" to "sk-TESTKEY1234", "v2" to "sk-TESTKEY5678"),
        tools: List<VendorTool> = listOf(tool("v1", 0.25, 0.9), tool("v2", 0.10, 0.7)),
    ): EditorViewModel = EditorViewModel(
        AiStudio(InMemoryKeyVault(keys), mediaRoot, ToolRegistry(tools))
    )

    private fun awaitRun(model: EditorViewModel, timeoutMs: Long = 30_000) {
        val deadline = System.currentTimeMillis() + timeoutMs
        while (model.isRunning && System.currentTimeMillis() < deadline) Thread.sleep(5)
        assertFalse(model.isRunning, "the run did not finish in ${timeoutMs}ms")
    }

    /** Picks the first two storyline shots and a generator. */
    private fun prepare(model: EditorViewModel, toolId: String = "v1", count: Int = 2) {
        model.chooseTool(toolId)
        model.timeline.spine.take(count).forEach { model.togglePick(it.id) }
        model.budgetCap = 100.0
    }

    // ── what the user sees before spending ─────────────────────────────────

    @Test
    fun `the demo cut needs rendering, and the app says which shots`() {
        val m = model()
        // Four storyline shots plus the music bed. The title carries text,
        // not media, so it is correctly not offered for generation.
        assertEquals(5, m.generatable.size)
        assertTrue(m.missingMedia.isNotEmpty())
        assertTrue(m.missingMedia.all { it.isMissingMedia })
    }

    /**
     * The render target has to carry the *asset* id, not the timeline id. A
     * timeline id changes when a clip is bladed; the asset id is what the engine
     * links a finished file back onto.
     */
    @Test
    fun `requests are keyed by asset so results can find their clip`() {
        val m = model()
        prepare(m)
        val requests = m.requests()
        assertEquals(2, requests.size)
        requests.forEach { request ->
            assertTrue(request.target.id.startsWith("asset-"), request.target.id)
            assertEquals("v1", request.toolId)
            assertTrue(request.target.prompt.isNotBlank())
        }
    }

    @Test
    fun `no generator chosen means nothing to run`() {
        val m = model()
        m.timeline.spine.forEach { m.togglePick(it.id) }
        assertEquals(emptyList(), m.requests())
        m.generate(dryRun = true)
        assertNotNull(m.notice)
        assertNull(m.lastReport)
    }

    @Test
    fun `the estimate shows the minimum-charge padding`() {
        val m = model()
        m.chooseTool("v1")
        // The 2s cutaway is the third shot in the demo cut.
        val cutaway = m.timeline.spine.first { it.duration.seconds < 2.5 }
        m.togglePick(cutaway.id)

        val estimate = m.estimate()!!
        assertEquals(1, estimate.calls)
        assertEquals(2.0, estimate.requestedSeconds, 1e-9)
        assertEquals(5.0, estimate.billableSeconds, 1e-9)
        assertEquals(3.0, estimate.paddingSeconds, 1e-9)
        assertEquals(1.25, estimate.cost, 1e-9)
    }

    @Test
    fun `an editable prompt is what gets sent`() {
        val m = model()
        prepare(m, count = 1)
        val shot = m.timeline.spine.first()
        m.setPrompt(shot.id, "slow push in, golden hour, 35mm")
        assertEquals("slow push in, golden hour, 35mm", m.requests().single().target.prompt)
    }

    // ── guardrails, from the app's side ────────────────────────────────────

    @Test
    fun `a missing key blocks the run before any call`() {
        val m = model(keys = emptyMap())
        prepare(m)
        assertEquals(listOf("v1"), m.missingKeysForRun())

        m.generate(dryRun = false)
        awaitRun(m)
        assertEquals(RunStatus.BLOCKED, m.lastReport!!.status)
        assertEquals(0, submits.get())
        assertEquals(0.0, m.lastReport!!.spend, 1e-9)
    }

    @Test
    fun `a dry run spends nothing, calls nothing and links nothing`() {
        val m = model()
        prepare(m)
        val before = m.timeline

        m.generate(dryRun = true)
        awaitRun(m)

        val report = m.lastReport!!
        assertEquals(RunStatus.COMPLETED, report.status)
        assertTrue(report.simulated)
        assertEquals(0, submits.get())
        assertEquals(before, m.timeline, "a dry run changed the cut")
        assertTrue(m.notice!!.contains("Dry run"), m.notice!!)
    }

    @Test
    fun `the cap stops the run and the shots that landed are still linked`() {
        val m = model()
        m.chooseTool("v1")
        m.timeline.spine.forEach { m.togglePick(it.id) }
        m.budgetCap = 2.00          // enough for one 5s-minimum call at $1.25

        m.generate(dryRun = false)
        awaitRun(m)

        val report = m.lastReport!!
        assertEquals(RunStatus.HALTED, report.status)
        assertTrue(report.spend <= 2.00, "the cap was breached: ${report.spend}")
        assertEquals(1, report.renders.size)
        assertTrue(m.notice!!.contains("Stopped"), m.notice!!)
    }

    // ── the whole point: footage lands on the cut ──────────────────────────

    @Test
    fun `a live run puts real files on the clips that asked for them`() {
        val m = model()
        prepare(m)
        val targeted = m.timeline.spine.take(2).map { it.id }
        assertTrue(targeted.all { m.timeline.item(it)!!.isMissingMedia })

        m.generate(dryRun = false)
        awaitRun(m)

        val report = m.lastReport!!
        assertEquals(RunStatus.COMPLETED, report.status, report.failures.toString())
        assertEquals(2, report.completed)
        assertEquals(2.50, report.spend, 1e-9)

        // The clips now point at files, and the files exist.
        targeted.forEach { id ->
            val item = m.timeline.item(id)!!
            assertFalse(item.isMissingMedia, "${item.name} still has no media")
            val url = item.content.mediaRef!!.url!!
            assertTrue(url.startsWith("file:///"), url)
            assertTrue(File(url.removePrefix("file://")).isFile, "no file at $url")
        }
    }

    @Test
    fun `a failed run leaves the cut alone and says what happened`() {
        refuse = true
        val m = model()
        prepare(m)
        val before = m.timeline

        m.generate(dryRun = false)
        awaitRun(m)

        val report = m.lastReport!!
        assertEquals(RunStatus.COMPLETED_WITH_ERRORS, report.status)
        assertEquals(0.0, report.spend, 1e-9, "a refused shot must not be billed")
        assertEquals(before, m.timeline)
        assertTrue(m.notice!!.contains("failed"), m.notice!!)
    }

    @Test
    fun `linking a render is undoable like any other edit`() {
        val m = model()
        prepare(m, count = 1)
        val before = m.timeline

        m.generate(dryRun = false)
        awaitRun(m)
        assertFalse(m.timeline == before)
        assertTrue(m.canUndo)
    }

    // ── takes: comparing vendors ───────────────────────────────────────────

    /**
     * The reason to generate against three vendors is that you cannot tell in
     * advance which reads the prompt the way you meant. So a second pass must
     * not overwrite the first.
     */
    @Test
    fun `a second pass against another vendor adds a take instead of overwriting`() {
        val m = model()
        prepare(m, toolId = "v1", count = 1)
        val shotId = m.timeline.spine.first().id

        m.generate(dryRun = false)
        awaitRun(m)
        val first = m.timeline.item(shotId)!!
        assertEquals(1, first.audition!!.alternatives.size)
        val firstUrl = first.content.mediaRef!!.url

        // Same shot, different vendor.
        m.chooseTool("v2")
        m.generate(dryRun = false)
        awaitRun(m)

        val after = m.timeline.item(shotId)!!
        assertEquals(2, after.audition!!.alternatives.size, "the first take was lost")
        assertEquals(setOf("v1", "v2"), after.audition!!.alternatives.map { it.toolId }.toSet())
        assertNotNull(firstUrl)
        // Both takes kept their own file.
        assertEquals(2, after.audition!!.alternatives.mapNotNull { it.mediaUrl }.distinct().size)
    }

    @Test
    fun `choosing a take swaps the picture, not just the price`() {
        val m = model()
        prepare(m, toolId = "v1", count = 1)
        val shotId = m.timeline.spine.first().id

        m.generate(dryRun = false); awaitRun(m)
        m.chooseTool("v2")
        m.generate(dryRun = false); awaitRun(m)

        val takes = m.timeline.item(shotId)!!.audition!!.alternatives
        val v1 = takes.first { it.toolId == "v1" }

        m.select(shotId)
        m.chooseTake(v1.id)

        val item = m.timeline.item(shotId)!!
        assertEquals(v1.id, item.audition!!.selectedId)
        assertEquals(v1.mediaUrl, item.content.mediaRef!!.url,
                     "the clip still points at the other take's file")
        assertEquals("v1", item.provenance.toolId)
    }

    @Test
    fun `choosing a take with nothing selected asks rather than guessing`() {
        val m = model()
        m.select(null)
        m.chooseTake("whatever")
        assertNotNull(m.notice)
    }

    // ── keys ───────────────────────────────────────────────────────────────

    @Test
    fun `the keys screen is built from what the rack needs`() {
        val m = model(keys = mapOf("v1" to "sk-TESTKEY1234"))
        val status = m.keyStatus
        assertEquals(listOf("v1", "v2"), status.map { it.ref })
        assertTrue(status.first { it.ref == "v1" }.isPresent)
        assertFalse(status.first { it.ref == "v2" }.isPresent)
        assertEquals(listOf("v1"), status.first { it.ref == "v1" }.usedBy)
    }

    @Test
    fun `a saved key shows masked, never in full`() {
        val m = model(keys = emptyMap())
        m.saveKey("v1", "sk-SUPERSECRET-abcdef")

        val masked = m.keyStatus.first { it.ref == "v1" }.masked
        assertNotNull(masked)
        assertFalse(masked.contains("SUPERSECRET"), masked)
        assertTrue(masked.startsWith("sk-S"), masked)
    }

    @Test
    fun `removing a key takes it out of the picture`() {
        val m = model()
        m.removeKey("v1")
        assertFalse(m.keyStatus.first { it.ref == "v1" }.isPresent)

        prepare(m)
        assertEquals(listOf("v1"), m.missingKeysForRun())
    }

    @Test
    fun `blank input clears a key rather than storing an empty secret`() {
        val m = model()
        m.saveKey("v1", "   ")
        assertFalse(m.keyStatus.first { it.ref == "v1" }.isPresent)
    }

    @Test
    fun `two runs cannot overlap`() {
        val m = model()
        prepare(m)
        m.generate(dryRun = false)
        // Whether or not the first has finished, a second must not start one.
        val reportBefore = m.lastReport
        if (m.isRunning) {
            m.generate(dryRun = false)
            assertEquals("A run is already going.", m.notice)
        }
        awaitRun(m)
        assertNotNull(m.lastReport ?: reportBefore)
    }
}
