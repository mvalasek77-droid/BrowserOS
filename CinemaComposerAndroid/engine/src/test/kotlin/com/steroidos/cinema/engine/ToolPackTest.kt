package com.steroidos.cinema.engine

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * Vendor packs are user-supplied data that get handed an API key and real
 * money, so they are checked before they reach either.
 */
class ToolPackTest {

    // ── the packs that ship ────────────────────────────────────────────────

    @Test
    fun `the bundled pack loads and every tool in it validates`() {
        val packs = ToolPack.builtIn()
        assertTrue(packs.isNotEmpty(), "no pack shipped with the engine")

        val tools = packs.flatMap { it.tools }
        assertTrue(tools.size >= 4, "expected the async video vendors, got ${tools.size}")
        tools.forEach { spec ->
            assertEquals(emptyList(), spec.validationErrors(), "${spec.id} does not validate")
        }
        assertTrue(tools.map { it.vendor }.containsAll(listOf("runway", "luma", "kling")))
    }

    @Test
    fun `installing the bundled pack rejects nothing`() {
        val (registry, rejected) = ToolRegistry().installing(ToolPack.builtIn().first())
        assertEquals(emptyList(), rejected)
        assertTrue(registry.tools.isNotEmpty())
    }

    /** The pack's own numbers must survive the trip into a callable tool. */
    @Test
    fun `runway's pricing and limits come through intact`() {
        val (registry, _) = ToolRegistry().installing(ToolPack.builtIn().first())
        val runway = registry.tool("runway-gen")
        assertNotNull(runway)

        assertEquals(0.25, runway.ratePerSecond, 1e-9)
        assertEquals(5.0, runway.minBillableSeconds, 1e-9)
        assertEquals(1.0, runway.billingGranularity, 1e-9)
        assertEquals(10.0, runway.maxShotSeconds!!, 1e-9)
        assertEquals(3, runway.maxConcurrency)
        assertEquals("runway", runway.keyRef)
        assertTrue(runway.canCallLive)
        assertTrue(runway.isExperimental, "an unverified template must not look stable")
        assertTrue(runway.supports("video.t2v"))

        // The capitalised JSON keys have to map, or polling silently breaks.
        val job = runway.jobProtocol
        assertNotNull(job)
        assertEquals("id", job.jobIdPath)
        assertEquals("output.0", job.resultUrlPath)
        assertEquals(listOf("SUCCEEDED"), job.succeededValues)
        assertTrue(job.statusEndpoint.contains("{{jobId}}"))
    }

    @Test
    fun `a synchronous tool has no job protocol and that is allowed`() {
        val (registry, _) = ToolRegistry().installing(ToolPack.builtIn().first())
        val voice = registry.tool("elevenlabs-voice-sync")
        assertNotNull(voice)
        assertNull(voice.jobProtocol, "a speech API returns audio inline; there is no job")
    }

    // ── billing ────────────────────────────────────────────────────────────

    /**
     * The one that matters for a budget. A vendor with a five-second minimum
     * bills five seconds for a two-second cutaway, and a film is mostly short
     * shots — ignoring it under-estimates the whole production.
     */
    @Test
    fun `a short shot is billed at the vendor's minimum`() {
        val tool = tool(rate = 0.25, min = 5.0, granularity = 1.0)
        assertEquals(5.0, tool.billableSeconds(2.0), 1e-9)
        assertEquals(1.25, tool.estimatedCost(2.0), 1e-9)
    }

    @Test
    fun `a long shot is rounded up to the billing step`() {
        val tool = tool(rate = 0.25, min = 5.0, granularity = 1.0)
        assertEquals(8.0, tool.billableSeconds(7.2), 1e-9)
        assertEquals(2.0, tool.estimatedCost(7.2), 1e-9)
    }

    @Test
    fun `a vendor with no minimum and no step bills what was asked`() {
        val tool = tool(rate = 0.30, min = 0.0, granularity = 0.0)
        assertEquals(7.2, tool.billableSeconds(7.2), 1e-9)
    }

    @Test
    fun `nothing is billed for nothing`() {
        val tool = tool(rate = 0.25, min = 5.0, granularity = 1.0)
        assertEquals(0.0, tool.billableSeconds(0.0), 1e-9)
        assertEquals(0.0, tool.billableSeconds(-3.0), 1e-9)
        assertEquals(0.0, tool.billableSeconds(Double.NaN), 1e-9)
    }

    @Test
    fun `a shot longer than the ceiling needs more than one call`() {
        val tool = tool(rate = 0.25, min = 5.0, granularity = 1.0, ceiling = 10.0)
        assertEquals(1, tool.callsFor(9.0))
        assertEquals(1, tool.callsFor(10.0))
        assertEquals(2, tool.callsFor(10.5))
        assertEquals(4, tool.callsFor(36.0))
    }

    // ── validation ─────────────────────────────────────────────────────────

    @Test
    fun `a plaintext endpoint is refused, because the key travels in a header`() {
        val spec = spec().copy(endpoint = "http://api.example.com/v1/video")
        assertTrue(spec.validationErrors().any { it.contains("https") },
                   spec.validationErrors().toString())
    }

    @Test
    fun `a header that wants a key but names none is refused`() {
        val spec = spec().copy(
            headers = mapOf("authorization" to "Bearer {{apiKey}}"),
            keyRef = null,
        )
        assertTrue(spec.validationErrors().any { it.contains("keyRef") },
                   spec.validationErrors().toString())
    }

    @Test
    fun `an async tool with no status endpoint is refused`() {
        val spec = spec().copy(jobProtocol = JobProtocolSpec(
            statusEndpoint = "", succeededValues = listOf("done"),
        ))
        assertTrue(spec.validationErrors().any { it.contains("statusEndpoint") },
                   spec.validationErrors().toString())
    }

