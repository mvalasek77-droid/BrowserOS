package com.steroidos.cinema.engine

import kotlin.math.roundToLong

/**
 * `java.lang.Math.round` for Kotlin common code.
 *
 * This engine has to compile for the JVM *and* for Kotlin/Native so the iOS app
 * can link the same timeline code, which rules out `java.lang.Math`. Kotlin's
 * own `roundToLong` is almost a drop-in but throws on NaN, where `Math.round`
 * returns 0 — and NaN does reach here: a zero frame duration makes
 * `seconds / frameDuration.seconds` an honest 0.0/0.0. The guards downstream
 * were written against the returns-0 behaviour, so it is kept deliberately.
 *
 * Ties round towards positive infinity, and infinities saturate, both matching
 * `Math.round`.
 */
internal fun roundHalfUp(value: Double): Long =
    if (value.isNaN()) 0L else value.roundToLong()

/**
 * Exact rational time, the way Final Cut Pro stores it.
 *
 * A timeline built on `Double` drifts: 1/30 of a second is not representable in
 * binary floating point, so a few thousand edits accumulate error and clips
 * stop landing on frame boundaries. FCPXML is itself written as rationals
 * (`1001/30000s`), so storing them exactly is both more correct and a lossless
 * round-trip. Every value is kept in lowest terms with a positive denominator,
 * which makes equality and hashing behave the way an editor expects.
 *
 * Every operation here is overflow-hardened. Mixing timebases grows
 * denominators fast — a 1001/30000 sequence retimed to 37% and trimmed lands on
 * denominators in the millions — and a naive cross-multiply in [compareTo]
 * would overflow and silently *invert* the comparison, which in an editor means
 * clips sorting backwards and hit-testing picking the wrong one. Instead every
 * product is checked, and on overflow the value falls back to its best rational
 * approximation within a bounded denominator.
 *
 * The overflow checks are written by hand rather than with `Math.multiplyExact`
 * so this file stays valid Kotlin common code if the engine becomes
 * multiplatform and iOS consumes it directly.
 */
