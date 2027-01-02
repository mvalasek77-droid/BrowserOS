package com.steroidos.cinema.engine

import kotlin.math.ceil
import kotlin.math.roundToInt

/**
 * A deterministic generator, so the same spec always yields the same shot list.
 *
 * SplitMix64. The platform `Random` is deliberately not used: a budget that
 * changes every time you open the project is not a budget, and two producers
 * looking at the same film must see the same 1,400 shots. Written in [ULong]
 * so the multiplies wrap exactly as the algorithm specifies.
 */
class SeededRandom(seed: ULong) {
    private var state: ULong = seed * GOLDEN + 0x12345678uL

    fun nextULong(): ULong {
        state += GOLDEN
        var z = state
        z = (z xor (z shr 30)) * 0xBF58476D1CE4E5B9uL
        z = (z xor (z shr 27)) * 0x94D049BB133111EBuL
        return z xor (z shr 31)
    }

    /** A double in `[0, 1)`, drawn from the top 53 bits. */
    fun nextDouble(): Double = (nextULong() shr 11).toDouble() / TWO_53

    fun nextDouble(from: Double, until: Double): Double = from + nextDouble() * (until - from)

    private companion object {
        const val GOLDEN = 0x9E3779B97F4A7C15uL
        const val TWO_53 = 9007199254740992.0
    }
}

/**
 * One shot in the picture.
 *
 * The flags are what drive cost, not the description: dialogue buys a voice
 * take and a lipsync pass, and a hero or vfx shot buys the expensive generator
 * instead of the value one. That single routing decision is most of the money
 * in a feature.
 */
data class Shot(
    val id: String,
    val index: Int,
    val scene: Int,
    val seconds: Double,
    val hasDialogue: Boolean,
    val isVfx: Boolean,
    val isHero: Boolean,
    val complexMotion: Boolean,
    /** Set when the producer hand-routed this shot. */
    val routingOverride: RoutingOverride? = null,
) {
    enum class RoutingOverride { HERO, BODY }

    /**
     * Which generator this shot earns. A hand override always wins — the
     * producer has seen the shot and the heuristic has not.
     */
    val needsHeroGenerator: Boolean
        get() = when (routingOverride) {
            RoutingOverride.HERO -> true
            RoutingOverride.BODY -> false
            null -> isHero || isVfx
        }
}

/** The pile of work a runtime implies, in the units vendors actually bill in. */
data class Workload(
    val scriptTokens: Double = 0.0,
    val breakdownTokens: Double = 0.0,
    val shotPromptTokens: Double = 0.0,
    val storyboards: Double = 0.0,
    val characterSheets: Double = 0.0,
    val generatedVideoSeconds: Double = 0.0,
    val finalVideoSeconds: Double = 0.0,
    val upscaleSeconds: Double = 0.0,
    val gradeSeconds: Double = 0.0,
    val voiceMinutes: Double = 0.0,
    val musicMinutes: Double = 0.0,
    val sfxEvents: Double = 0.0,
    val lipsyncSeconds: Double = 0.0,
    val qcFrames: Double = 0.0,
    val storageGb: Double = 0.0,
    val egressGb: Double = 0.0,
    val reviewHours: Double = 0.0,
)

/**
 * The script breakdown: "a 96-minute sci-fi thriller" becomes scenes, shots,
 * seconds of generated video and minutes of dialogue.
 *
 * This is the piece that makes the rest of the planning layer possible. Without
 * it the app can only price shots that already exist in a cut; with it a
 * producer can price a film that does not exist yet, which is the question they
 * actually need answered.
 */
