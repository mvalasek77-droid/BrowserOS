package com.steroidos.cinema.engine

import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/**
 * The rack: every generator the app can call, as data rather than as code.
 *
 * A new model or a whole new vendor arrives as a JSON pack, not as a new build.
 * That is the whole claim of the design — one driver in [RenderClient], no code
 * per vendor — and it only holds if everything that differs between vendors is
 * expressible here: the endpoint, the auth header, the request body, where the
 * job id and status live in the reply, and how the vendor bills.
 */

/**
 * What a vendor charges *for*.
 *
 * A video generator bills by the second, a language model by the thousand
 * tokens, an image model by the picture. Pricing a screenplay as if its tokens
 * were seconds of footage is wrong by orders of magnitude, so the unit travels
 * with the rate.
 */
enum class PricingModel(val wire: String, val unitLabel: String) {
    PER_SECOND("per_second", "video seconds"),
    PER_MINUTE_AUDIO("per_minute_audio", "audio minutes"),
    PER_IMAGE("per_image", "images"),
    PER_1K_TOKENS("per_1k_tokens", "tokens"),
    PER_CALL("per_call", "calls"),
    PER_GPU_MINUTE("per_gpu_minute", "GPU minutes"),
    FLAT("flat", "flat fee");

    companion object {
        /**
         * An unrecognised pricing model falls back to per-second rather than
         * rejecting the tool, so a pack written against a later build still
         * loads. It is reported as a validation problem, not hidden.
         */
        fun from(wire: String): PricingModel =
            entries.firstOrNull { it.wire.equals(wire, ignoreCase = true) } ?: PER_SECOND

        fun isKnown(wire: String): Boolean = entries.any { it.wire.equals(wire, ignoreCase = true) }
    }
}

@Serializable
data class PricingSpec(
    val model: String = "per_second",
    val rate: Double = 0.0,
    /** Shortest billable quantity, in this tool's units. Runway's is 5 seconds. */
    val minUnit: Double = 0.0,
    /** Billing step, in this tool's units. */
    val granularity: Double = 0.0,
) {
    val pricingModel: PricingModel get() = PricingModel.from(model)
}

@Serializable
data class SpeedSpec(
    /** Wall-clock seconds of generation per second of finished media. */
    val secondsPerOutputSecond: Double? = null,
    /** …or throughput, for output not measured in time. */
    val unitsPerHour: Double? = null,
)

@Serializable
data class LimitsSpec(
    val maxShotSeconds: Double? = null,
    val maxConcurrency: Int = 1,
)

@Serializable
data class JobProtocolSpec(
    val statusEndpoint: String = "",
    val statusMethod: String = "GET",
    @SerialName("jobIDPath") val jobIdPath: String = "id",
    val statusPath: String = "status",
    @SerialName("resultURLPath") val resultUrlPath: String = "output.0",
    val failureMessagePath: String? = null,
    val succeededValues: List<String> = emptyList(),
    val failedValues: List<String> = emptyList(),
    val pollSeconds: Double = 5.0,
    val timeoutSeconds: Double = 900.0,
) {
    fun toJobProtocol(): JobProtocol = JobProtocol(
        statusEndpoint = statusEndpoint,
        statusMethod = statusMethod,
        jobIdPath = jobIdPath,
        statusPath = statusPath,
        resultUrlPath = resultUrlPath,
        failureMessagePath = failureMessagePath,
        succeededValues = succeededValues.ifEmpty {
            listOf("succeeded", "success", "completed", "complete", "done")
        },
        failedValues = failedValues.ifEmpty {
            listOf("failed", "error", "cancelled", "canceled")
        },
        pollSeconds = pollSeconds,
        timeoutSeconds = timeoutSeconds,
    )
}

