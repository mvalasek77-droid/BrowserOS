package com.steroidos.cinema

import android.app.Application
import com.steroidos.cinema.ai.AiStudio
import com.steroidos.cinema.platform.SecureKeyStore
import java.io.File

/**
 * The app's one piece of wiring.
 *
 * Hand-rolled rather than a DI framework: there are exactly two things with a
 * lifetime longer than a screen — the key store and the AI studio — and both
 * need nothing more than the application context.
 */
class CinemaApp : Application() {

    val studio: AiStudio by lazy {
        AiStudio(
            vault = SecureKeyStore(this),
            // Generated footage goes in the app's own files directory, which is
            // excluded from backup by the manifest: it is reproducible, often
            // large, and it cost money that should not be spent twice restoring
            // it to a new device.
            mediaRoot = File(filesDir, "renders"),
        )
    }
}
