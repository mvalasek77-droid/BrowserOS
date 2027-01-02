package com.steroidos.cinema.engine

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.File
import java.util.concurrent.TimeUnit
import kotlin.math.ceil
import kotlin.math.max

/** A generator as a tool pack describes it. */
data class VendorTool(
    val id: String,
    val name: String,
    val vendor: String,
    val endpoint: String?,
    val method: String = "POST",
    val headers: Map<String, String> = emptyMap(),
    val body: Map<String, String> = emptyMap(),
    val jobProtocol: JobProtocol? = null,
    val keyRef: String? = null,
    val maxShotSeconds: Double? = null,
    val maxConcurrency: Int = 1,
    val ratePerSecond: Double = 0.0,
    /**
     * The smallest quantity the vendor will bill for, in this tool's own units.
     * Runway charges a five-second minimum, so a two-second cutaway costs five
     * seconds — ignoring this under-estimates every short shot, and a film is
     * mostly short shots.
     */
    val minBillableUnits: Double = 0.0,
    /** Billing step. 1.0 means whole seconds, rounded up. */
    val billingGranularity: Double = 0.0,
    val quality: Double = 0.8,
    val capabilities: List<String> = emptyList(),
    val status: String = "stable",
    val version: String = "1.0.0",
    /**
     * What a unit *is* for this tool. Video generators bill per second, but the
     * planning layer also has to price screenplay tokens, storyboard images and
     * minutes of dialogue, and those are not seconds — pricing a token per
     * second would be wrong by three orders of magnitude.
     */
    val pricingModel: PricingModel = PricingModel.PER_SECOND,
    /** Wall-clock seconds of generation per second of finished media. */
    val secondsPerOutputSecond: Double? = null,
    /** …or throughput, for tools whose output is not measured in time. */
    val unitsPerHour: Double? = null,
    /** Tiers this tool is good enough for. Empty means every tier. */
    val tiers: Set<ProductionTier> = emptySet(),
    val notes: String? = null,
    val ratesAsOf: String? = null,
) {
    val canCallLive: Boolean get() = !endpoint.isNullOrEmpty()
    val requiresKey: Boolean get() = !keyRef.isNullOrEmpty()
    val isExperimental: Boolean get() = status.equals("experimental", ignoreCase = true)

    fun supports(capability: String): Boolean =
        capabilities.any { it.equals(capability, ignoreCase = true) }

    fun servesTier(tier: ProductionTier): Boolean = tiers.isEmpty() || tiers.contains(tier)

    /**
     * What the vendor will actually bill for [units] of work, which is not
     * [units]: it is rounded up to the billing step and then floored at the
     * vendor's minimum.
     */
    fun billableUnits(units: Double): Double {
        if (!units.isFinite() || units <= 0.0) return 0.0
        val stepped = if (billingGranularity > 0.0) {
            kotlin.math.ceil(units / billingGranularity) * billingGranularity
        } else units
        return kotlin.math.max(stepped, minBillableUnits)
    }

    /** The video-facing name for [billableUnits]; a unit here is a second. */
    fun billableSeconds(seconds: Double): Double = billableUnits(seconds)

    fun estimatedCost(units: Double): Double {
        val billable = billableUnits(units)
        return when (pricingModel) {
            // The rate is per thousand tokens, and a feature's screenplay runs
            // to hundreds of thousands of them.
            PricingModel.PER_1K_TOKENS -> billable / 1000.0 * ratePerSecond
            // A flat fee is owed once the tool is used at all, and not at all
            // if it isn't — otherwise an unused tool quietly joins the invoice.
            PricingModel.FLAT -> if (billable > 0.0) ratePerSecond else 0.0
            else -> billable * ratePerSecond
        }
    }

    /** Wall-clock seconds one worker needs to produce [units] of output. */
    fun estimatedSeconds(units: Double): Double {
        secondsPerOutputSecond?.let { return units * it }
        unitsPerHour?.let { if (it > 0.0) return units / it * 3600.0 }
        return units * 2.0
    }

    /** How many calls a shot of this length needs, given the vendor's ceiling. */
    fun callsFor(seconds: Double): Int {
        val ceiling = maxShotSeconds ?: return 1
        if (ceiling <= 0.0 || !seconds.isFinite() || seconds <= ceiling) return 1
        return kotlin.math.ceil(seconds / ceiling).toInt()
    }
}