@Serializable
data class ToolSpec(
    val id: String = "",
    val name: String = "",
    val vendor: String = "",
    val version: String = "1.0.0",
    val status: String = "stable",
    val capabilities: List<String> = emptyList(),
    val pricing: PricingSpec = PricingSpec(),
    val quality: Double = 0.8,
    val speed: SpeedSpec = SpeedSpec(),
    val limits: LimitsSpec = LimitsSpec(),
    /** Tiers this tool is good enough for. Empty means every tier. */
    val tiers: List<String> = emptyList(),
    /** Free text for the rack screen — where a rate came from, what to replace. */
    val notes: String? = null,
    /** When the rate was last checked, so a stale quote is visibly stale. */
    val ratesAsOf: String? = null,
    val keyRef: String? = null,
    val endpoint: String? = null,
    val method: String = "POST",
    val headers: Map<String, String> = emptyMap(),
    val body: Map<String, String> = emptyMap(),
    val jobProtocol: JobProtocolSpec? = null,
) {
    fun toVendorTool(): VendorTool = VendorTool(
        id = id,
        name = name.ifEmpty { id },
        vendor = vendor,
        endpoint = endpoint,
        method = method,
        headers = headers,
        body = body,
        jobProtocol = jobProtocol?.toJobProtocol(),
        keyRef = keyRef,
        maxShotSeconds = limits.maxShotSeconds,
        maxConcurrency = limits.maxConcurrency.coerceAtLeast(1),
        ratePerSecond = pricing.rate,
        minBillableUnits = pricing.minUnit,
        billingGranularity = pricing.granularity,
        quality = quality,
        capabilities = capabilities,
        status = status,
        version = version,
        pricingModel = pricing.pricingModel,
        secondsPerOutputSecond = speed.secondsPerOutputSecond,
        unitsPerHour = speed.unitsPerHour,
        tiers = tiers.mapNotNull { name ->
            ProductionTier.entries.firstOrNull { it.name.equals(name, ignoreCase = true) }
        }.toSet(),
        notes = notes,
        ratesAsOf = ratesAsOf,
    )

    /**
     * What is wrong with this entry, in words a person can act on.
     *
     * A pack is user-supplied data that will be handed real money and a real
     * API key, so it is checked before it reaches either. The costly mistake is
     * a tool that looks callable but has no way to follow its job: the POST
     * returns "queued", that reads as success, and the run reports a finished
     * film with nothing on disk.
     */
    fun validationErrors(): List<String> {
        val problems = mutableListOf<String>()
        if (id.isBlank()) problems += "no id"
        if (vendor.isBlank()) problems += "no vendor"
        if (pricing.rate < 0) problems += "negative rate"
        if (!PricingModel.isKnown(pricing.model)) {
            // Priced as per-second so the tool still loads, but say so: a token
            // rate read as a per-second rate is off by a factor of a thousand.
            problems += "unknown pricing model \"${pricing.model}\""
        }
        for (name in tiers) {
            if (ProductionTier.entries.none { it.name.equals(name, ignoreCase = true) }) {
                problems += "unknown tier \"$name\""
            }
        }
        for (capability in capabilities) {
            if (!Capability.isWellFormed(capability)) {
                problems += "capability \"$capability\" must look like \"domain.op\""
            }
        }
        if (pricing.minUnit < 0) problems += "negative minimum billable unit"
        if (pricing.granularity < 0) problems += "negative billing granularity"
        if (quality !in 0.0..1.0) problems += "quality must be between 0 and 1"
        if (limits.maxConcurrency < 1) problems += "concurrency must be at least 1"
        limits.maxShotSeconds?.let { if (it <= 0) problems += "maxShotSeconds must be positive" }

        endpoint?.takeIf { it.isNotBlank() }?.let { url ->
            if (!url.startsWith("https://")) {
                // An API key in a header over plaintext is a leaked API key.
                problems += "endpoint must be https"
            }
        }
        if (headers.values.any { it.contains("{{apiKey}}") } && keyRef.isNullOrBlank()) {
            problems += "a header wants {{apiKey}} but no keyRef says which key"
        }
        jobProtocol?.let { job ->
            if (job.statusEndpoint.isBlank()) problems += "jobProtocol has no statusEndpoint"
            if (job.succeededValues.isEmpty() && job.failedValues.isEmpty()) {
                // Defaults would be substituted, but silence here usually means
                // the pack author did not check the vendor's vocabulary.
                problems += "jobProtocol names no succeeded or failed values"
            }
            if (job.pollSeconds <= 0) problems += "pollSeconds must be positive"
            if (job.timeoutSeconds <= 0) problems += "timeoutSeconds must be positive"
        }
        return problems
    }
}

