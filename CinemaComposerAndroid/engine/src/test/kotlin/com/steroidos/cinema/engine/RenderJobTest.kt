package com.steroidos.cinema.engine

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * The render path: turning a budget line into per-shot vendor work, and reading
 * three vendors' genuinely different reply shapes with one piece of code.
 */
class RenderJobTest {

    // ── JSON paths ─────────────────────────────────────────────────────────

    /**
     * Every vendor buries the file somewhere different. A path in the pack
     * beats a special case in the code for each of them.
     */
    @Test
    fun `json path reaches the shapes real vendors return`() {
        val runway = mapOf(
            "id" to "task_01", "status" to "SUCCEEDED",
            "output" to listOf("https://cdn/x.mp4"),
        )
        assertEquals("task_01", JsonPath.string("id", runway))
        assertEquals("https://cdn/x.mp4", JsonPath.string("output.0", runway))

        val luma = mapOf(
            "id" to "gen_9", "state" to "completed",
            "assets" to mapOf("video" to "https://cdn/y.mp4"),
        )
        assertEquals("completed", JsonPath.string("state", luma))
        assertEquals("https://cdn/y.mp4", JsonPath.string("assets.video", luma))

        val kling = mapOf("data" to mapOf(
            "task_id" to "k7", "task_status" to "succeed",
            "task_result" to mapOf("videos" to listOf(mapOf("url" to "https://cdn/z.mp4"))),
        ))
        assertEquals("k7", JsonPath.string("data.task_id", kling))
        assertEquals("https://cdn/z.mp4",
                     JsonPath.string("data.task_result.videos.0.url", kling))
    }

    @Test
    fun `json path coerces numbers and misses cleanly`() {
        val root = mapOf("id" to 4021, "ok" to true, "ratio" to 2.0)
        // Vendors return ids as both strings and numbers.
        assertEquals("4021", JsonPath.string("id", root))
        assertEquals("true", JsonPath.string("ok", root))
        assertEquals("2", JsonPath.string("ratio", root))
        assertNull(JsonPath.string("nope", root))
        assertNull(JsonPath.string("id.deeper", root))
        assertNull(JsonPath.string("output.3", root))
    }

    // ── per-shot targets ───────────────────────────────────────────────────

    @Test
    fun `a shot is split to fit the vendor ceiling`() {
        val target = RenderTarget("S001-0004", 14.2, "wide, dusk")
        val pieces = target.segments(10.0)
        assertEquals(2, pieces.size)
        assertEquals(listOf("S001-0004#1", "S001-0004#2"), pieces.map { it.id })
        assertEquals(14.2, pieces.sumOf { it.seconds }, 0.05)
        assertTrue(pieces.all { it.seconds <= 10.0 })
    }

    @Test
    fun `a shot that already fits is left alone`() {
        val target = RenderTarget("S001-0001", 6.0, "close")
        assertEquals(listOf(target), target.segments(10.0))
        assertEquals(listOf(target), target.segments(null))
    }

    @Test
    fun `a very long shot splits into as many pieces as it needs`() {
        val pieces = RenderTarget("LONG", 47.0, "aerial").segments(10.0)
        assertEquals(5, pieces.size)
        assertTrue(pieces.all { it.seconds <= 10.0 })
        assertEquals(47.0, pieces.sumOf { it.seconds }, 0.1)
    }

    // ── job protocol ───────────────────────────────────────────────────────

    /** A pack should only have to say what its vendor does differently. */
    @Test
    fun `job protocol defaults cover the common case`() {
        val job = JobProtocol(statusEndpoint = "https://api/v1/tasks/{{jobId}}")
        assertEquals("id", job.jobIdPath)
        assertEquals("status", job.statusPath)
        assertEquals("output.0", job.resultUrlPath)
        assertEquals("GET", job.statusMethod)
        assertTrue(job.isSucceeded("SUCCEEDED"))
        assertTrue(job.isSucceeded("completed"))
        assertTrue(job.isFailed("FAILED"))
        assertFalse(job.isSucceeded("RUNNING"))
    }

    /** Kling uses `succeed`, not `succeeded` — one character that would stop a poll forever. */
    @Test
    fun `a vendor's own status words are respected`() {
        val kling = JobProtocol(
            statusEndpoint = "https://api/{{jobId}}",
            statusPath = "data.task_status",
            succeededValues = listOf("succeed"),
            failedValues = listOf("failed"),
        )
        assertTrue(kling.isSucceeded("succeed"))
        assertFalse(kling.isSucceeded("succeeded"))
        assertFalse(kling.isSucceeded("processing"))
    }

    // ── templates ──────────────────────────────────────────────────────────

    /**
     * The headline fix in the iOS engine: `{{units}}` must resolve to the shot,
     * not the whole department's footage.
     */
    @Test
    fun `templates resolve to the shot being generated`() {
        val body = mapOf(
            "promptText" to "{{prompt}}",
            "duration" to "{{seconds}}",
            "shot_ref" to "{{shotId}}",
        ).mapValues {
            TemplateFiller.fill(it.value, "16mm grain", 4.8, "S001-0002", 1, "sk-TEST")
        }
        assertEquals("16mm grain", body["promptText"])
        assertEquals("4.80", body["duration"])
        assertEquals("S001-0002", body["shot_ref"])
    }

    @Test
    fun `the job id is only filled once it is known`() {
        val url = "https://api/v1/tasks/{{jobId}}"
        // Before submit there is no id, so the placeholder must survive.
        assertEquals(url, TemplateFiller.fill(url, "p", 1.0, "S", 1, "k"))
        assertEquals("https://api/v1/tasks/job_7",
                     TemplateFiller.fill(url, "p", 1.0, "S", 1, "k", jobId = "job_7"))
    }

    @Test
    fun `numeric body values are sent as numbers`() {
        val typed = TemplateFiller.typedBody(mapOf(
            "duration" to "5.00",
            "prompt" to "a slow push in",
            "model" to "gen3a_turbo",
        ))
        assertEquals(5.0, typed["duration"])
        assertTrue(typed["prompt"] is String, "prose must stay a string")
        assertTrue(typed["model"] is String, "a model id must not become a number")
    }

    // ── retry policy ───────────────────────────────────────────────────────

    /**
     * Retrying a vendor that said "failed" burns money for nothing, which is
     * the one thing this app exists to prevent.
     */
    @Test
    fun `only transient failures are retried`() {
        assertTrue(RenderError.Http(503, "").isRetryable)
        assertTrue(RenderError.Http(429, "").isRetryable)
        assertTrue(RenderError.Transport("dropped").isRetryable)
        assertTrue(RenderError.JobTimedOut(900.0).isRetryable)

        assertFalse(RenderError.JobFailed("moderation").isRetryable)
        assertFalse(RenderError.BadJobResponse("no id").isRetryable)
        assertFalse(RenderError.Http(400, "").isRetryable)
        assertFalse(RenderError.MissingKey("runway").isRetryable)
        assertFalse(RenderError.Cancelled.isRetryable)
    }
}
