package com.steroidos.cinema.platform

/**
 * Where API keys live.
 *
 * An interface because the real one is backed by the hardware Keystore and so
 * needs a Context, while the tests need neither — and because the one rule
 * about keys is easier to keep when there is a single, small surface to check:
 * a secret goes in, a *masked* string comes out, and nothing else can read one
 * by accident.
 */
interface KeyVault {
    /** Refs that currently hold a secret, e.g. "runway", "luma". */
    val storedRefs: Set<String>

    fun has(ref: String): Boolean
    fun secret(ref: String): String?
    fun save(ref: String, secret: String)
    fun remove(ref: String)

    /** Enough of a key to recognise it, never enough to use it. */
    fun masked(ref: String): String?
}

/** For tests and for previews. Never used in a shipped build. */
class InMemoryKeyVault(initial: Map<String, String> = emptyMap()) : KeyVault {
    private val values = initial.toMutableMap()

    override val storedRefs: Set<String> get() = values.keys.toSet()
    override fun has(ref: String) = values.containsKey(ref)
    override fun secret(ref: String) = values[ref]
    override fun save(ref: String, secret: String) { values[ref] = secret }
    override fun remove(ref: String) { values.remove(ref) }
    override fun masked(ref: String): String? {
        val secret = values[ref] ?: return null
        if (secret.length < 8) return "••••"
        return secret.take(4) + "…" + secret.takeLast(2)
    }
}