@Serializable
data class ToolPack(
    val name: String = "",
    val version: String = "1.0.0",
    val description: String = "",
    val tools: List<ToolSpec> = emptyList(),
) {
    companion object {
        @OptIn(ExperimentalSerializationApi::class)
        private val json = Json {
            ignoreUnknownKeys = true      // packs carry prose fields we do not read
            isLenient = true
            allowTrailingComma = true
        }

        /** Parse a pack, or say why it could not be read. */
        fun parse(text: String): Result<ToolPack> = runCatching { json.decodeFromString(text) }

        /**
         * The packs shipped with the app, read from the engine's own resources
         * so a build always has a rack even before the user imports anything.
         *
         * These are templates. Vendor endpoint paths, auth headers and API
         * versions change often, so each is marked experimental and should be
         * confirmed with one real request before a whole film is run against
         * it.
         */
        fun builtIn(): List<ToolPack> = BUNDLED.mapNotNull { name ->
            val text = ToolPack::class.java.getResourceAsStream("/packs/$name")
                ?.use { it.readBytes().decodeToString() } ?: return@mapNotNull null
            parse(text).getOrNull()
        }

        private val BUNDLED = listOf("async-video-vendors.json", "production-planning.json")
    }
}

/** Why a pack was rejected. */
class ToolPackException(message: String) : Exception(message)

/**
 * The tools currently installed, and the questions the UI asks of them.
 *
 * Immutable, like the timeline: installing a pack returns a new registry. That
 * keeps it safe to read from a composition while a run is in flight.
 */
data class ToolRegistry(val tools: List<VendorTool> = emptyList()) {

    fun tool(id: String): VendorTool? = tools.firstOrNull { it.id == id }

    /** Every distinct API key the rack can consume, for the keys screen. */
    val keyRefs: List<String>
        get() = tools.mapNotNull { it.keyRef }.filter { it.isNotBlank() }.distinct().sorted()

    /**
     * Tools that could do this job, best first.
     *
     * Ranked by quality and then by price, and filtered to what can actually
     * run: a tool whose key is missing is not a candidate, because offering it
     * only produces a failure the user has to interpret later.
     */
    fun candidates(
        capability: String,
        availableKeys: Set<String>? = emptySet(),
        includeExperimental: Boolean = true,
        requireCallable: Boolean = true,
        tier: ProductionTier? = null,
    ): List<VendorTool> = tools
        .filter { it.supports(capability) }
        .filter { includeExperimental || !it.isExperimental }
        .filter { !requireCallable || it.canCallLive }
        .filter { tier == null || it.servesTier(tier) }
        .filter { tool ->
            // A null key set means "do not filter by keys" — the planner uses
            // that to quote the whole rack, which is a different question from
            // what this device can run right now.
            val ref = tool.keyRef
            availableKeys == null || ref.isNullOrBlank() || availableKeys.contains(ref)
        }
        .sortedWith(compareByDescending<VendorTool> { it.quality }.thenBy { it.ratePerSecond })

    /** Which keys a chosen set of tools still needs before a live run. */
    fun missingKeys(toolIds: Collection<String>, availableKeys: Set<String>): List<String> =
        toolIds.mapNotNull { tool(it)?.keyRef }
            .filter { it.isNotBlank() && !availableKeys.contains(it) }
            .distinct().sorted()

    /**
     * Install a pack. Entries that do not validate are reported rather than
     * installed, and the rest still land — one bad tool in a pack of six should
     * not cost the user the other five.
     */
    fun installing(pack: ToolPack): Pair<ToolRegistry, List<String>> {
        val rejected = mutableListOf<String>()
        val accepted = mutableListOf<VendorTool>()
        for (spec in pack.tools) {
            val problems = spec.validationErrors()
            if (problems.isNotEmpty()) {
                rejected += "${spec.id.ifBlank { "(unnamed)" }}: ${problems.joinToString("; ")}"
                continue
            }
            accepted += spec.toVendorTool()
        }
        // A later pack replaces a tool of the same id, so a pack can ship a
        // corrected rate without the user removing the old entry first.
        val merged = (tools.filter { existing -> accepted.none { it.id == existing.id } } + accepted)
            .sortedBy { it.id }
        return Pair(copy(tools = merged), rejected)
    }

    fun removing(id: String): ToolRegistry = copy(tools = tools.filterNot { it.id == id })
}
