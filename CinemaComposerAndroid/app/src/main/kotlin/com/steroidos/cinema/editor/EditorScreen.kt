package com.steroidos.cinema.editor

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.steroidos.cinema.engine.EditEdge
import com.steroidos.cinema.engine.ItemContent
import com.steroidos.cinema.ui.Ink
import com.steroidos.cinema.ui.MonoDigits

/**
 * The cutting room: viewer, transport, the magnetic timeline, and an inspector
 * for whatever is selected.
 *
 * Laid out for a tablet held in landscape, which is the only Android form factor
 * on which cutting is realistic — a phone cannot show enough timeline to judge
 * a rhythm. It still works on a phone; it is just cramped, as it is in every
 * editor.
 */
@Composable
fun EditorScreen(model: EditorViewModel) {
    Column(
        Modifier
            .fillMaxSize()
            .background(Ink.Void)
            .padding(8.dp),
    ) {
        TopBar(model)
        Spacer(Modifier.size(8.dp))

        Row(Modifier.fillMaxWidth().weight(1f)) {
            Viewer(model, Modifier.weight(1f))
            Spacer(Modifier.size(8.dp))
            SidePanel(model, Modifier.width(300.dp))
        }

        Spacer(Modifier.size(8.dp))
        Transport(model)
        Spacer(Modifier.size(6.dp))
        EditTools(model)
        Spacer(Modifier.size(6.dp))

        Surface(
            color = Ink.Panel,
            shape = RoundedCornerShape(6.dp),
            modifier = Modifier.fillMaxWidth().weight(1f),
        ) {
            TimelineView(model, Modifier.fillMaxSize())
        }

        model.notice?.let { Notice(it, model::dismissNotice) }
    }
}

@Composable
private fun TopBar(model: EditorViewModel) {
    val timeline = model.timeline
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(
            timeline.name,
            color = Ink.Text,
            fontSize = 15.sp,
            fontWeight = FontWeight.SemiBold,
        )
        Spacer(Modifier.size(10.dp))
        Text(
            "${timeline.format.width}×${timeline.format.height} · ${timeline.rate.label}",
            color = Ink.TextDim, fontSize = 11.sp,
        )
        Spacer(Modifier.weight(1f))
        Chip("Undo", enabled = model.canUndo, onClick = model::undo)
        Chip("Redo", enabled = model.canRedo, onClick = model::redo)
    }
}

@Composable
private fun Viewer(model: EditorViewModel, modifier: Modifier) {
    val under = model.timeline.placedItems
        .filter { it.lane >= 0 && it.start <= model.playhead && model.playhead < it.end }
        .maxByOrNull { it.lane }

    Box(
        modifier
            .background(Ink.Void, RoundedCornerShape(6.dp))
            .border(1.dp, Ink.Line, RoundedCornerShape(6.dp)),
        contentAlignment = Alignment.Center,
    ) {
        Box(
            Modifier
                .aspectRatio(
                    model.timeline.format.width.toFloat() /
                        model.timeline.format.height.toFloat()
                )
                .background(Color.Black),
            contentAlignment = Alignment.Center,
        ) {
            // No decoded frame yet: playback needs the media layer (MediaCodec
            // for frame-accurate seeking, Media3 for transport). Saying what is
            // under the playhead is honest; a placeholder image pretending to be
            // the frame would not be.
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Text(
                    under?.item?.name ?: "No clip under the playhead",
                    color = Ink.Text, fontSize = 13.sp,
                )
                Spacer(Modifier.size(4.dp))
                Text(
                    when {
                        under == null -> ""
                        under.item.isMissingMedia -> "Not yet rendered — no media linked"
                        else -> "Media linked"
                    },
                    color = Ink.TextDim, fontSize = 11.sp,
                )
            }
        }
    }
}

