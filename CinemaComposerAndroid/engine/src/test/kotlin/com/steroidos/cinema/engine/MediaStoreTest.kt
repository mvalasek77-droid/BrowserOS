package com.steroidos.cinema.engine

import java.io.File
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** Naming, inventory and the `file://` URLs the timeline and ExoPlayer consume. */
class MediaStoreTest {

    private fun root(): File = Files.createTempDirectory("ccp-media").toFile()

    @Test
    fun `media is named by shot and take, with unsafe characters stripped`() {
        assertEquals("S001-0004_2-take3.mp4", MediaStore(root()).fileFor("S001-0004#2", 3, "mp4").name)
    }

    @Test
    fun `an empty extension falls back to mp4`() {
        assertEquals("S001-take1.mp4", MediaStore(root()).fileFor("S001", 1, "").name)
    }

    @Test
    fun `the store creates its own root`() {
        val dir = File(root(), "nested/renders")
        MediaStore(dir)
        assertTrue(dir.isDirectory, "the store must create a root the app has not made yet")
    }

    @Test
    fun `the store reports what it holds and ignores directories`() {
        val dir = root()
        val store = MediaStore(dir)
        store.fileFor("S001", 1, "mp4").writeBytes(ByteArray(120))
        store.fileFor("S002", 1, "mp4").writeBytes(ByteArray(80))
        File(dir, "not-a-take").mkdirs()

        val (count, bytes) = store.inventory()
        assertEquals(2, count)
        assertEquals(200L, bytes)
    }

    // ── file URLs ──────────────────────────────────────────────────────────
    //
    // Encoding is a pure function of the path, so these build paths directly
    // rather than creating files. That is not only faster: a container running
    // under the POSIX locale cannot create a file whose name is not ASCII at
    // all, so going through the filesystem would test the filesystem's charset
    // rather than the encoder.

    /**
     * `MediaItem.fromUri` fails at prepare time, not parse time, on a raw space
     * — which surfaces as a clip that silently refuses to play rather than as
     * an error anyone can trace. External storage paths routinely contain one.
     */
    @Test
    fun `a space in the path is percent-encoded`() {
        val url = MediaStore.fileUrl(File("/storage/emulated/0/My Films/S001-take1.mp4"))
        assertEquals("file:///storage/emulated/0/My%20Films/S001-take1.mp4", url)
        assertTrue(!url.contains(" "), "no raw space may survive: $url")
    }

    /** Authority form, with three slashes — not `File.toURI()`'s `file:/path`. */
    @Test
    fun `the url is in authority form and keeps its separators`() {
        val url = MediaStore.fileUrl(File("/data/user/0/com.steroidos.cinema/files/S001-0004-take2.mov"))
        assertTrue(url.startsWith("file:///data/"), url)
        assertTrue(!url.contains("%2F"), "separators must stay separators: $url")
    }

    @Test
    fun `non-ascii is encoded as utf-8 bytes`() {
        // o-umlaut is U+00F6, which is C3 B6 in UTF-8 — two percent-escapes,
        // not one. Encoding per character rather than per byte would produce
        // "%F6" here, which is what a URL loader rejects.
        assertEquals(
            "file:///films/Fj%C3%B6rd/S001-take1.mp4",
            MediaStore.fileUrl(File("/films/Fjörd/S001-take1.mp4")),
        )
    }

    @Test
    fun `characters that are illegal in a url are escaped`() {
        assertEquals(
            "file:///films/a%23b%3Fc%20d/S001-take1.mp4",
            MediaStore.fileUrl(File("/films/a#b?c d/S001-take1.mp4")),
        )
    }

    // ── extensions ─────────────────────────────────────────────────────────

    @Test
    fun `the extension comes from the url when it has a usable one`() {
        assertEquals("mov", MediaStore.extensionFor("https://cdn.x/a/b.mov", "video/mp4"))
        assertEquals("mp4", MediaStore.extensionFor("https://cdn.x/a/b.mp4?sig=abc", null))
    }

    @Test
    fun `a url with no extension falls back to the content type`() {
        assertEquals("mp4", MediaStore.extensionFor("https://cdn.x/download", "video/mp4"))
        assertEquals("mov", MediaStore.extensionFor(null, "video/quicktime"))
        assertEquals("mp3", MediaStore.extensionFor(null, "audio/mpeg"))
        assertEquals("wav", MediaStore.extensionFor(null, "audio/wav"))
        assertEquals("jpg", MediaStore.extensionFor(null, "image/jpeg"))
        assertEquals("mp4", MediaStore.extensionFor(null, "application/octet-stream"))
        assertEquals("mp4", MediaStore.extensionFor(null, null))
    }
}
