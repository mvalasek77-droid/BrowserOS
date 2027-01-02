package com.steroidos.cinema.engine

/**
 * Turning a breakdown into a cut you can actually edit.
 *
 * This is the join between planning and editing, and it is the reason the
 * planning layer is not a spreadsheet: the shot list a producer priced becomes
 * the storyline an editor trims, with every clip already carrying the prompt it
 * will be generated from and the tool it was budgeted against. Nothing has been
 * rendered yet — each clip is a hole of exactly the right length, waiting for
 * the footage the Generate panel will fetch.
 */
object Assembly {

    /**
     * Extra material either side of each shot, so trims have somewhere to go.
     *
     * Zero by default, and that default is the honest one: a generator gives
     * you exactly the length you asked for, so an assembled cut has no handles
     * and roll, slip and slide have nothing to work with. Asking for handles
     * means asking the vendor for longer clips, and every one of those seconds
     * is billed — on a 1,000-shot feature, half a second either side is a
     * thousand extra seconds of generation. Worth buying deliberately, not by
     * default.
     */
    const val NO_HANDLES = 0.0

    /**
     * Build a storyline from [breakdown].
     *
     * [sceneRange] assembles part of the film — a thousand-shot feature is a
     * great deal to look at at once, and an editor works scene by scene.
     */
    fun cut(
        breakdown: Breakdown,
        rate: FrameRate = FrameRate.FPS_24,
        handleSeconds: Double = NO_HANDLES,
        sceneRange: IntRange? = null,
        plan: ProductionPlan? = null,
    ): MagneticTimeline {
        val shots = breakdown.shots.filter { sceneRange == null || it.scene in sceneRange }

        // Which tool each shot was budgeted against, so a clip can say what it
        // is going to cost before anyone presses Generate.
        val budgeted: Map<String, Pair<String, Double>> = buildMap {
            plan?.tasks?.forEach { task ->
                if (task.isExplorationPass) return@forEach
                for (target in task.renderTargets) {
                    val shotId = target.id.substringBefore('#')
                    put(shotId, task.toolId to target.seconds)
                }
            }
        }

        val handles = RationalTime.ofSeconds(handleSeconds.coerceAtLeast(0.0), rate)
        val reuseSources = plan?.reuseSources.orEmpty()
        val shotsById = breakdown.shots.associateBy { it.id }

        val spine = shots.map { shot ->
            val duration = RationalTime.ofSeconds(shot.seconds, rate)

            // A shot the plan is serving from another shot's render points at
            // that shot's asset. Without this the reuse saving is a lie: the
            // budget has already deducted these shots, and nothing would ever
            // fill them.
            val servedBy = reuseSources[shot.id]
            val source = servedBy?.let { shotsById[it] }
            val assetId = source?.id ?: shot.id
            val sourceSeconds = source?.seconds ?: shot.seconds
            val sourceDuration = RationalTime.ofSeconds(sourceSeconds, rate) + handles + handles

            val budget = budgeted[assetId]
            TimelineItem(
                id = shot.id,
                name = shotName(shot, servedBy),
                content = ItemContent.Media(
                    MediaRef(
                        // The asset id is what links a finished render back onto
                        // this clip, so it must match the render target the
                        // planner emitted — its own, or the one it reuses.
                        assetId = assetId,
                        name = "$assetId.mp4",
                        url = null,
                        sourceDuration = sourceDuration,
                        hasVideo = true,
                        hasAudio = shot.hasDialogue,
                    ),
                ),
                duration = duration,
                sourceIn = handles,
                role = Role.VIDEO,
                provenance = Provenance(
                    toolId = budget?.first,
                    prompt = "${breakdown.spec.style} — scene ${shot.scene}, " +
                        "shot ${shot.index + 1}",
                ),
            )
        }

        val title = breakdown.spec.title
        return MagneticTimeline(
            name = when {
                sceneRange == null -> title
                sceneRange.first == sceneRange.last -> "$title — scene ${sceneRange.first}"
                else -> "$title — scenes ${sceneRange.first}–${sceneRange.last}"
            },
            format = TimelineFormat(
                rate = rate,
                width = breakdown.spec.tier.resolution.width,
                height = breakdown.spec.tier.resolution.height,
            ),
            spine = spine,
        )
    }

    /**
     * A name an editor can read in a lane that is forty pixels tall. The flags
     * matter more than the number: they are what decided the shot's cost.
     */
    private fun shotName(shot: Shot, servedBy: String? = null): String {
        val marks = buildList {
            if (shot.needsHeroGenerator) add("hero")
            if (shot.hasDialogue) add("dial")
            if (shot.complexMotion) add("motion")
            // Say so on the clip: an editor needs to know this picture is not
            // its own, because changing it changes every shot that shares it.
            if (servedBy != null) add("reuses $servedBy")
        }
        val suffix = if (marks.isEmpty()) "" else " · ${marks.joinToString(" ")}"
        return "${shot.id}$suffix"
    }

    /** The scenes in a breakdown, for a scene picker. */
    fun scenes(breakdown: Breakdown): List<Int> = breakdown.shots.map { it.scene }.distinct()

    /** How long one scene runs, so the picker can show it. */
    fun sceneSeconds(breakdown: Breakdown, scene: Int): Double =
        breakdown.shots.filter { it.scene == scene }.sumOf { it.seconds }
}