class RationalTime private constructor(
    val numerator: Long,
    val denominator: Long,
) : Comparable<RationalTime> {

    companion object {
        val ZERO = of(0, 1)

        /**
         * Denominators are folded back below this whenever an exact result would
         * overflow. A nanosecond-scale bound is far finer than any frame rate,
         * so the approximation is never visible at the frame grid.
         */
        const val SAFE_DENOMINATOR_LIMIT = 1_000_000_000L

        fun of(numerator: Long, denominator: Long): RationalTime {
            require(denominator != 0L) { "RationalTime denominator must be non-zero" }
            var n = numerator
            var d = denominator
            if (d < 0) {
                // Long.MIN_VALUE has no positive counterpart; nudge into range.
                if (n == Long.MIN_VALUE) n += 1
                if (d == Long.MIN_VALUE) d += 1
                n = -n
                d = -d
            }
            val g = gcd(n, d)
            return RationalTime(n / g, d / g)
        }

        /** Nearest exact frame to a wall-clock value. */
        fun ofSeconds(seconds: Double, rate: FrameRate): RationalTime {
            if (!seconds.isFinite()) return ZERO
            val frames = roundHalfUp(seconds / rate.frameDuration.seconds).toDouble()
            if (!frames.isFinite() || kotlin.math.abs(frames) >= 9.0e18) return ZERO
            return rate.frameDuration * frames.toLong()
        }

        /** Best rational approximation of a real value with a bounded denominator. */
        fun approximating(value: Double, maxDenominator: Long = 1_000_000L): RationalTime {
            if (!value.isFinite() || kotlin.math.abs(value) >= 9.0e18) return ZERO
            val whole = if (value < 0) kotlin.math.ceil(value) else kotlin.math.floor(value)
            val fraction = value - whole
            if (fraction == 0.0) return of(whole.toLong(), 1)

            // Stern-Brocot search for the closest fraction within the bound.
            var lowerN = 0L; var lowerD = 1L
            var upperN = 1L; var upperD = 1L
            val target = kotlin.math.abs(fraction)
            var bestN = 0L; var bestD = 1L
            var bestError = target
            repeat(64) {
                val midN = lowerN + upperN
                val midD = lowerD + upperD
                if (midD > maxDenominator) return@repeat
                val midValue = midN.toDouble() / midD.toDouble()
                val error = kotlin.math.abs(midValue - target)
                if (error < bestError) { bestError = error; bestN = midN; bestD = midD }
                when {
                    midValue < target -> { lowerN = midN; lowerD = midD }
                    midValue > target -> { upperN = midN; upperD = midD }
                }
            }
            val signed = of(if (fraction < 0) -bestN else bestN, bestD)
            return of(whole.toLong(), 1) + signed
        }

        private fun gcd(a: Long, b: Long): Long {
            var x = if (a == Long.MIN_VALUE) Long.MAX_VALUE else if (a < 0) -a else a
            var y = if (b == Long.MIN_VALUE) Long.MAX_VALUE else if (b < 0) -b else b
            while (y != 0L) { val t = y; y = x % y; x = t }
            return if (x == 0L) 1L else x
        }

        /** Product, or null when it would overflow. */
        private fun mul(a: Long, b: Long): Long? {
            if (a == 0L || b == 0L) return 0L
            if (a == Long.MIN_VALUE && b == -1L) return null
            if (b == Long.MIN_VALUE && a == -1L) return null
            val r = a * b
            return if (r / b != a) null else r
        }

        /** Sum, or null when it would overflow. */
        private fun add(a: Long, b: Long): Long? {
            val r = a + b
            return if ((a xor r) and (b xor r) < 0) null else r
        }

        private fun combine(lhs: RationalTime, rhs: RationalTime, subtracting: Boolean): RationalTime {
            if (lhs.denominator == rhs.denominator) {
                val other = if (subtracting) negateOrNull(rhs.numerator) else rhs.numerator
                if (other != null) {
                    val sum = add(lhs.numerator, other)
                    if (sum != null) return of(sum, lhs.denominator)
                }
            }

            // Reduce the denominators against each other before scaling, which
            // keeps the intermediate product as small as the timebases allow.
            val g = gcd(lhs.denominator, rhs.denominator)
            val leftScale = rhs.denominator / g
            val rightScale = lhs.denominator / g

            val leftNum = mul(lhs.numerator, leftScale)
            val rightNum = mul(rhs.numerator, rightScale)
            val common = mul(lhs.denominator, leftScale)

            if (leftNum != null && rightNum != null && common != null) {
                val other = if (subtracting) negateOrNull(rightNum) else rightNum
                if (other != null) {
                    val sum = add(leftNum, other)
                    if (sum != null) return of(sum, common)
                }
            }

            // Exact arithmetic would overflow: settle for the closest bounded
            // value rather than wrapping into nonsense.
            val approximate = if (subtracting) lhs.seconds - rhs.seconds else lhs.seconds + rhs.seconds
            return approximating(approximate)
        }

        private fun negateOrNull(value: Long): Long? = if (value == Long.MIN_VALUE) null else -value

        fun max(a: RationalTime, b: RationalTime): RationalTime = if (a < b) b else a
        fun min(a: RationalTime, b: RationalTime): RationalTime = if (a < b) a else b

        /** Parse `01:00:00:00` or `01:00:00;12` back into exact time. */
        fun fromTimecode(timecode: String, rate: FrameRate): RationalTime? {
            val parts = timecode.replace(';', ':').split(':')
            if (parts.size != 4) return null
            val hours = parts[0].toLongOrNull() ?: return null
            val minutes = parts[1].toLongOrNull() ?: return null
            val seconds = parts[2].toLongOrNull() ?: return null
            val frames = parts[3].toLongOrNull() ?: return null
            if (minutes >= 60 || seconds >= 60) return null

            val nominal = kotlin.math.max(1L, rate.nominalRate)
            var frameNumber = ((hours * 60 + minutes) * 60 + seconds) * nominal + frames
            if (rate.isDropFrame) {
                val dropped = roundHalfUp(nominal.toDouble() * 0.066666)
                val totalMinutes = hours * 60 + minutes
                frameNumber -= dropped * (totalMinutes - totalMinutes / 10)
            }
            return rate.frameDuration * frameNumber
        }
    }

    // MARK: - Reading

    val seconds: Double get() = numerator.toDouble() / denominator.toDouble()
    val isZero: Boolean get() = numerator == 0L
    val isNegative: Boolean get() = numerator < 0L
    val magnitude: RationalTime get() = if (isNegative) -this else this

    /** The form FCPXML expects: `"1001/30000s"`, or `"0s"` for zero. */
    val fcpxmlValue: String
        get() = when {
            numerator == 0L -> "0s"
            denominator == 1L -> "${numerator}s"
            else -> "$numerator/${denominator}s"
        }

    override fun toString(): String = fcpxmlValue

    /**
     * Fold an unwieldy denominator back to a bounded one, choosing the closest
     * representable value. Exact when the denominator is already in range.
     */
    fun limitingDenominator(maxDenominator: Long): RationalTime {
        if (denominator <= maxDenominator || maxDenominator <= 0) return this

        val negative = numerator < 0
        var n = if (negative) -numerator else numerator
        var d = denominator

        var previousN = 0L; var previousD = 1L
        var currentN = 1L; var currentD = 0L

        while (d != 0L) {
            val quotient = n / d
            val remainder = n % d

            val scaledD = mul(quotient, currentD) ?: break
            val nextD = add(scaledD, previousD) ?: break
            if (nextD > maxDenominator) break
            val scaledN = mul(quotient, currentN) ?: break
            val nextN = add(scaledN, previousN) ?: break

            previousN = currentN; previousD = currentD
            currentN = nextN; currentD = nextD
            n = d; d = remainder
        }

        if (currentD <= 0) return of(if (negative) -1 else 1, 1)
        return of(if (negative) -currentN else currentN, currentD)
    }

    private val bounded: RationalTime get() = limitingDenominator(SAFE_DENOMINATOR_LIMIT)

    // MARK: - Arithmetic

    operator fun plus(other: RationalTime): RationalTime = combine(this, other, false)
    operator fun minus(other: RationalTime): RationalTime = combine(this, other, true)

    operator fun unaryMinus(): RationalTime =
        if (numerator == Long.MIN_VALUE) ZERO else of(-numerator, denominator)

    operator fun times(scalar: Long): RationalTime {
        val product = mul(numerator, scalar) ?: return approximating(seconds * scalar.toDouble())
        return of(product, denominator)
    }

    operator fun times(other: RationalTime): RationalTime {
        // Cross-reduce both diagonals first — (a/b)·(c/d) with gcd(a,d) and
        // gcd(c,b) removed is far less likely to overflow.
        val leftDiagonal = gcd(numerator, other.denominator)
        val rightDiagonal = gcd(other.numerator, denominator)
        val a = numerator / leftDiagonal
        val d = other.denominator / leftDiagonal
        val c = other.numerator / rightDiagonal
        val b = denominator / rightDiagonal

        val n = mul(a, c)
        val den = mul(b, d)
        if (n != null && den != null && den != 0L) return of(n, den)
        return approximating(seconds * other.seconds)
    }

    /** Division by a rate — the operation retiming is built on. */
    operator fun div(other: RationalTime): RationalTime {
        if (other.numerator == 0L) return ZERO
        return this * of(other.denominator, other.numerator)
    }

    override fun compareTo(other: RationalTime): Int {
        if (denominator == other.denominator) return numerator.compareTo(other.numerator)
        // Signs settle it without any multiplication at all.
        if (numerator <= 0 && other.numerator > 0) return -1
        if (numerator >= 0 && other.numerator < 0) return 1

        val g = gcd(denominator, other.denominator)
        val left = mul(numerator, other.denominator / g)
        val right = mul(other.numerator, denominator / g)
        if (left != null && right != null) return left.compareTo(right)

        // Vanishingly rare, and a wrong answer here would invert an ordering —
        // so fall back to floating point rather than to a wrapped product.
        return seconds.compareTo(other.seconds)
    }

    fun coerceIn(lower: RationalTime, upper: RationalTime): RationalTime = when {
        this < lower -> lower
        upper < this -> upper
        else -> this
    }

    // MARK: - Frames

    /**
     * Frame index at a given rate, rounded to nearest — never truncated, so a
     * value a hair under a boundary still reads as the frame an editor sees.
     */
    fun frameCount(rate: FrameRate): Long {
        val ratio = (this / rate.frameDuration).bounded
        if (ratio.denominator == 0L) return 0
        val whole = ratio.numerator / ratio.denominator
        val remainder = ratio.numerator % ratio.denominator
        if (remainder == 0L) return whole
        val absRemainder = if (remainder == Long.MIN_VALUE) Long.MAX_VALUE
                           else if (remainder < 0) -remainder else remainder
        val doubled = mul(absRemainder, 2) ?: return whole
        if (doubled < ratio.denominator) return whole
        return if (ratio.numerator < 0) whole - 1 else whole + 1
    }

    /** Snap to the nearest frame boundary. Every edit runs through this. */
    fun snapped(rate: FrameRate): RationalTime = rate.frameDuration * frameCount(rate)

    /**
     * SMPTE timecode, with real drop-frame renumbering when the rate calls for
     * it. Drop-frame skips two frame *numbers* each minute except every tenth —
     * it never drops a picture, which is the part people get wrong.
     */
    fun timecode(rate: FrameRate): String {
        val nominal = kotlin.math.max(1L, rate.nominalRate)
        var frame = frameCount(rate)
        val negative = frame < 0
        if (negative) frame = if (frame == Long.MIN_VALUE) Long.MAX_VALUE else -frame

        if (rate.isDropFrame) {
            // Two frame numbers are skipped each minute except every tenth, so
            // a ten-minute block holds 17982 numbers at 29.97 rather than 18000.
            val dropped = roundHalfUp(nominal.toDouble() * 0.066666)
            val framesPerMinute = nominal * 60 - dropped
            val framesPerTenMinutes = nominal * 60 * 10 - dropped * 9
            if (framesPerTenMinutes > 0 && framesPerMinute > 0 && dropped > 0) {
                val blocks = frame / framesPerTenMinutes
                val remainder = frame % framesPerTenMinutes
                frame += dropped * 9 * blocks
                if (remainder > dropped) frame += dropped * ((remainder - dropped) / framesPerMinute)
            }
        }

        val frames = frame % nominal
        val totalSeconds = frame / nominal
        val secs = totalSeconds % 60
        val minutes = (totalSeconds / 60) % 60
        val hours = (totalSeconds / 3600) % 24
        val separator = if (rate.isDropFrame) ";" else ":"
        val sign = if (negative) "-" else ""
        return sign +
            hours.toString().padStart(2, '0') + ":" +
            minutes.toString().padStart(2, '0') + ":" +
            secs.toString().padStart(2, '0') + separator +
            frames.toString().padStart(2, '0')
    }

    override fun equals(other: Any?): Boolean =
        other is RationalTime && numerator == other.numerator && denominator == other.denominator

    override fun hashCode(): Int = 31 * numerator.hashCode() + denominator.hashCode()
}