    @Test
    fun `nonsense numbers are refused`() {
        assertTrue(spec().copy(pricing = PricingSpec(rate = -1.0)).validationErrors().isNotEmpty())
        assertTrue(spec().copy(quality = 2.0).validationErrors().isNotEmpty())
        assertTrue(spec().copy(limits = LimitsSpec(maxConcurrency = 0)).validationErrors().isNotEmpty())
        assertTrue(spec().copy(limits = LimitsSpec(maxShotSeconds = 0.0)).validationErrors().isNotEmpty())
    }

    @Test
    fun `unreadable json is reported rather than thrown`() {
        val result = ToolPack.parse("{ this is not json")
        assertTrue(result.isFailure)
    }

    @Test
    fun `a pack with prose fields we do not read still loads`() {
        val result = ToolPack.parse(
            """{"name":"p","version":"1","notes":"ignore me",
               "tools":[{"id":"t","vendor":"v","unknownThing":42}]}"""
        )
        assertTrue(result.isSuccess, result.exceptionOrNull()?.message ?: "")
        assertEquals("t", result.getOrThrow().tools.single().id)
    }

    // ── the registry ───────────────────────────────────────────────────────

    /** One bad tool must not cost the user the rest of the pack. */
    @Test
    fun `a bad entry is reported and the good ones still install`() {
        val pack = ToolPack(tools = listOf(
            spec().copy(id = "good"),
            spec().copy(id = "bad", endpoint = "http://nope.example.com"),
        ))
        val (registry, rejected) = ToolRegistry().installing(pack)
        assertEquals(1, rejected.size)
        assertTrue(rejected.single().startsWith("bad:"), rejected.single())
        assertNotNull(registry.tool("good"))
        assertNull(registry.tool("bad"))
    }

    @Test
    fun `a later pack replaces a tool of the same id, so a rate can be corrected`() {
        val first = ToolPack(tools = listOf(spec().copy(id = "t", pricing = PricingSpec(rate = 0.25))))
        val second = ToolPack(tools = listOf(spec().copy(id = "t", pricing = PricingSpec(rate = 0.19))))
        val (one, _) = ToolRegistry().installing(first)
        val (two, _) = one.installing(second)
        assertEquals(1, two.tools.size)
        assertEquals(0.19, two.tool("t")!!.ratePerSecond, 1e-9)
    }

    @Test
    fun `the registry lists every key the rack consumes`() {
        val (registry, _) = ToolRegistry().installing(ToolPack.builtIn().first())
        assertEquals(listOf("elevenlabs", "kling", "luma", "runway"), registry.keyRefs)
    }

    /**
     * A tool whose key is missing is not offered. Offering it only produces a
     * failure the user has to interpret after the fact.
     */
    @Test
    fun `candidates are hidden until their key is present, and ranked by quality`() {
        val (registry, _) = ToolRegistry().installing(ToolPack.builtIn().first())

        assertEquals(emptyList(), registry.candidates("video.t2v", availableKeys = emptySet()))

        val withRunway = registry.candidates("video.t2v", availableKeys = setOf("runway"))
        assertEquals(listOf("runway-gen"), withRunway.map { it.id })

        val all = registry.candidates(
            "video.t2v", availableKeys = setOf("runway", "luma", "kling"),
        )
        // Runway 0.86, Luma 0.84, Kling 0.80 — best picture first.
        assertEquals(listOf("runway-gen", "luma-dream", "kling-motion"), all.map { it.id })
    }

    @Test
    fun `candidates can exclude unverified templates`() {
        val (registry, _) = ToolRegistry().installing(ToolPack.builtIn().first())
        val stable = registry.candidates(
            "video.t2v",
            availableKeys = setOf("runway", "luma", "kling"),
            includeExperimental = false,
        )
        assertEquals(emptyList(), stable, "the bundled templates are all unverified")
    }

    @Test
    fun `missing keys are named so the user knows what to add`() {
        val (registry, _) = ToolRegistry().installing(ToolPack.builtIn().first())
        assertEquals(
            listOf("kling", "runway"),
            registry.missingKeys(listOf("runway-gen", "kling-motion"), setOf("luma")),
        )
        assertEquals(
            emptyList(),
            registry.missingKeys(listOf("runway-gen"), setOf("runway")),
        )
    }

    @Test
    fun `removing a tool takes it off the rack`() {
        val (registry, _) = ToolRegistry().installing(ToolPack.builtIn().first())
        val fewer = registry.removing("runway-gen")
        assertNull(fewer.tool("runway-gen"))
        assertFalse("runway" in fewer.keyRefs)
    }

    // ── helpers ────────────────────────────────────────────────────────────

    private fun spec() = ToolSpec(
        id = "t", name = "T", vendor = "v",
        capabilities = listOf("video.t2v"),
        pricing = PricingSpec(rate = 0.2, minUnit = 5.0, granularity = 1.0),
        limits = LimitsSpec(maxShotSeconds = 10.0, maxConcurrency = 2),
        keyRef = "v",
        endpoint = "https://api.example.com/v1/video",
        headers = mapOf("authorization" to "Bearer {{apiKey}}"),
        jobProtocol = JobProtocolSpec(
            statusEndpoint = "https://api.example.com/v1/tasks/{{jobId}}",
            succeededValues = listOf("done"),
        ),
    )

    private fun tool(
        rate: Double, min: Double, granularity: Double, ceiling: Double? = null,
    ) = spec().copy(
        pricing = PricingSpec(rate = rate, minUnit = min, granularity = granularity),
        limits = LimitsSpec(maxShotSeconds = ceiling, maxConcurrency = 1),
    ).toVendorTool()
}
