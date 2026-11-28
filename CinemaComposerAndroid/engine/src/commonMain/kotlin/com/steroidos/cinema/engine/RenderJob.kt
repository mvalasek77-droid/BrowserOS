package com.steroidos.cinema.engine

/**
 * One shot the orchestra actually has to generate.
 *
 * A plan task is a *budgeting* unit — "all the hero coverage", 1,776 seconds of
 * it. No vendor accepts that as one request. A RenderTarget is the execution
 * unit: one shot, one prompt, one clip that comes back.
 */
data class RenderTarget(
    val id: String,
    val seconds: Double,
    val prompt: String,
    val take: Int = 1,
) {
    /**
     * Split a shot the vendor cannot generate in one piece.
     *
     * A ten-second ceiling and a fourteen-second shot means two segments, and
     * the editor conforms them back to back.
     */
    fun segments(maxSeconds: Double?): List<RenderTarget> {
        if (maxSeconds == null || maxSeconds <= 0 || seconds <= maxSeconds) return listOf(this)
        val count = kotlin.math.ceil(seconds / maxSeconds).toInt()
        if (count <= 1) return listOf(this)
        val each = seconds / count
        return (1..count).map {
            copy(id = "$id#$it", seconds = roundHalfUp(each * 100) / 100.0)
        }
    }
}

/**
 * How a vendor reports on work that does not finish inside one request.
 *
 * Every video generator worth calling is asynchronous: the POST returns a job
 * id, you poll until it is done, then fetch the file. A tool with no job
 * protocol is treated as synchronous — correct for text-to-speech APIs that
 * hand back audio bytes in the response.
 */
data class JobProtocol(
    val statusEndpoint: String,
    val statusMethod: String = "GET",
    /** Dot path into the submit response that holds the job id. */
    val jobIdPath: String = "id",
    /** Dot path into the status response that holds the state. */
    val statusPath: String = "status",
    /** Dot path to the finished file, e.g. `output.0` or `assets.video`. */
    val resultUrlPath: String = "output.0",
    val failureMessagePath: String? = null,
    val succeededValues: List<String> =
        listOf("succeeded", "success", "completed", "complete", "done"),
    val failedValues: List<String> = listOf("failed", "error", "cancelled", "canceled"),
    val pollSeconds: Double = 5.0,
    val timeoutSeconds: Double = 900.0,
) {
    fun isSucceeded(state: String) = succeededValues.any { it.equals(state, ignoreCase = true) }
    fun isFailed(state: String) = failedValues.any { it.equals(state, ignoreCase = true) }
}

/**
 * Reads a value out of a decoded JSON tree by dot path.
 *
 * Vendors bury the thing you need at a different depth each time — Runway puts
 * the file at `output.0`, Luma at `assets.video`, Kling at
 * `data.task_result.videos.0.url`. A path in the pack beats a special case in
 * the code for every vendor.
 *
 * Takes already-parsed maps and lists so the engine stays free of any
 * particular JSON library, and can be shared with iOS unchanged.
 */
object JsonPath {

    fun value(path: String, root: Any?): Any? {
        if (path.isEmpty()) return root
        var current: Any? = root
        for (part in path.split('.')) {
            val node = current ?: return null
            val index = part.toIntOrNull()
            current = if (index != null) {
                (node as? List<*>)?.getOrNull(index) ?: return null
            } else {
                (node as? Map<*, *>)?.get(part) ?: return null
            }
        }
        return current
    }

    /**
     * The same lookup coerced to a string — vendors return ids as both strings
     * and numbers, and a status as either a string or a bare boolean.
     */
    fun string(path: String, root: Any?): String? = when (val v = value(path, root)) {
        null -> null
        is String -> v
        is Boolean -> if (v) "true" else "false"
        is Int, is Long -> v.toString()
        is Double -> if (v == kotlin.math.floor(v) && !v.isInfinite()) v.toLong().toString() else v.toString()
        is Number -> v.toString()
        else -> null
    }
}

/** What one finished generation produced. */
data class RenderOutput(
    val targetId: String,
    val remoteUrl: String? = null,
    /** Where the file landed on this device. This is what the timeline points at. */
    val localUrl: String? = null,
    val bytes: Long = 0,
    val simulated: Boolean = false,
)

/** Why a render failed, and whether trying again could help. */
sealed class RenderError(message: String) : Exception(message) {
    class MissingKey(ref: String) : RenderError("Add the $ref API key before running live.")
    class NotCallable(id: String) : RenderError("$id has no endpoint — it can only simulate.")
    class Http(val status: Int, body: String) : RenderError("HTTP $status: $body")
    class Transport(detail: String) : RenderError(detail)
    class BadJobResponse(detail: String) :
        RenderError("The vendor's reply did not match the tool pack: $detail")
    class JobFailed(detail: String) : RenderError("The vendor reported the job failed: $detail")
    class JobTimedOut(seconds: Double) :
        RenderError("Gave up after ${seconds.toInt()}s waiting for the vendor.")
    data object Cancelled : RenderError("Cancelled.")

    val isRetryable: Boolean
        get() = when (this) {
            is Http -> status == 429 || status >= 500
            is Transport, is JobTimedOut -> true
            // A vendor that says "failed" will say it again. Retrying burns
            // money for nothing, which is the one thing this app prevents.
            is MissingKey, is NotCallable, is BadJobResponse, is JobFailed, Cancelled -> false
        }
}

/**
 * Fills the placeholders a tool pack uses. `{{units}}` and `{{prompt}}` resolve
 * to the *shot* when there is one, so a request asks for one clip instead of a
 * whole department's footage.
 */
object TemplateFiller {
    fun fill(
        template: String,
        prompt: String,
        seconds: Double,
        shotId: String,
        take: Int,
        apiKey: String?,
        jobId: String? = null,
    ): String {
        var out = template
            .replace("{{apiKey}}", apiKey ?: "")
            .replace("{{units}}", formatSeconds(seconds))
            .replace("{{seconds}}", formatSeconds(seconds))
            .replace("{{shotId}}", shotId)
            .replace("{{take}}", take.toString())
            .replace("{{prompt}}", prompt)
        if (jobId != null) out = out.replace("{{jobId}}", jobId)
        return out
    }

    private fun formatSeconds(value: Double): String {
        val scaled = roundHalfUp(value * 100).toDouble() / 100
        val whole = scaled.toLong()
        val hundredths = roundHalfUp((scaled - whole) * 100).toInt()
        return "$whole." + hundredths.toString().padStart(2, '0')
    }

    /**
     * Values that parse as numbers are sent as JSON numbers, since vendors
     * reject `"duration_seconds": "5.00"` where they wanted `5`.
     */
    fun typedBody(raw: Map<String, String>): Map<String, Any> = raw.mapValues { (_, v) ->
        if (!v.contains(' ')) v.toDoubleOrNull() ?: v else v
    }
}