/** Where generated footage lands. The app passes its own `filesDir`. */
class MediaStore(private val root: File) {

    init { root.mkdirs() }

    fun fileFor(shotId: String, take: Int, extension: String): File {
        val safe = shotId.replace(Regex("[/\\\\:*?\"<>|# ]"), "_")
        val ext = extension.ifEmpty { "mp4" }
        return File(root, "$safe-take$take.$ext")
    }

    fun inventory(): Pair<Int, Long> {
        val files = root.listFiles()?.filter { it.isFile } ?: emptyList()
        return Pair(files.size, files.sumOf { it.length() })
    }

    companion object {
        /** Best guess at a file extension from the URL or the content type. */
        fun extensionFor(url: String?, contentType: String?): String {
            val fromUrl = url?.substringAfterLast('.', "")?.substringBefore('?') ?: ""
            if (fromUrl.isNotEmpty() && fromUrl.length <= 5) return fromUrl
            val ct = contentType?.lowercase() ?: return "mp4"
            return when {
                ct.contains("mp4") -> "mp4"
                ct.contains("quicktime") -> "mov"
                ct.contains("webm") -> "webm"
                ct.contains("mpeg") -> "mp3"
                ct.contains("wav") -> "wav"
                ct.contains("png") -> "png"
                ct.contains("jpeg") || ct.contains("jpg") -> "jpg"
                else -> "mp4"
            }
        }

        /**
         * A `file://` URL for the timeline to point at.
         *
         * Not `File.toURI()`, which yields the single-slash `file:/path` form.
         * ExoPlayer and MediaMetadataRetriever both want an authority-form URL,
         * and a raw space in one makes `MediaItem.fromUri` fail at prepare time
         * rather than at parse time — which surfaces as a clip that silently
         * refuses to play. Encoding is per UTF-8 byte, so non-ASCII becomes
         * `%C3%B6` rather than `%F6`.
         */
        fun fileUrl(file: File): String {
            val encoded = buildString {
                for (byte in file.absolutePath.encodeToByteArray()) {
                    val c = byte.toInt().toChar()
                    if (byte >= 0 && (c.isLetterOrDigit() || c in "-._~/")) {
                        append(c)
                    } else {
                        append('%')
                        append((byte.toInt() and 0xFF).toString(16).uppercase().padStart(2, '0'))
                    }
                }
            }
            return "file://$encoded"
        }
    }
}

/**
 * Drives an asynchronous video generator all the way to a file.
 *
 * Real generators do not return media from the POST: they return a job id, run
 * for a minute or ten, and only then is there something to fetch. So this
 * submits, polls until the vendor says it is done, reads the result URL out of
 * the reply using the pack's paths, and downloads it into the media store.
 *
 * A tool with no job protocol is treated as synchronous, which is right for
 * speech APIs that return audio inline.
 */
