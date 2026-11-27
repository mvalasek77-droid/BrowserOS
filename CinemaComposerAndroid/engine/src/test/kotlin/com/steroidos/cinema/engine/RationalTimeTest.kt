package com.steroidos.cinema.engine

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * Ported from the iOS suite. These are the properties that make the timeline
 * frame-accurate; if any of them breaks on Android the two platforms would cut
 * differently from the same project, which is worse than either being wrong
 * alone.
 */
class RationalTimeTest {

    private val rate = FrameRate.FPS_24

    @Test
    fun `exact where double drifts`() {
        // A thousand thirtieths must land exactly on 100/3 seconds.
        var total = RationalTime.ZERO
        repeat(1000) { total += RationalTime.of(1, 30) }
        assertEquals(RationalTime.of(100, 3), total)
        assertEquals(100L, total.numerator)
        assertEquals(3L, total.denominator)
    }

    @Test
    fun `reduces to lowest terms`() {
        val value = RationalTime.of(1000, 24000)
        assertEquals(1L, value.numerator)
        assertEquals(24L, value.denominator)
    }

    @Test
    fun `fcpxml value matches final cut's form`() {
        assertEquals("1001/30000s", RationalTime.of(1001, 30000).fcpxmlValue)
        assertEquals("0s", RationalTime.ZERO.fcpxmlValue)
        assertEquals("5s", RationalTime.of(5, 1).fcpxmlValue)
    }

    @Test
    fun `negative denominator normalises`() {
        val value = RationalTime.of(3, -4)
        assertTrue(value.isNegative)
        assertEquals(4L, value.denominator)
        assertEquals(-0.75, value.seconds, 1e-12)
    }

    // ── the bug that would be hardest to see ───────────────────────────────

    /**
     * Denominators large enough that a naive cross-multiply overflows and the
     * comparison comes back *inverted*. Clips would sort backwards and
     * hit-testing would pick the wrong clip.
     */
    @Test
    fun `comparison survives denominators that overflow a cross multiply`() {
        val a = RationalTime.of(10_000_000_000L, 999_999_937L)
        val b = RationalTime.of(10_000_000_001L, 999_999_893L)

        // Confirm the naive product really would overflow, so this test cannot
        // silently stop exercising that path.
        val naive = 10_000_000_000L * 999_999_893L
        assertTrue(naive / 999_999_893L != 10_000_000_000L, "no longer exercises overflow")

        assertTrue(a < b)
        assertFalse(b < a)
        assertTrue(a.seconds < b.seconds)
    }

    @Test
    fun `arithmetic never wraps into nonsense`() {
        var total = RationalTime.ZERO
        for (d in listOf(7, 11, 13, 17, 19, 23, 29, 31, 37, 41)) {
            total += RationalTime.of(1, d.toLong())
        }
        assertFalse(total.isNegative)
        assertEquals(0.5838, total.seconds, 0.001)
    }

    @Test
    fun `limiting denominator stays close to the original`() {
        val precise = RationalTime.of(1_234_567, 7_654_321)
        val limited = precise.limitingDenominator(1000)
        assertTrue(limited.denominator <= 1000)
        assertEquals(precise.seconds, limited.seconds, 0.001)
    }

    @Test
    fun `negating the extreme value does not trap`() {
        val extreme = RationalTime.of(Long.MIN_VALUE, 1)
        assertEquals(RationalTime.ZERO, -extreme)
        assertFalse(extreme.magnitude.isNegative)
    }

    @Test
    fun `zero frame duration cannot reach a divide`() {
        val bad = FrameRate(RationalTime.ZERO)
        assertFalse(bad.frameDuration.isZero)
        assertTrue(bad.nominalRate > 0)
    }

    // ── frames and timecode ────────────────────────────────────────────────

    @Test
    fun `every snap lands on a frame boundary`() {
        val messy = RationalTime.ofSeconds(1.0 / 7.0, rate)
        assertEquals(messy, rate.frameDuration * messy.frameCount(rate))
    }

    @Test
    fun `timecode is non drop at twenty four`() {
        assertEquals("01:00:00:00", RationalTime.of(3600, 1).timecode(FrameRate.FPS_24))
    }

    /** At 29.97 the first dropped numbers are 00:00:59;29 → 00:01:00;02. */
    @Test
    fun `drop frame timecode skips numbers not pictures`() {
        val df = FrameRate.FPS_29_97
        val atFrame1800 = df.frameDuration * 1800L
        assertEquals("00:01:00;02", atFrame1800.timecode(df))
    }

    @Test
    fun `timecode round trips`() {
        val original = RationalTime.ofSeconds(3725.5, FrameRate.FPS_24)
        val text = original.timecode(FrameRate.FPS_24)
        val parsed = RationalTime.fromTimecode(text, FrameRate.FPS_24)
        assertNotNull(parsed)
        assertEquals(text, parsed.timecode(FrameRate.FPS_24))
    }

    @Test
    fun `nearest rate lands on the exact rational`() {
        assertEquals(RationalTime.of(1001, 24000), FrameRate.nearest(23.976).frameDuration)
        assertEquals(RationalTime.of(1001, 30000), FrameRate.nearest(29.97).frameDuration)
        assertEquals(RationalTime.of(1, 24), FrameRate.nearest(24.0).frameDuration)
        // Nonsense input must not produce a divide-by-zero rate.
        assertEquals(RationalTime.of(1, 24), FrameRate.nearest(0.0).frameDuration)
    }

    @Test
    fun `retiming divides exactly`() {
        val source = RationalTime.of(4, 1)
        val halfSpeed = RationalTime.of(1, 2)
        assertEquals(RationalTime.of(8, 1), source / halfSpeed)
        assertEquals(RationalTime.of(2, 1), source / RationalTime.of(2, 1))
    }

    @Test
    fun `ordering and clamping behave`() {
        val a = RationalTime.of(1, 4)
        val b = RationalTime.of(1, 3)
        assertEquals(b, RationalTime.max(a, b))
        assertEquals(a, RationalTime.min(a, b))
        assertEquals(b, RationalTime.of(5, 1).coerceIn(a, b))
        assertEquals(a, RationalTime.ZERO.coerceIn(a, b))
    }
}
