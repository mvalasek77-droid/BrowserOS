package com.steroidos.cinema.engine

import okio.FileSystem
import okio.Path
import okio.Path.Companion.toPath
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * The media store on okio, so it runs on every target rather than only the JVM.
 * `SYSTEM_TEMPORARY_DIRECTORY` is itself multiplatform, which is what lets this
 * suite be common at all.
 */
class MediaStoreTest {

    private val fs = FileSystem.SYSTEM

    private fun root(name: String = "ccp"): Path {
        val dir = FileSystem.SYSTEM_TEMPORARY_DIRECTORY / "$name-${Random.nextLong()}"
        fs.createDirectories(dir)
        return dir
    }

    @Test
    fun `media is named by shot and take, with unsafe characters stripped`() {
        val store = MediaStore(root())
        assertEquals("S001-0004_2-take3.mp4", store.fileFor("S001-0004#2", 3, "mp4").name)
    }

    @Test
    fun `an empty extension falls back to mp4`() {
        val store = MediaStore(root())
        assertEquals("S001-take1.mp4", store.fileFor("S001", 1, "").name)
    }

    @Test
    fun `the store creates its own root`() {
        val dir = FileSystem.SYSTEM_TEMPORARY_DIRECTORY / "ccp-fresh-${Random.nextLong()}"
        MediaStore(dir)
        assertTrue(fs.exists(dir), "the store must create a root the app has not made yet")
    }

    @Test
    fun `the store reports what it holds and ignores directories`() {
        val dir = root()
        val store = MediaStore(dir)
        store.write(store.fileFor("S001", 1, "mp4"), ByteArray(120))
        store.write(store.fileFor("S002", 1, "mp4"), ByteArray(80))
        fs.createDirectories(dir / "not-a-take")

        val (count, bytes) = store.inventory()
        assertEquals(2, count)
        assertEquals(200L, bytes)
    }

    // ── file URLs ──────────────────────────────────────────────────────────
    //
    // Encoding is a pure function of the path string, so these build paths
    // directly instead of creating directories. That is not only faster: a
    // container running under the POSIX locale cannot create a file whose name
    // is not ASCII at all, so testing the encoder through the filesystem would
    // test the filesystem's charset rather than the encoder.

    /**
     * A space in the path is the realistic case: iOS Application Support sits
     * under a container directory the user can rename. `AVAsset` returns nil for
     * a URL with a raw space in it, so the clip would silently fail to play.
     */
    @Test
    fun `a space in the path is percent-encoded`() {
        val url = MediaStore.fileUrl("/Users/me/My Films/S001-take1.mp4".toPath())
        assertEquals("file:///Users/me/My%20Films/S001-take1.mp4", url)
        assertTrue(!url.contains(" "), "no raw space may survive: $url")
    }

    @Test
    fun `path separators and safe characters survive encoding`() {
        val url = MediaStore.fileUrl("/var/media/S001-0004-take2.mov".toPath())
        assertEquals("file:///var/media/S001-0004-take2.mov", url)
        assertTrue(!url.contains("%2F"), "separators must stay separators: $url")
    }

    @Test
    fun `non-ascii is encoded as utf-8 bytes`() {
        // o-umlaut is U+00F6, which is C3 B6 in UTF-8 — two percent-escapes,
        // not one. Encoding per-character rather than per-byte would produce
        // "%F6" here, which is what a URL loader rejects.
        assertEquals(
            "file:///films/Fj%C3%B6rd/S001-take1.mp4",
            MediaStore.fileUrl("/films/Fj\u00f6rd/S001-take1.mp4".toPath()),
        )
    }

    @Test
    fun `characters that are illegal in a url are escaped`() {
        val url = MediaStore.fileUrl("/films/a#b?c d/S001-take1.mp4".toPath())
        assertEquals("file:///films/a%23b%3Fc%20d/S001-take1.mp4", url)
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
