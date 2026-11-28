package com.steroidos.cinema.engine

import kotlinx.coroutines.test.runTest
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import okio.Path.Companion.toPath
import java.io.File
import java.nio.file.Files
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * Drives the render client against a mock server that behaves the way the real
 * vendors do — submit returns a job id, the first polls say running, then it
 * reports success with a file URL, and the file is served as real bytes.
 *
 * The three vendors reply in genuinely different shapes, which is the whole
 * claim of the pack-driven design: one driver, no code per vendor.
 */
class RenderClientTest {

    private lateinit var server: MockWebServer
    private lateinit var mediaRoot: File
    private lateinit var store: MediaStore
    private lateinit var client: RenderClient
    private val requests = mutableListOf<RecordedRequest>()

    /** A structurally real MP4 so what lands on disk is a file, not a string. */
    private val mp4 = byteArrayOf(
        0, 0, 0, 0x18, 'f'.code.toByte(), 't'.code.toByte(), 'y'.code.toByte(), 'p'.code.toByte(),
        'm'.code.toByte(), 'p'.code.toByte(), '4'.code.toByte(), '2'.code.toByte(),
    ) + ByteArray(256) { it.toByte() }

    private var polls = 0

    @BeforeTest
    fun setUp() {
        polls = 0
        requests.clear()
        mediaRoot = Files.createTempDirectory("ccp-media").toFile()
        store = MediaStore(mediaRoot.absolutePath.toPath())
        // pollScale keeps the test fast without changing the state machine.
        client = RenderClient.forTesting(store, pollScale = 0.002)

        server = MockWebServer()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                requests += request
                val path = request.path ?: ""
                return when {
                    path.startsWith("/runway/submit") ->
                        json("""{"id":"task_01"}""")
                    path.startsWith("/runway/status") -> {
                        polls += 1
                        if (polls < 3) json("""{"id":"task_01","status":"RUNNING"}""")
                        else json("""{"id":"task_01","status":"SUCCEEDED","output":["${base()}/files/a.mp4"]}""")
                    }
                    path.startsWith("/luma/submit") ->
                        json("""{"id":"gen_9","state":"queued"}""")
                    path.startsWith("/luma/status") -> {
                        polls += 1
                        if (polls < 2) json("""{"id":"gen_9","state":"dreaming"}""")
                        else json("""{"id":"gen_9","state":"completed","assets":{"video":"${base()}/files/b.mp4"}}""")
                    }
                    path.startsWith("/kling/submit") ->
                        json("""{"code":0,"data":{"task_id":"k7"}}""")
                    path.startsWith("/kling/status") -> {
                        polls += 1
                        if (polls < 2) json("""{"data":{"task_status":"processing"}}""")
                        else json("""{"data":{"task_status":"succeed","task_result":{"videos":[{"url":"${base()}/files/c.mp4"}]}}}""")
                    }
                    path.startsWith("/fail/submit") -> json("""{"id":"bad_1"}""")
                    path.startsWith("/fail/status") ->
                        json("""{"id":"bad_1","status":"FAILED","failure":"content policy"}""")
                    path.startsWith("/stuck/submit") -> json("""{"id":"stuck_1"}""")
                    path.startsWith("/stuck/status") -> json("""{"id":"stuck_1","status":"RUNNING"}""")
                    path.startsWith("/noid/submit") -> json("""{"message":"accepted"}""")
                    path.startsWith("/files/") -> MockResponse()
                        .setResponseCode(200)
                        .setHeader("Content-Type", "video/mp4")
                        .setBody(okio.Buffer().write(mp4))
                    path.startsWith("/sync/submit") -> MockResponse()
                        .setResponseCode(200)
                        .setHeader("Content-Type", "audio/mpeg")
                        .setBody(okio.Buffer().write(mp4))
                    path.startsWith("/unauth/") -> MockResponse()
                        .setResponseCode(401).setBody("""{"error":"bad key"}""")
                    else -> MockResponse().setResponseCode(404)
                }
            }
        }
        server.start()
    }

    @AfterTest
    fun tearDown() {
        server.shutdown()
        mediaRoot.deleteRecursively()
    }

    private fun json(body: String) = MockResponse()
        .setResponseCode(200).setHeader("Content-Type", "application/json").setBody(body)

    private fun base() = "http://${server.hostName}:${server.port}"

    private fun tool(
        vendor: String,
        jobProtocol: JobProtocol?,
        submitPath: String = "/$vendor/submit",
    ) = VendorTool(
        id = "$vendor-gen",
        name = vendor,
        vendor = vendor,
        endpoint = "${base()}$submitPath",
        headers = mapOf("authorization" to "Bearer {{apiKey}}"),
        body = mapOf(
            "prompt" to "{{prompt}}",
            "duration" to "{{seconds}}",
            "shot_ref" to "{{shotId}}",
        ),
        jobProtocol = jobProtocol,
        keyRef = vendor,
        maxShotSeconds = 10.0,
        ratePerSecond = 0.25,
    )

    private val target = RenderTarget("S001-0002", 4.8, "16mm grain, warm tungsten")

    // ── the three vendor shapes ────────────────────────────────────────────

    @Test
    fun `runway's flat output path drives to a file`() = runTest {
        val out = client.render(
            tool("runway", JobProtocol(
                statusEndpoint = "${base()}/runway/status/{{jobId}}",
                statusPath = "status",
                resultUrlPath = "output.0",
                succeededValues = listOf("SUCCEEDED"),
                failedValues = listOf("FAILED"),
                pollSeconds = 1.0,
            )),
            target, "sk-rw-TESTKEY123",
        )
        assertEquals("S001-0002", out.targetId)
        assertNotNull(out.localUrl)
        assertEquals(mp4.size.toLong(), out.bytes)
        assertTrue(File(mediaRoot, "S001-0002-take1.mp4").exists())
        assertTrue(polls >= 3, "should have polled until SUCCEEDED")
    }

    @Test
    fun `luma's nested asset path and state field drive to a file`() = runTest {
        val out = client.render(
            tool("luma", JobProtocol(
                statusEndpoint = "${base()}/luma/status/{{jobId}}",
                jobIdPath = "id",
                statusPath = "state",
                resultUrlPath = "assets.video",
                succeededValues = listOf("completed"),
                failedValues = listOf("failed"),
                pollSeconds = 1.0,
            )),
            target, "sk-lu-TESTKEY123",
        )
        assertNotNull(out.localUrl)
        assertEquals(mp4.size.toLong(), out.bytes)
    }

    /** Kling nests everything under `data` and says `succeed`, not `succeeded`. */
    @Test
    fun `kling's deeply nested paths drive to a file`() = runTest {
        val out = client.render(
            tool("kling", JobProtocol(
                statusEndpoint = "${base()}/kling/status/{{jobId}}",
                jobIdPath = "data.task_id",
                statusPath = "data.task_status",
                resultUrlPath = "data.task_result.videos.0.url",
                failureMessagePath = "data.task_status_msg",
                succeededValues = listOf("succeed"),
                failedValues = listOf("failed"),
                pollSeconds = 1.0,
            )),
            target, "sk-kl-TESTKEY123",
        )
        assertNotNull(out.localUrl)
        assertEquals(mp4.size.toLong(), out.bytes)
    }

    // ── the request actually sent ──────────────────────────────────────────

    /**
     * The headline fix: the request must ask for THIS shot's duration, not a
     * whole department's footage, and must carry the key in the header.
     */
    @Test
    fun `the submitted request asks for one shot`() = runTest {
        client.render(
            tool("runway", JobProtocol(
                statusEndpoint = "${base()}/runway/status/{{jobId}}",
                succeededValues = listOf("SUCCEEDED"), pollSeconds = 1.0,
            )),
            target, "sk-rw-TESTKEY123",
        )
        val submit = requests.first { it.path!!.startsWith("/runway/submit") }
        val body = submit.body.readUtf8()

        assertEquals("Bearer sk-rw-TESTKEY123", submit.getHeader("authorization"))
        assertEquals("POST", submit.method)
        // Duration is a JSON number of this shot's own length, not a string.
        assertTrue(body.contains("\"duration\":4.8"), body)
        assertTrue(body.contains("\"shot_ref\":\"S001-0002\""), body)
        assertTrue(body.contains("16mm grain"), body)
    }

    @Test
    fun `the job id reaches the status url`() = runTest {
        client.render(
            tool("runway", JobProtocol(
                statusEndpoint = "${base()}/runway/status/{{jobId}}",
                succeededValues = listOf("SUCCEEDED"), pollSeconds = 1.0,
            )),
            target, "sk-rw-TESTKEY123",
        )
        assertTrue(requests.any { it.path == "/runway/status/task_01" },
                   requests.map { it.path }.toString())
    }

    // ── failure paths ──────────────────────────────────────────────────────

    @Test
    fun `a vendor failure is reported, not silently billed`() = runTest {
        val error = assertFailsWith<RenderError.JobFailed> {
            client.render(
                tool("fail", JobProtocol(
                    statusEndpoint = "${base()}/fail/status/{{jobId}}",
                    failureMessagePath = "failure",
                    succeededValues = listOf("SUCCEEDED"), failedValues = listOf("FAILED"),
                    pollSeconds = 1.0,
                )),
                target, "sk-TESTKEY123",
            )
        }
        assertTrue(error.message!!.contains("content policy"), error.message!!)
        assertFalse(error.isRetryable)
    }

    @Test
    fun `a job that never finishes times out rather than hanging`() = runTest {
        assertFailsWith<RenderError.JobTimedOut> {
            client.render(
                tool("stuck", JobProtocol(
                    statusEndpoint = "${base()}/stuck/status/{{jobId}}",
                    succeededValues = listOf("SUCCEEDED"),
                    pollSeconds = 1.0, timeoutSeconds = 0.05,
                )),
                target, "sk-TESTKEY123",
            )
        }
    }

    @Test
    fun `a submit reply with no job id fails clearly`() = runTest {
        val error = assertFailsWith<RenderError.BadJobResponse> {
            client.render(
                tool("noid", JobProtocol(
                    statusEndpoint = "${base()}/noid/status/{{jobId}}",
                    pollSeconds = 1.0,
                )),
                target, "sk-TESTKEY123",
            )
        }
        assertTrue(error.message!!.contains("no job id"), error.message!!)
    }

    @Test
    fun `an http error carries the status and redacts the key`() = runTest {
        val error = assertFailsWith<RenderError.Http> {
            client.render(
                tool("unauth", JobProtocol(
                    statusEndpoint = "${base()}/unauth/status/{{jobId}}", pollSeconds = 1.0,
                ), submitPath = "/unauth/submit"),
                target, "sk-SECRETKEY-abcdef",
            )
        }
        assertEquals(401, error.status)
        assertFalse(error.message!!.contains("SECRETKEY"), "the key must never appear in an error")
    }

    @Test
    fun `a tool with no endpoint cannot be called live`() = runTest {
        assertFailsWith<RenderError.NotCallable> {
            client.render(tool("x", null).copy(endpoint = null), target, "k")
        }
    }

    @Test
    fun `a tool that needs a key refuses without one`() = runTest {
        assertFailsWith<RenderError.MissingKey> {
            client.render(tool("runway", null), target, null)
        }
    }

    // ── synchronous vendors ────────────────────────────────────────────────

    /** Speech APIs return audio inline; there is no job to follow. */
    @Test
    fun `a synchronous vendor's bytes are stored directly`() = runTest {
        val out = client.render(
            tool("sync", null, submitPath = "/sync/submit"),
            RenderTarget("S001-0009-dx", 3.0, "line reading"),
            "sk-TESTKEY123",
        )
        assertNotNull(out.localUrl)
        assertEquals(mp4.size.toLong(), out.bytes)
        assertTrue(File(mediaRoot, "S001-0009-dx-take1.mp3").exists(),
                   mediaRoot.list()!!.toList().toString())
    }

    // ── media store ────────────────────────────────────────────────────────

    @Test
    fun `media is named by shot and take, with unsafe characters stripped`() {
        val file = store.fileFor("S001-0004#2", 3, "mp4")
        assertEquals("S001-0004_2-take3.mp4", file.name)
    }

    @Test
    fun `the store reports what it holds`() = runTest {
        client.render(
            tool("runway", JobProtocol(
                statusEndpoint = "${base()}/runway/status/{{jobId}}",
                succeededValues = listOf("SUCCEEDED"), pollSeconds = 1.0,
            )),
            target, "sk-rw-TESTKEY123",
        )
        val (count, bytes) = store.inventory()
        assertEquals(1, count)
        assertEquals(mp4.size.toLong(), bytes)
    }

    private fun assertFalse(value: Boolean, message: String = "expected false") {
        assertTrue(!value, message)
    }
}