@Composable
private fun Transport(model: EditorViewModel) {
    val timeline = model.timeline
    Row(
        Modifier
            .fillMaxWidth()
            .background(Ink.Panel, RoundedCornerShape(6.dp))
            .padding(horizontal = 10.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            model.playhead.timecode(timeline.rate),
            color = Ink.Accent,
            fontSize = 17.sp,
            fontFamily = FontFamily.Monospace,
            fontWeight = FontWeight.Medium,
        )
        Spacer(Modifier.size(6.dp))
        Text("/ ${timeline.contentEnd.timecode(timeline.rate)}",
             color = Ink.TextDim, style = MonoDigits)

        Spacer(Modifier.weight(1f))

        Chip("|◀", onClick = model::goToPreviousEdit)
        Chip("◀◀", onClick = { model.stepFrames(-10) })
        Chip("◀", onClick = { model.stepFrames(-1) })
        Chip("▶", onClick = { model.stepFrames(1) })
        Chip("▶▶", onClick = { model.stepFrames(10) })
        Chip("▶|", onClick = model::goToNextEdit)

        Spacer(Modifier.size(10.dp))
        Chip("−", onClick = { model.zoom(1f / 1.5f) })
        Chip("+", onClick = { model.zoom(1.5f) })
    }
}

/**
 * The four trims plus blade, which is the set that distinguishes a real NLE
 * from a clip joiner. Each is one engine call; the engine refuses the ones that
 * have no handle left rather than silently producing a different edit.
 */
@Composable
private fun EditTools(model: EditorViewModel) {
    val scroll = rememberScrollState()
    Row(
        Modifier
            .fillMaxWidth()
            .background(Ink.Panel, RoundedCornerShape(6.dp))
            .horizontalScroll(scroll)
            .padding(horizontal = 8.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        Chip("Blade", onClick = model::bladeAtPlayhead)
        Chip("Blade all", onClick = model::bladeAllAtPlayhead)
        Chip("Ripple ⌫", onClick = model::rippleDeleteSelected)
        Chip("Lift", onClick = model::liftSelected)

        Divider()

        // Each arrow moves that edge in that direction, so "in ◀" lengthens the
        // clip off its head handle and "out ◀" shortens it. That is what the
        // arrow means when dragging an edge in any editor.
        Label("In")
        Chip("◀", onClick = { model.trimSelected(EditEdge.HEAD, -1) })
        Chip("▶", onClick = { model.trimSelected(EditEdge.HEAD, 1) })

        Label("Out")
        Chip("◀", onClick = { model.trimSelected(EditEdge.TAIL, -1) })
        Chip("▶", onClick = { model.trimSelected(EditEdge.TAIL, 1) })

        Divider()

        Label("Roll")
        Chip("◀", onClick = { model.rollSelected(-1) })
        Chip("▶", onClick = { model.rollSelected(1) })

        Label("Slip")
        Chip("◀", onClick = { model.slipSelected(-1) })
        Chip("▶", onClick = { model.slipSelected(1) })

        Label("Slide")
        Chip("◀", onClick = { model.slideSelected(-1) })
        Chip("▶", onClick = { model.slideSelected(1) })
    }
}

private enum class Side(val label: String) {
    INSPECTOR("Clip"), PLAN("Plan"), GENERATE("Generate"), TAKES("Takes"), KEYS("Keys")
}

/**
 * One column, five jobs. A tablet in landscape has room for the viewer and one
 * panel, not for five, and an editor switching between "what is this clip",
 * "what does the whole film cost" and "generate it" wants them in the same place
 * rather than on separate screens.
 */
@Composable
private fun SidePanel(model: EditorViewModel, modifier: Modifier) {
    var side by remember { mutableStateOf(Side.INSPECTOR) }

    Column(
        modifier.background(Ink.Panel, RoundedCornerShape(6.dp)),
    ) {
        Row(
            Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState())
                .padding(horizontal = 4.dp, vertical = 2.dp),
        ) {
            Side.entries.forEach { candidate ->
                val selected = candidate == side
                TextButton(onClick = { side = candidate }) {
                    Text(
                        candidate.label,
                        color = if (selected) Ink.Accent else Ink.TextDim,
                        fontSize = 11.sp,
                        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                    )
                }
            }
        }
        Box(Modifier.size(width = 300.dp, height = 1.dp).background(Ink.Line))

        when (side) {
            Side.INSPECTOR -> Inspector(model, Modifier.fillMaxWidth().weight(1f))
            Side.PLAN -> PlanPanel(model, Modifier.fillMaxWidth().weight(1f))
            Side.GENERATE -> GeneratePanel(model, Modifier.fillMaxWidth().weight(1f))
            Side.TAKES -> TakesPanel(model, Modifier.fillMaxWidth().weight(1f))
            Side.KEYS -> KeysPanel(model, Modifier.fillMaxWidth().weight(1f))
        }
    }
}

