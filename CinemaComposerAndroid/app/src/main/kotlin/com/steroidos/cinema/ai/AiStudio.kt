package com.steroidos.cinema.ai

import com.steroidos.cinema.engine.Conductor
import com.steroidos.cinema.engine.Estimate
import com.steroidos.cinema.engine.MediaStore
import com.steroidos.cinema.engine.RenderClient
import com.steroidos.cinema.engine.RenderRequest
import com.steroidos.cinema.engine.RunReport
import com.steroidos.cinema.engine.ToolPack
import com.steroidos.cinema.engine.ToolRegistry
import com.steroidos.cinema.engine.VendorTool
import com.steroidos.cinema.platform.KeyVault
import java.io.File

/**
 * The AI side of the app in one place: which generators are installed, which of
 * them have a key, what a run would cost, and how to run it.
 *
 * Deliberately not a ViewModel and deliberately free of Android types beyond
 * the file it is handed, so the whole generation path can be tested on the JVM.
 */
class AiStudio(
    private val vault: KeyVault,
    mediaRoot: File,
    initialRegistry: ToolRegistry? = null,
) {

    val mediaStore = MediaStore(mediaRoot)
    private val client = RenderClient(mediaStore)

    var registry: ToolRegistry = initialRegistry ?: installBundled()
        private set

    /** Problems found while installing packs, for the UI to show once. */
    var packProblems: List<String> = emptyList()
        private set

    val conductor: Conductor get() = Conductor(client, registry)

    private fun installBundled(): ToolRegistry {
        var registry = ToolRegistry()
        val problems = mutableListOf<String>()
        for (pack in ToolPack.builtIn()) {
            val (next, rejected) = registry.installing(pack)
            registry = next
            problems += rejected
        }
        packProblems = problems
        return registry
    }

    /** Import a pack the user supplied. Returns what it refused, if anything. */
    fun install(text: String): Result<List<String>> =
        ToolPack.parse(text).map { pack ->
            val (next, rejected) = registry.installing(pack)
            registry = next
            rejected
        }

    fun remove(toolId: String) { registry = registry.removing(toolId) }

    // ── keys ───────────────────────────────────────────────────────────────

    val availableKeys: Set<String> get() = vault.storedRefs

    /** Every key the rack can use, and whether it is present. */
    fun keyStatus(): List<KeyStatus> = registry.keyRefs.map { ref ->
        KeyStatus(ref = ref, masked = vault.masked(ref), usedBy =
            registry.tools.filter { it.keyRef == ref }.map { it.name })
    }

    fun saveKey(ref: String, secret: String) {
        val trimmed = secret.trim()
        if (trimmed.isEmpty()) vault.remove(ref) else vault.save(ref, trimmed)
    }

    fun removeKey(ref: String) = vault.remove(ref)

    // ── choosing a generator ───────────────────────────────────────────────

    /** Generators that could render picture, best first, key present. */
    fun videoCandidates(): List<VendorTool> =
        registry.candidates("video.t2v", availableKeys = availableKeys)

    /** Everything installed that could render picture, key or not. */
    fun allVideoTools(): List<VendorTool> =
        registry.tools.filter { it.supports("video.t2v") }
            .sortedWith(compareByDescending<VendorTool> { it.quality }.thenBy { it.ratePerSecond })

    // ── running ────────────────────────────────────────────────────────────

    fun estimate(requests: List<RenderRequest>): Estimate = conductor.estimate(requests)

    fun missingKeys(requests: List<RenderRequest>): List<String> =
        conductor.missingKeys(requests, availableKeys)

    /**
     * The conductor is created per run so it carries the registry as it stands,
     * and its progress flow belongs to that run rather than to the app.
     */
    fun newRun(): Conductor = Conductor(client, registry)

    suspend fun run(
        conductor: Conductor,
        requests: List<RenderRequest>,
        budgetCap: Double,
        dryRun: Boolean,
    ): RunReport = conductor.run(
        requests = requests,
        secretFor = { ref -> vault.secret(ref) },
        budgetCap = budgetCap,
        dryRun = dryRun,
    )
}

data class KeyStatus(
    val ref: String,
    val masked: String?,
    val usedBy: List<String>,
) {
    val isPresent: Boolean get() = masked != null
}
