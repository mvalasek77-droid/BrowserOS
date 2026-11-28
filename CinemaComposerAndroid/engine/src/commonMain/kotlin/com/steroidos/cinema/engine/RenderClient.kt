package com.steroidos.cinema.engine

import io.ktor.client.HttpClient
import io.ktor.client.plugins.HttpTimeout
import io.ktor.client.request.header
import io.ktor.client.request.request
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.readRawBytes
import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpMethod
import io.ktor.http.Url
import io.ktor.http.contentType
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
import okio.FileSystem
import okio.Path
import okio.Path.Companion.toPath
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
    val quality: Double = 0.8,
) {
    val canCallLive: Boolean get() = !endpoint.isNullOrEmpty()
    val requiresKey: Boolean get() = !keyRef.isNullOrEmpty()
    fun estimatedCost(seconds: Double): Double = seconds * ratePerSecond
}

/**
 * Where generated footage lands.
 *
 * Built on okio rather than `java.io.File` so the same store works on Android's
 * `filesDir` and on iOS's Application Support directory. Each platform passes
 * its own root; nothing here assumes one.
 */
class MediaStore internal constructor(
    private val root: Path,
    private val fileSystem: FileSystem = FileSystem.SYSTEM,
) {

    /**
     * The constructor the apps use. Both platforms have a directory path to
     * hand — Android's `filesDir`, iOS's Application Support — and neither can
     * build an okio Path conveniently, Swift least of all.
     *
     * The Path constructor is internal deliberately. okio is an implementation
     * detail, and anything in the public API would have to be exported into the
     * iOS framework's headers, putting a filesystem library in front of Swift
     * for no gain.
     */
    constructor(rootPath: String) : this(rootPath.toPath(), FileSystem.SYSTEM)

    init { fileSystem.createDirectories(root) }

    internal fun fileFor(shotId: String, take: Int, extension: String): Path {
        val safe = shotId.replace(Regex("[/\\\\:*?\"<>|# ]"), "_")
        val ext = extension.ifEmpty { "mp4" }
        return root / "$safe-take$take.$ext"
    }

    internal fun write(path: Path, bytes: ByteArray) {
        fileSystem.write(path) { write(bytes) }
    }

    fun inventory(): Pair<Int, Long> {
        val files = fileSystem.listOrNull(root).orEmpty()
            .filter { fileSystem.metadataOrNull(it)?.isRegularFile == true }
        return Pair(files.size, files.sumOf { fileSystem.metadataOrNull(it)?.size ?: 0L })
    }

    internal companion object {
        /** Best guess at a file extension from the URL or the content type. */
        internal fun extensionFor(url: String?, contentType: String?): String {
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
         * A `file://` URL for the timeline to point at, percent-encoded, because
         * `AVAsset` on iOS and `MediaItem` on Android both take a URL and both
         * choke on a raw space in one.
         */
        internal fun fileUrl(path: Path): String {
            val encoded = buildString {
                for (byte in path.toString().encodeToByteArray()) {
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

/** The platform's HTTP client: OkHttp on JVM and Android, NSURLSession on iOS. */
internal fun defaultHttpClient(): HttpClient = HttpClient {
    // Statuses are read rather than thrown on, because a 4xx body often carries
    // the vendor's own explanation and that is what belongs in the error.
    expectSuccess = false
    install(HttpTimeout) {
        connectTimeoutMillis = 30_000
        requestTimeoutMillis = 120_000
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
 *
 * Shared code: Ktor supplies HTTP and okio the filesystem, so iOS and Android
 * run this same state machine rather than two that drift apart.
 */
class RenderClient private constructor(
    private val mediaStore: MediaStore,
    private val http: HttpClient,
    /** Scales every poll interval. Tests set it small; the app leaves it at 1. */
    private val pollScale: Double,
) {

    /** The constructor the apps use. */
    constructor(mediaStore: MediaStore) : this(mediaStore, defaultHttpClient(), 1.0)

    internal companion object {
        /**
         * Test seam. Both parameters are kept out of the public API on purpose:
         * the Ktor engine because exporting it would put an HTTP library in the
         * iOS framework's headers, and pollScale because an app that set it to
         * zero would poll a vendor as fast as the network allowed.
         */
        internal fun forTesting(
            mediaStore: MediaStore,
            pollScale: Double,
            http: HttpClient = defaultHttpClient(),
        ) = RenderClient(mediaStore, http, pollScale)
    }

    private val json = Json { ignoreUnknownKeys = true }

    // CancellationException is listed alongside RenderError because this is a
    // suspend function: Swift sees it as `async throws`, and cancelling that
    // task raises the Kotlin cancellation through the same bridge.
    @Throws(RenderError::class, CancellationException::class)
    suspend fun render(
        tool: VendorTool,
        target: RenderTarget,
        apiKey: String?,
    ): RenderOutput {
        if (!tool.canCallLive) throw RenderError.NotCallable(tool.id)
        if (tool.requiresKey && apiKey.isNullOrEmpty()) {
            throw RenderError.MissingKey(tool.keyRef ?: tool.vendor)
        }

        val headers = tool.headers.mapValues { fillFor(it.value, tool, target, apiKey) }
        val submitted = submit(tool, target, apiKey, headers)

        val job = tool.jobProtocol ?: return storeInline(submitted, target)

        val jobId = JsonPath.string(job.jobIdPath, submitted.tree)
            ?.takeIf { it.isNotEmpty() }
            ?: throw RenderError.BadJobResponse("no job id at \"${job.jobIdPath}\"")

        val resultUrl = poll(job, jobId, tool, target, apiKey, headers)
        return download(resultUrl, tool, target, headers)
    }

    // ── submit ─────────────────────────────────────────────────────────────

    private class Reply(val bytes: ByteArray, val contentType: String?, val tree: Any?)

    private suspend fun submit(
        tool: VendorTool,
        target: RenderTarget,
        apiKey: String?,
        headers: Map<String, String>,
    ): Reply {
        val url = fillFor(tool.endpoint!!, tool, target, apiKey)
        val method = HttpMethod.parse(tool.method.uppercase())

        val body = if (method != HttpMethod.Get) {
            val raw = (if (tool.body.isEmpty()) {
                mapOf("prompt" to "{{prompt}}", "duration_seconds" to "{{units}}")
            } else tool.body).mapValues { fillFor(it.value, tool, target, apiKey) }
            encode(TemplateFiller.typedBody(raw))
        } else null

        return execute(url, method, headers, body, apiKey)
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
        // clock. That keeps the number of polls before giving up identical
        // whatever `pollScale` is, so a test can run the real state machine
        // fast instead of racing real milliseconds, and it needs no clock —
        // `System.currentTimeMillis` has no common-code equivalent anyway.
        val attempts = max(1, ceil(job.timeoutSeconds / max(job.pollSeconds, 0.001)).toInt())
        val intervalMs = (job.pollSeconds * pollScale * 1000).toLong().coerceAtLeast(1)

        repeat(attempts) {
            delay(intervalMs)

            val url = fillFor(job.statusEndpoint, tool, target, apiKey, jobId)
            val reply = execute(url, HttpMethod.parse(job.statusMethod.uppercase()), headers, null, apiKey)
            val tree = reply.tree ?: throw RenderError.BadJobResponse("status reply was not JSON")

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

    private suspend fun download(
        url: String,
        tool: VendorTool,
        target: RenderTarget,
        headers: Map<String, String>,
    ): RenderOutput {
        // Result URLs are usually pre-signed and reject an auth header, so only
        // send one when the vendor serves the file from its own API host.
        val sameHost = runCatching {
            Url(url).host == tool.endpoint?.let { Url(it).host }
        }.getOrDefault(false)

        val reply = execute(url, HttpMethod.Get, if (sameHost) headers else emptyMap(), null, null)

        val extension = MediaStore.extensionFor(url, reply.contentType)
        val destination = mediaStore.fileFor(target.id, target.take, extension)
        withContext(Dispatchers.Default) { mediaStore.write(destination, reply.bytes) }

        return RenderOutput(
            targetId = target.id,
            remoteUrl = url,
            localUrl = MediaStore.fileUrl(destination),
            bytes = reply.bytes.size.toLong(),
            simulated = false,
        )
    }

    /** A synchronous vendor handed the bytes back directly. */
    private suspend fun storeInline(reply: Reply, target: RenderTarget): RenderOutput {
        // A JSON reply from a synchronous tool is an answer, not media — a
        // script pass or a QC verdict. Only keep something that is a file.
        val looksLikeMedia = reply.contentType?.contains("json", ignoreCase = true) != true
        var local: String? = null
        if (looksLikeMedia && reply.bytes.isNotEmpty()) {
            val extension = MediaStore.extensionFor(null, reply.contentType)
            val destination = mediaStore.fileFor(target.id, target.take, extension)
            withContext(Dispatchers.Default) { mediaStore.write(destination, reply.bytes) }
            local = MediaStore.fileUrl(destination)
        }
        return RenderOutput(
            targetId = target.id,
            localUrl = local,
            bytes = reply.bytes.size.toLong(),
            simulated = false,
        )
    }

    // ── plumbing ───────────────────────────────────────────────────────────

    private suspend fun execute(
        url: String,
        method: HttpMethod,
        headers: Map<String, String>,
        body: String?,
        apiKey: String?,
    ): Reply {
        val response: HttpResponse = try {
            http.request(url) {
                this.method = method
                headers.forEach { (k, v) -> header(k, v) }
                if (body != null) {
                    contentType(ContentType.Application.Json)
                    setBody(body)
                }
            }
        } catch (cancelled: CancellationException) {
            // Never swallowed into Transport: a cancelled render must stay
            // cancelled, or the conductor reads it as a failed shot and retries
            // one the user just stopped paying for.
            throw cancelled
        } catch (failure: Throwable) {
            throw RenderError.Transport(redact(failure.message ?: "transport failed", apiKey))
        }

        val bytes = response.readRawBytes()
        if (response.status.value !in 200..299) {
            throw RenderError.Http(
                response.status.value,
                redact(bytes.decodeToString().take(400), apiKey),
            )
        }
        val contentType = response.headers[HttpHeaders.ContentType]
        val tree = runCatching { toAny(json.parseToJsonElement(bytes.decodeToString())) }.getOrNull()
        return Reply(bytes, contentType, tree)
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
}
