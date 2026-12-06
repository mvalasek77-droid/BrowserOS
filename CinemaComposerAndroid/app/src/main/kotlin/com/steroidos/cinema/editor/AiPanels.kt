package com.steroidos.cinema.editor

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.steroidos.cinema.engine.RunStatus
import com.steroidos.cinema.engine.VendorTool
import com.steroidos.cinema.ui.Ink

private fun money(value: Double): String {
    val cents = Math.round(value * 100.0)
    return "$" + (cents / 100) + "." + (cents % 100).toString().padStart(2, '0')
}

/**
 * Generation: pick shots, pick a generator, see what it will cost, set a
 * ceiling, then run.
 *
 * The order is deliberate. The cost is on screen before the button that spends
 * it, and the ceiling is a hard stop rather than a warning, because the failure
 * being designed against is a run that quietly bills for a film.
 */
@Composable
fun GeneratePanel(model: EditorViewModel, modifier: Modifier = Modifier) {
    if (!model.hasStudio) {
        Box(modifier.padding(16.dp)) {
            Text("No generators are configured.", color = Ink.TextDim, fontSize = 12.sp)
        }
        return
    }

    val requests = model.requests()
    val estimate = model.estimate()
    val missingKeys = model.missingKeysForRun()
    val tool = model.chosenToolId?.let { id -> model.videoTools.firstOrNull { it.id == id } }

    Column(modifier.padding(12.dp)) {

        // ── generator ──────────────────────────────────────────────────────
        Text("Generator", color = Ink.Text, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        Spacer(Modifier.size(6.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            model.videoTools.forEach { candidate ->
                ToolChip(
                    tool = candidate,
                    selected = candidate.id == model.chosenToolId,
                    hasKey = candidate.keyRef == null ||
                        model.keyStatus.any { it.ref == candidate.keyRef && it.isPresent },
                    onClick = { model.chooseTool(candidate.id) },
                )
            }
        }

        tool?.let {
            Spacer(Modifier.size(6.dp))
            Text(
                "${money(it.ratePerSecond)}/s" +
                    (if (it.minBillableSeconds > 0) " · ${it.minBillableSeconds.toInt()}s minimum" else "") +
                    (it.maxShotSeconds?.let { c -> " · ${c.toInt()}s per call" } ?: "") +
                    " · up to ${it.maxConcurrency} at once",
                color = Ink.TextDim, fontSize = 11.sp,
            )
            if (it.isExperimental) {
                Text(
                    "Unverified template — endpoints and API versions change often. " +
                        "Confirm one real shot before running a whole film.",
                    color = Ink.Warn, fontSize = 11.sp,
                    modifier = Modifier.padding(top = 2.dp),
                )
            }
        }

        Spacer(Modifier.size(10.dp))

        // ── shots ──────────────────────────────────────────────────────────
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Shots", color = Ink.Text, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.weight(1f))
            TextButton(onClick = model::pickAllMissing) {
                Text("All unrendered", color = Ink.Accent, fontSize = 11.sp)
            }
            TextButton(onClick = model::clearPicks) {
                Text("None", color = Ink.TextDim, fontSize = 11.sp)
            }
        }

        LazyColumn(Modifier.fillMaxWidth().weight(1f)) {
            items(model.generatable, key = { it.id }) { item ->
                val picked = item.id in model.generationPicks
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clickable { model.togglePick(item.id) }
                        .padding(vertical = 2.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Checkbox(
                        checked = picked,
                        onCheckedChange = { model.togglePick(item.id) },
                        colors = CheckboxDefaults.colors(
                            checkedColor = Ink.Accent, uncheckedColor = Ink.Line,
                        ),
                    )
                    Column(Modifier.weight(1f)) {
                        Text(item.name, color = Ink.Text, fontSize = 12.sp, maxLines = 1)
                        Text(
                            "%.1fs".format(item.duration.seconds) +
                                (if (item.isMissingMedia) " · not rendered" else " · has media") +
                                (item.audition?.alternatives?.size
                                    ?.takeIf { it > 0 }?.let { " · $it take(s)" } ?: ""),
                            color = if (item.isMissingMedia) Ink.Warn else Ink.TextDim,
                            fontSize = 10.sp,
                        )
                    }
                    tool?.let { t ->
                        Text(money(t.estimatedCost(item.duration.seconds)),
                             color = Ink.TextDim, fontSize = 11.sp,
                             fontFamily = FontFamily.Monospace)
                    }
                }
            }
        }

        // ── prompt for the selected shot ───────────────────────────────────
        model.selected?.let { item ->
            OutlinedTextField(
                value = model.promptFor(item),
                onValueChange = { model.setPrompt(item.id, it) },
                label = { Text("Prompt — ${item.name}", fontSize = 11.sp) },
                textStyle = androidx.compose.ui.text.TextStyle(fontSize = 12.sp, color = Ink.Text),
                modifier = Modifier.fillMaxWidth().padding(vertical = 6.dp),
                maxLines = 3,
            )
        }

        // ── the bill ───────────────────────────────────────────────────────
        Spacer(Modifier.size(6.dp))
        Box(
            Modifier
                .fillMaxWidth()
                .background(Ink.PanelHigh, RoundedCornerShape(6.dp))
                .padding(10.dp),
        ) {
            Column {
                if (estimate == null || requests.isEmpty()) {
                    Text("Pick a generator and at least one shot.",
                         color = Ink.TextDim, fontSize = 12.sp)
                } else {
                    Row {
                        Text("Estimate", color = Ink.TextDim, fontSize = 12.sp,
                             modifier = Modifier.weight(1f))
                        Text(money(estimate.cost), color = Ink.Text, fontSize = 15.sp,
                             fontFamily = FontFamily.Monospace, fontWeight = FontWeight.Medium)
                    }
                    Text(
                        "${estimate.calls} call(s) for ${estimate.shots} shot(s) · " +
                            "%.1fs asked, %.1fs billed".format(
                                estimate.requestedSeconds, estimate.billableSeconds),
                        color = Ink.TextDim, fontSize = 10.sp,
                    )
                    if (estimate.paddingSeconds > 0.05) {
                        // Minimum-charge padding is most of the bill on a
                        // cutaway-heavy sequence, so it is said out loud.
                        Text(
                            "%.1fs of that is the vendor's minimum charge, not footage."
                                .format(estimate.paddingSeconds),
                            color = Ink.Warn, fontSize = 10.sp,
                        )
                    }
                }

                if (missingKeys.isNotEmpty()) {
                    Text("Add a key for: ${missingKeys.joinToString(", ")}",
                         color = Ink.Warn, fontSize = 11.sp,
                         modifier = Modifier.padding(top = 4.dp))
                }
            }
        }

        // ── the ceiling ────────────────────────────────────────────────────
        Spacer(Modifier.size(8.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Stop at", color = Ink.TextDim, fontSize = 11.sp)
            Spacer(Modifier.size(6.dp))
            Text(money(model.budgetCap), color = Ink.Accent, fontSize = 13.sp,
                 fontFamily = FontFamily.Monospace)
        }
        Slider(
            value = model.budgetCap.toFloat(),
            onValueChange = { model.budgetCap = it.toDouble() },
            valueRange = 0.5f..200f,
            enabled = !model.isRunning,
        )
        Text(
            "A hard stop, not a warning. The run ends before the call that would pass it.",
            color = Ink.TextDim, fontSize = 10.sp,
        )

        // ── run ────────────────────────────────────────────────────────────
        Spacer(Modifier.size(8.dp))
        val overCap = estimate != null && estimate.cost > model.budgetCap
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            TextButton(
                onClick = { model.generate(dryRun = true) },
                enabled = !model.isRunning && requests.isNotEmpty(),
            ) { Text("Dry run", color = Ink.Text, fontSize = 12.sp) }

            TextButton(
                onClick = { model.generate(dryRun = false) },
                enabled = !model.isRunning && requests.isNotEmpty() && missingKeys.isEmpty(),
            ) {
                Text(
                    if (estimate != null) "Generate · ${money(estimate.cost)}" else "Generate",
                    color = if (missingKeys.isEmpty()) Ink.Playhead else Ink.TextDim,
                    fontSize = 12.sp, fontWeight = FontWeight.SemiBold,
                )
            }
        }
        if (overCap) {
            Text(
                "The estimate is over the ceiling — the run will stop part way.",
                color = Ink.Warn, fontSize = 10.sp,
            )
        }

        // ── progress ───────────────────────────────────────────────────────
        if (model.isRunning || model.runProgress.status != RunStatus.IDLE) {
            Spacer(Modifier.size(8.dp))
            val progress = model.runProgress
            LinearProgressIndicator(
                progress = { progress.fraction },
                modifier = Modifier.fillMaxWidth().height(3.dp),
                color = Ink.Accent,
                trackColor = Ink.Line,
            )
            Text(
                "${progress.done}/${progress.total} · spent ${money(progress.spend)} of " +
                    money(progress.cap) +
                    (if (progress.currentlyRunning.isNotEmpty())
                        " · running ${progress.currentlyRunning.size}" else ""),
                color = Ink.TextDim, fontSize = 10.sp,
            )
            progress.log.takeLast(4).forEach {
                Text(it, color = Ink.TextDim, fontSize = 9.sp,
                     fontFamily = FontFamily.Monospace, maxLines = 1)
            }
        }
    }
}

@Composable
private fun ToolChip(
    tool: VendorTool,
    selected: Boolean,
    hasKey: Boolean,
    onClick: () -> Unit,
) {
    Box(
        Modifier
            .background(
                if (selected) Ink.Accent.copy(alpha = 0.18f) else Ink.PanelHigh,
                RoundedCornerShape(6.dp),
            )
            .border(
                1.dp,
                if (selected) Ink.Accent else Ink.Line,
                RoundedCornerShape(6.dp),
            )
            .clickable(onClick = onClick)
            .padding(horizontal = 8.dp, vertical = 5.dp),
    ) {
        Column {
            Text(tool.vendor, color = Ink.Text, fontSize = 11.sp, fontWeight = FontWeight.Medium)
            Text(
                if (hasKey) "${money(tool.ratePerSecond)}/s" else "no key",
                color = if (hasKey) Ink.TextDim else Ink.Warn,
                fontSize = 9.sp,
            )
        }
    }
}

/**
 * API keys.
 *
 * The rack says which keys it can consume, so this screen is generated from the
 * installed tools rather than hard-coded — adding a vendor pack adds its key
 * slot here. A saved key is only ever shown masked; there is no reveal, because
 * nothing in the app needs to display a secret back to the person who typed it.
 */
@Composable
fun KeysPanel(model: EditorViewModel, modifier: Modifier = Modifier) {
    var editing by remember { mutableStateOf<String?>(null) }
    var draft by remember { mutableStateOf("") }

    Column(modifier.padding(12.dp)) {
        Text("API keys", color = Ink.Text, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        Text(
            "Held in the device keystore. Never written into a project file or an export.",
            color = Ink.TextDim, fontSize = 10.sp,
        )
        Spacer(Modifier.size(10.dp))

        if (model.keyStatus.isEmpty()) {
            Text("No generators installed, so no keys are needed.",
                 color = Ink.TextDim, fontSize = 12.sp)
        }

        LazyColumn {
            items(model.keyStatus, key = { it.ref }) { status ->
                Column(
                    Modifier
                        .fillMaxWidth()
                        .padding(vertical = 4.dp)
                        .background(Ink.PanelHigh, RoundedCornerShape(6.dp))
                        .padding(10.dp),
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(status.ref, color = Ink.Text, fontSize = 12.sp,
                                 fontWeight = FontWeight.Medium)
                            Text(
                                status.masked ?: "not set",
                                color = if (status.isPresent) Ink.Audio else Ink.Warn,
                                fontSize = 11.sp, fontFamily = FontFamily.Monospace,
                            )
                            Text("used by ${status.usedBy.joinToString(", ")}",
                                 color = Ink.TextDim, fontSize = 9.sp, maxLines = 2)
                        }
                        TextButton(onClick = {
                            editing = if (editing == status.ref) null else status.ref
                            draft = ""
                        }) {
                            Text(if (status.isPresent) "Replace" else "Add",
                                 color = Ink.Accent, fontSize = 11.sp)
                        }
                        if (status.isPresent) {
                            TextButton(onClick = { model.removeKey(status.ref) }) {
                                Text("Remove", color = Ink.TextDim, fontSize = 11.sp)
                            }
                        }
                    }

                    if (editing == status.ref) {
                        OutlinedTextField(
                            value = draft,
                            onValueChange = { draft = it },
                            label = { Text("${status.ref} key", fontSize = 11.sp) },
                            // Masked while typing: an editor is often used with
                            // someone watching over a shoulder.
                            visualTransformation = PasswordVisualTransformation(),
                            singleLine = true,
                            textStyle = androidx.compose.ui.text.TextStyle(
                                fontSize = 12.sp, color = Ink.Text,
                            ),
                            modifier = Modifier.fillMaxWidth().padding(top = 6.dp),
                        )
                        Row {
                            TextButton(
                                onClick = {
                                    model.saveKey(status.ref, draft)
                                    draft = ""
                                    editing = null
                                },
                                enabled = draft.isNotBlank(),
                            ) { Text("Save", color = Ink.Accent, fontSize = 11.sp) }
                            TextButton(onClick = { editing = null; draft = "" }) {
                                Text("Cancel", color = Ink.TextDim, fontSize = 11.sp)
                            }
                        }
                    }
                }
            }
        }

        if (model.packProblems.isNotEmpty()) {
            Spacer(Modifier.size(8.dp))
            Text("Rejected pack entries", color = Ink.Warn, fontSize = 11.sp)
            model.packProblems.forEach {
                Text("• $it", color = Ink.TextDim, fontSize = 9.sp)
            }
        }
    }
}