@Composable
private fun Inspector(model: EditorViewModel, modifier: Modifier) {
    val placed = model.selectedPlacement
    val timeline = model.timeline

    Column(modifier.padding(12.dp)) {

        if (placed == null) {
            Text("Tap a clip in the timeline.", color = Ink.TextDim, fontSize = 12.sp)
        } else {
            val item = placed.item
            Field("Name", item.name)
            Field("Role", item.role.fcpxmlValue)
            Field("Lane", if (placed.lane == 0) "Primary storyline" else placed.lane.toString())
            Field("Start", placed.start.timecode(timeline.rate))
            Field("End", placed.end.timecode(timeline.rate))
            Field("Duration", item.duration.timecode(timeline.rate))
            Field("Source in", item.sourceIn.timecode(timeline.rate))

            val available = timeline.availableTail(item)
            Field("Handle out", available?.timecode(timeline.rate) ?: "unknown")

            when (val content = item.content) {
                is ItemContent.Title -> Field("Text", content.text)
                is ItemContent.Media -> Field("Asset", content.ref.name)
                ItemContent.Gap -> Field("Content", "Gap")
            }

            if (item.isMissingMedia) {
                Spacer(Modifier.size(6.dp))
                Text(
                    "No media linked yet. Render this shot, or link a file, before export.",
                    color = Ink.Warn, fontSize = 11.sp,
                )
            }
        }

        Spacer(Modifier.weight(1f))

        val problems = timeline.validate()
        if (problems.isEmpty()) {
            Text("Cut validates.", color = Ink.Audio, fontSize = 11.sp)
        } else {
            Text("${problems.size} issue(s)", color = Ink.Warn, fontSize = 11.sp)
            problems.take(3).forEach {
                Text("• $it", color = Ink.TextDim, fontSize = 10.sp)
            }
        }
    }
}

// ── small parts ────────────────────────────────────────────────────────────

@Composable
private fun Field(label: String, value: String) {
    Row(Modifier.fillMaxWidth().padding(vertical = 2.dp)) {
        Text(label, color = Ink.TextDim, fontSize = 11.sp, modifier = Modifier.width(78.dp))
        Text(value, color = Ink.Text, fontSize = 11.sp)
    }
}

@Composable
private fun Chip(label: String, enabled: Boolean = true, onClick: () -> Unit) {
    TextButton(
        onClick = onClick,
        enabled = enabled,
        modifier = Modifier.alpha(if (enabled) 1f else 0.35f),
    ) {
        Text(label, color = Ink.Text, fontSize = 12.sp, maxLines = 1)
    }
}

@Composable
private fun Label(text: String) {
    Text(
        text,
        color = Ink.TextDim,
        fontSize = 10.sp,
        modifier = Modifier.padding(start = 6.dp, end = 2.dp),
    )
}

@Composable
private fun Divider() {
    Box(Modifier.size(width = 1.dp, height = 18.dp).background(Ink.Line))
}

@Composable
private fun Notice(message: String, onDismiss: () -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .padding(top = 6.dp)
            .background(Ink.PanelHigh, RoundedCornerShape(6.dp))
            .padding(horizontal = 10.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(message, color = Ink.Warn, fontSize = 12.sp, modifier = Modifier.weight(1f))
        TextButton(onClick = onDismiss) {
            Text("Dismiss", color = Ink.TextDim, fontSize = 11.sp)
        }
    }
}
