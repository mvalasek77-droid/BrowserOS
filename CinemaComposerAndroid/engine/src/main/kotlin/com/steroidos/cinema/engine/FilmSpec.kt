package com.steroidos.cinema.engine

/**
 * The vocabulary a production is described in, before a single frame exists.
 *
 * Everything here is a number a producer can defend in a meeting. The point of
 * the planning layer is that the picture is described once — runtime, genre,
 * tier — and the shot list, the schedule and the budget all fall out of that
 * description deterministically, so two people opening the same project see
 * the same film.
 */

/** Mastering resolution. Deliberately free of any Android graphics type. */
data class Resolution(val width: Int, val height: Int) {
    val label: String get() = "$width×$height"

    /** Rough intermediate-codec footprint per second of media at this size. */
    val bytesPerSecond: Double get() = width.toDouble() * height.toDouble() * 0.11
}

/**
 * Quality tier. Everything expensive scales off this: how many takes you burn
 * per keeper shot, how many boards you draw, how long a person stares at it.
 */
enum class ProductionTier(
    val label: String,
    val takesPerKeeper: Double,
    val boardsPerShot: Int,
    val scriptPasses: Int,
    val resolution: Resolution,
    /** Minimum tool quality the tier accepts before the planner complains. */
    val qualityFloor: Double,
    val reviewHoursPerRuntimeMinute: Double,
    val qcFramesPerShot: Int,
) {
    DRAFT("Draft / animatic", 1.2, 1, 2, Resolution(960, 540), 0.50, 0.15, 1),
    STANDARD("Streaming / festival", 2.2, 2, 4, Resolution(1920, 1080), 0.72, 0.45, 3),
    PREMIUM("Theatrical", 3.4, 3, 6, Resolution(3840, 2160), 0.85, 1.00, 6);

    val resolutionLabel: String get() = resolution.label
    val upscales: Boolean get() = this != DRAFT
}

/**
 * Genre sets the shape of the cut: how long a shot runs, how much of the film
 * is dialogue, how much is scored, how much needs the expensive generator.
 *
 * These are editorial averages, not laws — every one of them is overridable on
 * the spec, because the producer has read the script and the table has not.
 */
enum class Genre(
    val label: String,
    val averageShotSeconds: Double,
    val dialogueRatio: Double,
    val musicCoverage: Double,
    val vfxRatio: Double,
    val sfxPerShot: Double,
) {
    DRAMA("Drama", 7.5, 0.62, 0.45, 0.05, 1.6),
    THRILLER("Thriller", 5.5, 0.42, 0.70, 0.20, 2.6),
    ACTION("Action", 3.4, 0.28, 0.78, 0.45, 4.2),
    SCIFI("Sci-fi", 5.0, 0.38, 0.72, 0.55, 3.4),
    HORROR("Horror", 4.6, 0.30, 0.66, 0.25, 3.8),
    COMEDY("Comedy", 6.4, 0.66, 0.38, 0.06, 1.8),
    ANIMATION("Animation", 4.8, 0.50, 0.80, 0.30, 3.0),
    DOCUMENTARY("Documentary", 8.5, 0.75, 0.50, 0.03, 1.2),
}

/** How the planner weighs money against clock against picture. */
enum class PlanningStrategy(
    val label: String,
    val costWeight: Double,
    val timeWeight: Double,
    val qualityWeight: Double,
) {
    CHEAPEST("Cheapest", 0.80, 0.05, 0.15),
    BALANCED("Balanced", 0.45, 0.20, 0.35),
    FASTEST("Fastest", 0.15, 0.65, 0.20),
    BEST("Best look", 0.05, 0.15, 0.80),
}

/**
 * Capability names are plain strings ("domain.op") so a tool pack can declare
 * something this build has never heard of and still be routed by the planner.
 */
object Capability {
    const val SCRIPT_WRITE = "script.write"
    const val SCRIPT_BREAKDOWN = "script.breakdown"
    const val SHOT_PROMPT = "shot.prompt"
    const val IMAGE_STORYBOARD = "image.storyboard"
    const val IMAGE_CHARACTER = "image.character"
    const val VIDEO_T2V = "video.t2v"
    const val VIDEO_UPSCALE = "video.upscale"
    const val VIDEO_GRADE = "video.grade"
    const val VIDEO_LIPSYNC = "video.lipsync"
    const val AUDIO_VOICE = "audio.voice"
    const val AUDIO_MUSIC = "audio.music"
    const val AUDIO_SFX = "audio.sfx"
    const val QC_REVIEW = "qc.review"
    const val LOCAL_ENCODE = "local.encode"