data class Breakdown(
    val spec: FilmSpec,
    val sceneCount: Int,
    val shots: List<Shot>,
    val workload: Workload,
) {
    val shotCount: Int get() = shots.size
    val runtimeSeconds: Double get() = spec.runtimeSeconds
    val dialogueShotCount: Int get() = shots.count { it.hasDialogue }
    val heroShotCount: Int get() = shots.count { it.needsHeroGenerator }
    val totalShotSeconds: Double get() = shots.sumOf { it.seconds }
    val averageShotSeconds: Double
        get() = if (shots.isEmpty()) 0.0 else totalShotSeconds / shots.size

    fun shot(id: String): Shot? = shots.firstOrNull { it.id == id }

    companion object {
        /** No shot is ever shorter than this, whatever the arithmetic says. */
        private const val MIN_SHOT_SECONDS = 0.5

        fun make(spec: FilmSpec): Breakdown {
            val tier = spec.tier
            val random = SeededRandom(spec.seed.toULong() * 2_654_435_761uL)

            val runtimeSeconds = spec.runtimeSeconds
            val sceneCount = (spec.runtimeMinutes / 2.2).roundToInt().coerceAtLeast(1)
            val shotSeconds = spec.resolvedShotSeconds
            val targetShots = if (runtimeSeconds <= 0.0) 0
            else (runtimeSeconds / shotSeconds).roundToInt().coerceAtLeast(1)

            val lengths = shotLengths(targetShots, runtimeSeconds, random)

            val shots = lengths.mapIndexed { index, seconds ->
                val sceneIndex = (index.toDouble() / targetShots * sceneCount)
                    .toInt().coerceAtMost(sceneCount - 1)
                val id = shotId(sceneIndex + 1, index + 1)
                Shot(
                    id = id,
                    index = index,
                    scene = sceneIndex + 1,
                    seconds = seconds,
                    hasDialogue = random.nextDouble() < spec.resolvedDialogueRatio,
                    isVfx = random.nextDouble() < spec.resolvedVfxRatio,
                    isHero = random.nextDouble() < 0.12,
                    complexMotion = random.nextDouble() < 0.35,
                    routingOverride = when {
                        spec.forcedHeroShotIds.contains(id) -> Shot.RoutingOverride.HERO
                        spec.forcedBodyShotIds.contains(id) -> Shot.RoutingOverride.BODY
                        else -> null
                    },
                )
            }

            return Breakdown(spec, sceneCount, shots, workload(spec, shots, tier))
        }

        fun shotId(scene: Int, index: Int): String =
            "S" + scene.toString().padStart(3, '0') + "-" + index.toString().padStart(4, '0')

        /**
         * Shot lengths that vary like a real cut but still add up to the runtime.
         *
         * Drawing each length independently and subtracting as you go does not
         * work: the jitter has a mean above one, so the running total overshoots
         * and the tail of the film gets squeezed to the minimum or dropped
         * entirely — a 96-minute spec quietly becomes a 91-minute shot list, and
         * every per-minute figure derived from it is wrong. So the jitters are
         * drawn first and then normalised against their own sum, which fixes the
         * total by construction and leaves the variation intact.
         */
        private fun shotLengths(count: Int, runtimeSeconds: Double, random: SeededRandom): List<Double> {
            if (count <= 0) return emptyList()
            val jitter = DoubleArray(count) { random.nextDouble(0.6, 1.5) }
            val jitterTotal = jitter.sum()
            val scale = if (jitterTotal > 0.0) runtimeSeconds / jitterTotal else 0.0

            // Two decimal places, so the shot list reads like an edit list.
            val lengths = DoubleArray(count) {
                val raw = jitter[it] * scale
                val rounded = Math.round(raw * 100.0) / 100.0
                rounded.coerceAtLeast(MIN_SHOT_SECONDS)
            }

            // Rounding and the floor both move the total; settle the difference
            // on the longest shot, which can absorb it without becoming absurd.
            val residue = runtimeSeconds - lengths.sum()
            if (residue != 0.0) {
                var longest = 0
                for (i in 1 until count) if (lengths[i] > lengths[longest]) longest = i
                val adjusted = Math.round((lengths[longest] + residue) * 100.0) / 100.0
                if (adjusted >= MIN_SHOT_SECONDS) lengths[longest] = adjusted
            }
            return lengths.toList()
        }

        private fun workload(spec: FilmSpec, shots: List<Shot>, tier: ProductionTier): Workload {
            val finalSeconds = shots.sumOf { it.seconds }
            val dialogueSeconds = shots.filter { it.hasDialogue }.sumOf { it.seconds }
            val generatedSeconds = finalSeconds * spec.resolvedTakesPerKeeper
            val bytesPerSecond = tier.resolution.bytesPerSecond
            val shotCount = shots.size.toDouble()

            return Workload(
                // A screenplay minute is roughly 260 tokens of output, and every
                // pass re-reads what came before — so bill input as well.
                scriptTokens = spec.runtimeMinutes * 260.0 * tier.scriptPasses * 2.0,
                breakdownTokens = shotCount * 320.0,
                shotPromptTokens = shotCount * 180.0 * spec.resolvedTakesPerKeeper,
                storyboards = shotCount * tier.boardsPerShot,
                characterSheets = (spec.castCount * 3 + spec.locationCount * 2).toDouble(),
                generatedVideoSeconds = generatedSeconds,
                finalVideoSeconds = finalSeconds,
                upscaleSeconds = if (tier.upscales) finalSeconds else 0.0,
                gradeSeconds = finalSeconds,
                voiceMinutes = dialogueSeconds / 60.0,
                musicMinutes = finalSeconds * spec.resolvedMusicCoverage / 60.0,
                sfxEvents = ceil(shotCount * spec.resolvedSfxPerShot),
                lipsyncSeconds = dialogueSeconds,
                qcFrames = shotCount * tier.qcFramesPerShot,
                storageGb = generatedSeconds * bytesPerSecond / 1e9,
                egressGb = finalSeconds * bytesPerSecond * 1.5 / 1e9,
                reviewHours = spec.runtimeMinutes * tier.reviewHoursPerRuntimeMinute,
            )
        }
    }
}