/**
 * A frame rate held as an exact frame duration, so 29.97 is `1001/30000`
 * rather than a rounded decimal — and drop-frame is a property of the rate,
 * not a display hack bolted on later.
 */
class FrameRate(frameDuration: RationalTime, val isDropFrame: Boolean = false) {

    /** A zero frame duration would divide by zero everywhere downstream. */
    val frameDuration: RationalTime =
        if (frameDuration.isZero) RationalTime.of(1, 24) else frameDuration

    companion object {
        val FPS_23_976 = FrameRate(RationalTime.of(1001, 24000))
        val FPS_24 = FrameRate(RationalTime.of(1, 24))
        val FPS_25 = FrameRate(RationalTime.of(1, 25))
        val FPS_29_97 = FrameRate(RationalTime.of(1001, 30000), isDropFrame = true)
        val FPS_30 = FrameRate(RationalTime.of(1, 30))
        val FPS_48 = FrameRate(RationalTime.of(1, 48))
        val FPS_50 = FrameRate(RationalTime.of(1, 50))
        val FPS_59_94 = FrameRate(RationalTime.of(1001, 60000), isDropFrame = true)
        val FPS_60 = FrameRate(RationalTime.of(1, 60))
        val FPS_120 = FrameRate(RationalTime.of(1, 120))

        val ALL = listOf(FPS_23_976, FPS_24, FPS_25, FPS_29_97, FPS_30,
                         FPS_48, FPS_50, FPS_59_94, FPS_60, FPS_120)

        /** Closest supported rate to a plain fps number. */
        fun nearest(fps: Double): FrameRate {
            if (!fps.isFinite() || fps <= 0) return FPS_24
            return ALL.minByOrNull { kotlin.math.abs(1.0 / it.frameDuration.seconds - fps) } ?: FPS_24
        }
    }

    /** Whole-number rate used for timecode arithmetic: 30 for 29.97. */
    val nominalRate: Long
        get() {
            val exact = 1.0 / frameDuration.seconds
            if (!exact.isFinite() || exact <= 0) return 24
            return kotlin.math.max(1L, roundHalfUp(exact))
        }

    val label: String
        get() {
            val exact = 1.0 / frameDuration.seconds
            val rounded = roundHalfUp(exact).toDouble()
            val text = if (kotlin.math.abs(exact - rounded) < 0.001) {
                rounded.toLong().toString()
            } else {
                ((roundHalfUp(exact * 100).toDouble()) / 100).toString()
            }
            return if (isDropFrame) "$text DF" else text
        }

    override fun equals(other: Any?): Boolean =
        other is FrameRate && frameDuration == other.frameDuration && isDropFrame == other.isDropFrame

    override fun hashCode(): Int = 31 * frameDuration.hashCode() + isDropFrame.hashCode()
}