    private val shape = Regex("^[a-z0-9]+(\\.[a-z0-9]+)+$")

    fun isWellFormed(value: String): Boolean = shape.matches(value)
}

/** Which part of the production a capability belongs to. */
enum class Department(val label: String) {
    DEVELOPMENT("Development"),
    PREVIS("Previs"),
    PHOTOGRAPHY("Photography"),
    FINISHING("Finishing"),
    SOUND("Sound"),
    QUALITY_CONTROL("Quality Control"),
    POST_DELIVERY("Post & Delivery"),
    INFRASTRUCTURE("Infrastructure"),
    HUMAN_SUPERVISION("Human Supervision"),
    DISTRIBUTION("Distribution");

    companion object {
        /**
         * The department that owns a capability, so a tool the rack cannot
         * supply reads as "Photography cannot be planned" rather than as a bare
         * capability string the user has never seen.
         */
        fun owning(capability: String): Department = when (capability) {
            Capability.SCRIPT_WRITE, Capability.SCRIPT_BREAKDOWN, Capability.SHOT_PROMPT -> DEVELOPMENT
            Capability.IMAGE_STORYBOARD, Capability.IMAGE_CHARACTER -> PREVIS
            Capability.VIDEO_T2V -> PHOTOGRAPHY
            Capability.VIDEO_UPSCALE, Capability.VIDEO_GRADE -> FINISHING
            Capability.AUDIO_VOICE, Capability.AUDIO_MUSIC,
            Capability.AUDIO_SFX, Capability.VIDEO_LIPSYNC -> SOUND
            Capability.QC_REVIEW -> QUALITY_CONTROL
            else -> POST_DELIVERY
        }
    }
}

/**
 * The picture as the producer describes it.
 *
 * [seed] is what makes the breakdown reproducible: the same spec always yields
 * the same shot list, because a budget that changes every time you open it is
 * not a budget.
 */
data class FilmSpec(
    val title: String = "Untitled Feature",
    val runtimeMinutes: Double = 96.0,
    val tier: ProductionTier = ProductionTier.STANDARD,
    val genre: Genre = Genre.THRILLER,
    val style: String = "anamorphic, 35mm grain, low-key key light",
    val fps: Double = 24.0,
    val castCount: Int = 6,
    val locationCount: Int = 12,
    val aspect: String = "2.39:1",
    val seed: Long = 1L,

    /** Genre presets, unless the producer overrode them by hand. */
    val averageShotSeconds: Double? = null,
    val dialogueRatio: Double? = null,
    val musicCoverage: Double? = null,
    val vfxRatio: Double? = null,
    val sfxPerShot: Double? = null,

    /**
     * Generations burned per keeper shot. The tier sets it, but tightening
     * prompts (or accepting more of what you get) moves it, and it is one of
     * the largest levers in the whole budget — so it is editable.
     */
    val takesPerKeeperOverride: Double? = null,

    /** Shots the producer hand-routed, overriding what the breakdown flagged. */
    val forcedHeroShotIds: Set<String> = emptySet(),
    val forcedBodyShotIds: Set<String> = emptySet(),
) {
    val resolvedTakesPerKeeper: Double
        get() = (takesPerKeeperOverride ?: tier.takesPerKeeper).coerceAtLeast(1.0)
    val resolvedShotSeconds: Double
        get() = (averageShotSeconds ?: genre.averageShotSeconds).coerceAtLeast(0.5)
    val resolvedDialogueRatio: Double
        get() = (dialogueRatio ?: genre.dialogueRatio).coerceIn(0.0, 1.0)
    val resolvedMusicCoverage: Double
        get() = (musicCoverage ?: genre.musicCoverage).coerceIn(0.0, 1.0)
    val resolvedVfxRatio: Double
        get() = (vfxRatio ?: genre.vfxRatio).coerceIn(0.0, 1.0)
    val resolvedSfxPerShot: Double
        get() = (sfxPerShot ?: genre.sfxPerShot).coerceAtLeast(0.0)

    val runtimeSeconds: Double get() = runtimeMinutes.coerceAtLeast(0.0) * 60.0
}

/**
 * Costs that are not a model call but land on the same invoice.
 *
 * These are the lines a first-time AI producer forgets and then eats: the
 * storage every take sits in, the bandwidth to move it, the generations that
 * failed and were billed anyway, and the person who has to watch all of it.
 */
data class OverheadRates(
    val storageGbMonth: Double = 0.023,
    val retentionMonths: Double = 3.0,
    val egressGb: Double = 0.09,
    val supervisorHourly: Double = 85.0,
    val contingencyPercent: Double = 12.0,
    val failureWastePercent: Double = 6.0,
)
