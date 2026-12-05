package com.steroidos.cinema.editor

import com.steroidos.cinema.engine.FrameRate
import com.steroidos.cinema.engine.ItemContent
import com.steroidos.cinema.engine.MagneticTimeline
import com.steroidos.cinema.engine.MediaRef
import com.steroidos.cinema.engine.RationalTime
import com.steroidos.cinema.engine.Role
import com.steroidos.cinema.engine.TimelineFormat
import com.steroidos.cinema.engine.TimelineItem

/**
 * A short scene to open on, so the editor is never an empty grid.
 *
 * Deliberately shaped like a real cut rather than a row of equal blocks: a
 * four-shot storyline, a connected title above it and a music bed below, so
 * lanes, roles and the magnetic behaviour are all visible before the user has
 * imported anything.
 */
internal fun demoCut(): MagneticTimeline {
    val rate = FrameRate.FPS_24
    fun seconds(value: Double) = RationalTime.ofSeconds(value, rate)

    fun shot(id: String, name: String, length: Double, handles: Double = 1.0): TimelineItem =
        TimelineItem(
            id = id,
            name = name,
            content = ItemContent.Media(
                MediaRef(
                    assetId = "asset-$id",
                    name = "$name.mp4",
                    url = null,                       // nothing rendered yet
                    sourceDuration = seconds(length + handles * 2),
                    hasVideo = true,
                    hasAudio = true,
                )
            ),
            duration = seconds(length),
            // Handles on both sides, so slip and roll have somewhere to go.
            sourceIn = seconds(handles),
            role = Role.VIDEO,
        )

    val spine = listOf(
        shot("s1", "Establishing — rooftop", 3.5),
        shot("s2", "Interview A — wide", 5.0),
        shot("s3", "Cutaway — hands", 2.0),
        shot("s4", "Interview A — close", 4.5),
    )

    val title = TimelineItem(
        id = "t1",
        name = "Lower third",
        content = ItemContent.Title("Mara Okonjo — cinematographer"),
        duration = seconds(3.0),
        lane = 1,
        offset = seconds(1.0),
        role = Role.TITLES,
    )

    val music = TimelineItem(
        id = "m1",
        name = "Score — bed",
        content = ItemContent.Media(
            MediaRef("asset-m1", "score-bed.wav", null, seconds(20.0),
                     hasVideo = false, hasAudio = true)
        ),
        duration = seconds(12.0),
        lane = -1,
        offset = RationalTime.ZERO,
        role = Role.MUSIC,
    )

    return MagneticTimeline(
        name = "Bio — Scene 1",
        format = TimelineFormat(rate = rate, width = 1920, height = 1080),
        spine = spine.mapIndexed { index, item ->
            // The title hangs off the second shot, the music off the first.
            when (index) {
                0 -> item.copy(connected = listOf(music))
                1 -> item.copy(connected = listOf(title))
                else -> item
            }
        },
    )
}