class RenderClient private constructor(
    private val mediaStore: MediaStore,
    private val client: OkHttpClient,
    /** Scales every poll interval. Tests set it small; the app leaves it at 1. */
    private val pollScale: Double,
) {

    /**
     * The constructor the app uses. OkHttp stays out of the signature so it
     * stays an implementation detail: the app module never needs it on its
     * compile classpath, and swapping the HTTP client is not a breaking change
     * for callers.
     */
    constructor(mediaStore: MediaStore) : this(mediaStore, defaultClient(), 1.0)

    private val json = Json { ignoreUnknownKeys = true }

    suspend fun render(
        tool: VendorTool,
        target: RenderTarget,
        apiKey: String?,
    ): RenderOutput = withContext(Dispatchers.IO) {
        if (!tool.canCallLive) throw RenderError.NotCallable(tool.id)
        if (tool.requiresKey && apiKey.isNullOrEmpty()) {
            throw RenderError.MissingKey(tool.keyRef ?: tool.vendor)
        }

        val headers = tool.headers.mapValues { fillFor(it.value, tool, target, apiKey) }
        val submitted = submit(tool, target, apiKey, headers)

        val job = tool.jobProtocol
            ?: return@withContext storeInline(submitted, target)

        val jobId = JsonPath.string(job.jobIdPath, submitted.tree)
            ?.takeIf { it.isNotEmpty() }
            ?: throw RenderError.BadJobResponse("no job id at \"${job.jobIdPath}\"")

        val resultUrl = poll(job, jobId, tool, target, apiKey, headers)
        download(resultUrl, tool, target, headers)
    }

    // ── submit ─────────────────────────────────────────────────────────────

    private class Submitted(val bytes: ByteArray, val contentType: String?, val tree: Any?)

    private fun submit(
        tool: VendorTool,
        target: RenderTarget,
        apiKey: String?,
        headers: Map<String, String>,
    ): Submitted {
        val url = fillFor(tool.endpoint!!, tool, target, apiKey)
        val builder = Request.Builder().url(url)
        headers.forEach { (k, v) -> builder.header(k, v) }

        if (tool.method.uppercase() != "GET") {
            val raw = (if (tool.body.isEmpty()) {
                mapOf("prompt" to "{{prompt}}", "duration_seconds" to "{{units}}")
            } else tool.body).mapValues { fillFor(it.value, tool, target, apiKey) }
            val payload = encode(TemplateFiller.typedBody(raw))
            builder.header("Content-Type", "application/json")
            builder.method(
                tool.method.uppercase(),
                payload.toRequestBody("application/json".toMediaType()),
            )
        }

        val (bytes, contentType) = execute(builder.build(), apiKey)
        val tree = runCatching { toAny(json.parseToJsonElement(bytes.decodeToString())) }.getOrNull()
        return Submitted(bytes, contentType, tree)
    }

    // ── poll ───────────────────────────────────────────────────────────────

    private suspend fun poll(
        job: JobProtocol,
        jobId: String,
        tool: VendorTool,
        target: RenderTarget,
        apiKey: String?,
        headers: Map<String, String>,
    ): String {
        // Counted in the vendor's own poll intervals rather than off a wall
        // clock, so the number of attempts before giving up is identical
        // whatever `pollScale` is. The previous version compared
        // currentTimeMillis against a deadline, which under `runTest` meant the
        // test only terminated because the real HTTP calls happened to burn
        // real milliseconds while the delays were skipped — it was racing the
        // clock rather than exercising the state machine.
        val attempts = max(1, ceil(job.timeoutSeconds / max(job.pollSeconds, 0.001)).toInt())
        val intervalMs = (job.pollSeconds * pollScale * 1000).toLong().coerceAtLeast(1)

        repeat(attempts) {
            delay(intervalMs)

            val url = fillFor(job.statusEndpoint, tool, target, apiKey, jobId)
            val builder = Request.Builder().url(url).method(job.statusMethod.uppercase(), null)
            headers.forEach { (k, v) -> builder.header(k, v) }

            val (bytes, _) = execute(builder.build(), apiKey)
            val tree = runCatching { toAny(json.parseToJsonElement(bytes.decodeToString())) }
                .getOrNull() ?: throw RenderError.BadJobResponse("status reply was not JSON")

            val state = JsonPath.string(job.statusPath, tree)
                ?: throw RenderError.BadJobResponse("no status at \"${job.statusPath}\"")

            if (job.isFailed(state)) {
                val detail = job.failureMessagePath?.let { JsonPath.string(it, tree) } ?: state
                throw RenderError.JobFailed(redact(detail, apiKey))
            }
            if (!job.isSucceeded(state)) return@repeat   // still running

            return JsonPath.string(job.resultUrlPath, tree)
                ?: throw RenderError.BadJobResponse(
                    "job finished but no file at \"${job.resultUrlPath}\"")
        }
        throw RenderError.JobTimedOut(job.timeoutSeconds)
    }

    // ── download ───────────────────────────────────────────────────────────

    private fun download(
        url: String,
        tool: VendorTool,
        target: RenderTarget,
        headers: Map<String, String>,
    ): RenderOutput {
        val builder = Request.Builder().url(url)
        // Result URLs are usually pre-signed and reject an auth header, so only
        // send one when the vendor serves the file from its own API host.
        val sameHost = runCatching {
            url.toHttpUrlOrNull()?.host == tool.endpoint?.toHttpUrlOrNull()?.host
        }.getOrDefault(false)
        if (sameHost) headers.forEach { (k, v) -> builder.header(k, v) }

        val (bytes, contentType) = execute(builder.build(), null)
        val extension = MediaStore.extensionFor(url, contentType)
        val destination = mediaStore.fileFor(target.id, target.take, extension)
        destination.writeBytes(bytes)

        return RenderOutput(
            targetId = target.id,
            remoteUrl = url,
            localUrl = MediaStore.fileUrl(destination),
            bytes = bytes.size.toLong(),
            simulated = false,
        )
    }

    /** A synchronous vendor handed the bytes back directly. */
    private fun storeInline(submitted: Submitted, target: RenderTarget): RenderOutput {
        // A JSON reply from a synchronous tool is an answer, not media — a
        // script pass or a QC verdict. Only keep something that is a file.
        val looksLikeMedia = submitted.contentType?.contains("json", ignoreCase = true) != true
        var local: String? = null
        if (looksLikeMedia && submitted.bytes.isNotEmpty()) {
            val extension = MediaStore.extensionFor(null, submitted.contentType)
            val destination = mediaStore.fileFor(target.id, target.take, extension)
            destination.writeBytes(submitted.bytes)
            local = MediaStore.fileUrl(destination)
        }
        return RenderOutput(
            targetId = target.id,
            localUrl = local,
            bytes = submitted.bytes.size.toLong(),
            simulated = false,
        )
    }

    // ── plumbing ───────────────────────────────────────────────────────────

    private fun execute(request: Request, apiKey: String?): Pair<ByteArray, String?> {
        val response = try {
            client.newCall(request).execute()
        } catch (cancelled: CancellationException) {
            // Never mapped to Transport. runCatching used to swallow this along
            // with everything else, so a render the user had just stopped came
            // back looking like a failed shot the conductor should retry —
            // spending money on work that was deliberately cancelled.
            throw cancelled
        } catch (failure: Throwable) {
            throw RenderError.Transport(redact(failure.message ?: "transport failed", apiKey))
        }
        response.use {
            val bytes = it.body?.bytes() ?: ByteArray(0)
            if (!it.isSuccessful) {
                throw RenderError.Http(it.code, redact(bytes.decodeToString().take(400), apiKey))
            }
            return Pair(bytes, it.header("Content-Type"))
        }
    }

    private fun fillFor(
        template: String,
        tool: VendorTool,
        target: RenderTarget,
        apiKey: String?,
        jobId: String? = null,
    ) = TemplateFiller.fill(
        template = template,
        prompt = target.prompt,
        seconds = target.seconds,
        shotId = target.id,
        take = target.take,
        apiKey = apiKey,
        jobId = jobId,
    )

    private fun encode(body: Map<String, Any>): String =
        body.entries.joinToString(",", "{", "}") { (k, v) ->
            val value = when (v) {
                is Number -> v.toString()
                is Boolean -> v.toString()
                else -> "\"" + v.toString()
                    .replace("\\", "\\\\").replace("\"", "\\\"")
                    .replace("\n", "\\n").replace("\r", "\\r").replace("\t", "\\t") + "\""
            }
            "\"$k\":$value"
        }

    private fun redact(text: String, apiKey: String?): String {
        if (apiKey == null || apiKey.length < 8) return text
        return text.replace(apiKey, apiKey.take(4) + "…" + apiKey.takeLast(2))
    }

    private fun toAny(element: JsonElement): Any? = when (element) {
        is JsonNull -> null
        is JsonPrimitive ->
            if (element.isString) element.content
            else element.content.toLongOrNull()
                ?: element.content.toDoubleOrNull()
                ?: element.content.toBooleanStrictOrNull()
                ?: element.content
        is JsonObject -> element.mapValues { toAny(it.value) }
        is JsonArray -> element.map { toAny(it) }
    }

    internal companion object {
        /**
         * Test seam. `pollScale` stays out of the public API: an app that set it
         * to zero would poll a vendor as fast as the network allowed.
         */
        internal fun forTesting(
            mediaStore: MediaStore,
            pollScale: Double,
            client: OkHttpClient = defaultClient(),
        ) = RenderClient(mediaStore, client, pollScale)

        private fun defaultClient() = OkHttpClient.Builder()
            .connectTimeout(30, TimeUnit.SECONDS)
            .readTimeout(120, TimeUnit.SECONDS)
            .build()
    }
}