/**
 * Takes: the same shot from different generators, side by side.
 *
 * The point of generating against three vendors is that you cannot tell in
 * advance which will read the prompt the way you meant. So a second pass does
 * not overwrite the first — each render becomes a take, and choosing one swaps
 * the picture on the cut rather than only recording a preference.
 */
@Composable
fun TakesPanel(model: EditorViewModel, modifier: Modifier = Modifier) {
    val item = model.selected

    Column(modifier.padding(12.dp)) {
        Text("Takes", color = Ink.Text, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        Spacer(Modifier.size(6.dp))

        if (item == null) {
            Text("Select a clip in the timeline.", color = Ink.TextDim, fontSize = 12.sp)
            return@Column
        }

        val audition = item.audition
        if (audition == null || audition.alternatives.isEmpty()) {
            Text(
                "No takes on ${item.name} yet. Generate it against a vendor, then " +
                    "generate it again against another to compare.",
                color = Ink.TextDim, fontSize = 12.sp,
            )
            return@Column
        }

        Text(
            "${audition.alternatives.size} take(s) · " +
                "${money(audition.costOfDiscarded)} spent on the ones not chosen",
            color = Ink.TextDim, fontSize = 10.sp,
        )
        Spacer(Modifier.size(6.dp))

        LazyColumn {
            items(audition.alternatives, key = { it.id }) { take ->
                val chosen = take.id == audition.selectedId
                Row(
                    Modifier
                        .fillMaxWidth()
                        .padding(vertical = 3.dp)
                        .background(
                            if (chosen) Ink.Selection.copy(alpha = 0.12f) else Ink.PanelHigh,
                            RoundedCornerShape(6.dp),
                        )
                        .border(
                            1.dp,
                            if (chosen) Ink.Selection else Ink.Line,
                            RoundedCornerShape(6.dp),
                        )
                        .clickable { model.chooseTake(take.id) }
                        .padding(10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(Modifier.weight(1f)) {
                        Text(take.toolId, color = Ink.Text, fontSize = 12.sp,
                             fontWeight = FontWeight.Medium)
                        Text(
                            money(take.cost) +
                                (if (take.isRendered) " · file on disk" else " · no media"),
                            color = if (take.isRendered) Ink.Audio else Ink.Warn,
                            fontSize = 10.sp,
                        )
                        take.prompt?.let {
                            Text(it, color = Ink.TextDim, fontSize = 9.sp, maxLines = 2)
                        }
                    }
                    Text(
                        if (chosen) "on the cut" else "use",
                        color = if (chosen) Ink.Selection else Ink.Accent,
                        fontSize = 11.sp,
                    )
                }
            }
        }
    }
}
