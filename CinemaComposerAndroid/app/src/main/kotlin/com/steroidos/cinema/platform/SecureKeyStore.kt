package com.steroidos.cinema.platform

import android.content.Context
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey

/**
 * API keys at rest — the Android counterpart of the iOS Keychain.
 *
 * Keys are held in EncryptedSharedPreferences under a key that lives in the
 * hardware-backed Android Keystore, so the values are not readable from a
 * backup or from another app's process. Nothing here is ever written into the
 * project file or an export, which is what keeps "Data Not Collected" true.
 */
class SecureKeyStore(context: Context) : KeyVault {

    private val prefs = EncryptedSharedPreferences.create(
        context,
        FILE_NAME,
        MasterKey.Builder(context)
            .setKeyScheme(MasterKey.KeyScheme.AES256_GCM)
            .build(),
        EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
        EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM,
    )

    /** Key refs that currently hold a secret, e.g. "runway", "luma". */
    override val storedRefs: Set<String> get() = prefs.all.keys

    override fun has(ref: String): Boolean = prefs.contains(ref)

    override fun secret(ref: String): String? = prefs.getString(ref, null)

    override fun save(ref: String, secret: String) {
        prefs.edit().putString(ref, secret).apply()
    }

    override fun remove(ref: String) {
        prefs.edit().remove(ref).apply()
    }

    /**
     * Enough of a key to recognise it, never enough to use it. The same masking
     * the iOS app applies before a key can reach a log or an error message.
     */
    override fun masked(ref: String): String? {
        val secret = secret(ref) ?: return null
        if (secret.length < 8) return "••••"
        return secret.take(4) + "…" + secret.takeLast(2)
    }

    private companion object {
        const val FILE_NAME = "ccp_vendor_keys"
    }
}
