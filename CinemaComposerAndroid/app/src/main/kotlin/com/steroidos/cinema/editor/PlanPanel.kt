package com.steroidos.cinema.editor

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.steroidos.cinema.engine.AdvisorAction
import com.steroidos.cinema.engine.Budget
import com.steroidos.cinema.engine.EfficiencyPass
import com.steroidos.cinema.engine.Genre
import com.steroidos.cinema.engine.Money
import com.steroidos.cinema.engine.PlanningStrategy
import com.steroidos.cinema.engine.ProductionTier
import com.steroidos.cinema.engine.Recommendation
import com.steroidos.cinema.ui.Ink

/**
 * The producer's room.
 *
 * Describe the picture at the top, read what it costs in the middle, and act on
 * the advice at the bottom. Everything here is derived from the same shot list
 * the editor will cut, which is the point: the budget is not a separate
 * document that goes stale, it is a view of the film.
 */
@Composable
internal fun PlanPanel(model: EditorViewModel, modifier: Modifier) {
    val budget = model.budget

    Column(modifier.verticalScroll(rememberScrollState()).padding(12.dp)) {

        Section("The picture")
        Field("Runtime", "${model.spec.runtimeMinutes.toInt()} min")
        Slider(
            value = model.spec.runtimeMinutes.toFloat(),
            onValueChange = { model.describe(model.spec.copy(runtimeMinutes = it.toDouble())) },
            valueRange = 1f..180f,
            modifier = Modifier.fillMaxWidth(),
        )

        ChipRow(
            Genre.entries.map { it.label },
            Genre.entries.indexOf(model.spec.genre),
        ) { model.describe(model.spec.copy(genre = Genre.entries[it])) }

        ChipRow(
            ProductionTier.entries.map { it.label },
            ProductionTier.entries.indexOf(model.spec.tier),
        ) { model.describe(model.spec.copy(tier = ProductionTier.entries[it])) }

        ChipRow(
            PlanningStrategy.entries.map { it.label },
            PlanningStrategy.entries.indexOf(model.strategy),
        ) { model.chooseStrategy(PlanningStrategy.entries[it]) }

        ChipRow(
            listOf("Quote whole rack", "Only what I can run"),
            if (model.quoteWholeRack) 0 else 1,
        ) { model.quoteAgainstWholeRack(it == 0) }

        Spacer(Modifier.height(10.dp))

        if (budget == null) {
            Note(
                if (model.isPlanning) "Breaking down the script…"
                else "No generators installed, so there is nothing to price. " +
                    "Import a tool pack on the Keys screen.",
            )
            return@Column
        }

        Headline(budget, model.isPlanning)
        Spacer(Modifier.height(10.dp))

        // ── What cannot be made ──────────────────────────────────────────────
        if (!budget.isComplete) {
            Section("Unplanned")
            Note(
                "This total is a floor, not a quote. " +
                    "${budget.gaps.size} capabilities have no tool behind them.",
                Ink.Warn,
            )
            for (gap in budget.gaps) {
                Field(gap.department.label, gap.capability, Ink.Warn)
            }
            Spacer(Modifier.height(10.dp))
        }

        // ── Departments ──────────────────────────────────────────────────────
        Section("Departments")
        val heaviest = budget.departments.firstOrNull()?.subtotal ?: 1.0
        for (department in budget.departments) {
            DepartmentBar(
                label = department.department.label,
                amount = department.subtotal,
                share = department.sharePercent,
                fraction = if (heaviest <= 0.0) 0f else (department.subtotal / heaviest).toFloat(),
            )
        }

        Spacer(Modifier.height(10.dp))
        Section("Per unit")
        Field("Per runtime minute", Money.format(budget.unitEconomics.perRuntimeMinute))
        Field("Per shot", Money.format(budget.unitEconomics.perShot))
        Field("Per scene", Money.format(budget.unitEconomics.perScene))
        Field("Vendors", "${budget.unitEconomics.aiSharePercent.toInt()}% of the total")
        Field("People", "${budget.unitEconomics.humanSharePercent.toInt()}% of the total")
        Field("Critical path", hours(budget.schedule.wallClockSeconds))

        // ── Efficiency, each pass measured by replanning without it ──────────
        budget.efficiency?.let { report ->
            Spacer(Modifier.height(10.dp))
            Section("Savings")
            Note(
                "Against ${Money.format(report.baselineTotal)} — " +
                    "the best model for every job, with nothing optimised.",
            )
            Field(
                "Saved",
                "${Money.format(report.saved)} · ${report.savedPercent.toInt()}%",
                Ink.Accent,
            )
            for (saving in report.passSavings) {
                PassRow(
                    label = saving.pass.label,
                    applied = saving.applied,
                    value = when {
                        saving.note != null -> saving.note!!
                        else -> Money.format(saving.saved)
                    },
                    onToggle = { model.togglePass(saving.pass) },
                )
            }
        }

        // ── Assemble ─────────────────────────────────────────────────────────
        Spacer(Modifier.height(10.dp))
        Section("Assemble")
        Note(
            "Lay the shot list into the timeline as clips of the right length, " +
                "each carrying the prompt it will be generated from. Nothing is " +
                "rendered until you run it from Generate.",
        )
        val scenes = model.plannedScenes()
        Row(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
            PlanChip("Assemble scene 1", selected = true, onClick = { model.assemble() })
            Spacer(Modifier.size(6.dp))
            if (scenes.isNotEmpty()) {
                PlanChip(
                    "All ${scenes.size} scenes",
                    selected = true,
                    onClick = { model.assemble(scenes.first().first..scenes.last().first) },
                )
            }
        }
        if (scenes.size > 1) {
            Note(
                "The whole film is ${budget.shotCount} clips. The engine holds it, " +
                    "but a scene at a time is what you will actually want to look at.",
            )
        }

        // ── Advice ───────────────────────────────────────────────────────────
        if (model.advice.isNotEmpty()) {
            Spacer(Modifier.height(10.dp))
            Section("What to do about it")
            for (item in model.advice) AdviceCard(item) { model.apply(item.action) }
        }

        // ── Assumptions ──────────────────────────────────────────────────────
        Spacer(Modifier.height(10.dp))
        Section("Assumptions")
        for (line in budget.assumptions) Note("· $line")
        for (warning in budget.warnings) Note("· $warning", Ink.Warn)

        Spacer(Modifier.height(24.dp))
    }
}

@Composable
private fun Headline(budget: Budget, planning: Boolean) {
    Column(
        Modifier
            .fillMaxWidth()
            .background(Ink.PanelHigh, RoundedCornerShape(6.dp))
            .padding(10.dp),
    ) {
        Text(
            Money.format(budget.total),
            color = if (budget.isComplete) Ink.Text else Ink.Warn,
            fontSize = 26.sp,
            fontWeight = FontWeight.SemiBold,
        )
        Text(
            "${budget.shotCount} shots · ${budget.sceneCount} scenes · " +
                "${budget.runtimeMinutes.toInt()} min · ${budget.spec.tier.resolutionLabel}",
            color = Ink.TextDim,
            fontSize = 11.sp,
        )
        Text(
            "${Money.format(budget.aiSubtotal)} to vendors · " +
                "${Money.format(budget.contingency)} contingency" +
                if (planning) " · replanning…" else "",
            color = Ink.TextDim,
            fontSize = 11.sp,
        )
    }
}

@Composable
private fun DepartmentBar(label: String, amount: Double, share: Double, fraction: Float) {
    Column(Modifier.fillMaxWidth().padding(vertical = 3.dp)) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(label, color = Ink.Text, fontSize = 11.sp)
            Text(
                "${Money.format(amount)}  ${share.toInt()}%",
                color = Ink.TextDim, fontSize = 11.sp,
            )
        }
        Box(
            Modifier
                .fillMaxWidth()
                .height(4.dp)
                .clip(RoundedCornerShape(2.dp))
                .background(Ink.Line),
        ) {
            Box(
                Modifier
                    .fillMaxWidth(fraction.coerceIn(0f, 1f))
                    .height(4.dp)
                    .background(Ink.Accent),
            )
        }
    }
}

@Composable
private fun PassRow(label: String, applied: Boolean, value: String, onToggle: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().padding(vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        PlanChip(if (applied) "on" else "off", selected = applied, onClick = onToggle)
        Spacer(Modifier.size(6.dp))
        Text(label, color = if (applied) Ink.Text else Ink.TextDim, fontSize = 11.sp)
        Spacer(Modifier.size(6.dp))
        Text(value, color = if (applied) Ink.Accent else Ink.TextDim, fontSize = 11.sp)
    }
}

@Composable
private fun AdviceCard(item: Recommendation, onApply: () -> Unit) {
    val accent = when (item.kind) {
        Recommendation.Kind.RISK -> Ink.Warn
        Recommendation.Kind.COST -> Ink.Accent
        Recommendation.Kind.SCHEDULE -> Ink.TextDim
    }
    Column(
        Modifier
            .fillMaxWidth()
            .padding(vertical = 3.dp)
            .background(Ink.PanelHigh, RoundedCornerShape(5.dp))
            .padding(8.dp),
    ) {
        Text(item.title, color = accent, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
        if (item.saving > 0.0) {
            Text(
                "saves ${Money.format(item.saving)} · ${item.savingPercent.toInt()}%",
                color = Ink.Accent, fontSize = 11.sp,
            )
        }
        Text(item.detail, color = Ink.TextDim, fontSize = 11.sp)
        Text("Costs you: ${item.tradeoff}", color = Ink.TextDim, fontSize = 10.sp)
        if (item.action != AdvisorAction.Noted && item.action != AdvisorAction.OpenKeys) {
            Spacer(Modifier.height(4.dp))
            PlanChip(item.action.label, selected = true, onClick = onApply)
        }
    }
}

// ── small pieces, kept local so the panel reads top to bottom ───────────────

@Composable
private fun Section(title: String) {
    Text(
        title.uppercase(),
        color = Ink.TextDim,
        fontSize = 10.sp,
        fontWeight = FontWeight.SemiBold,
        modifier = Modifier.padding(top = 6.dp, bottom = 2.dp),
    )
}

@Composable
private fun Field(label: String, value: String, colour: Color = Ink.Text) {
    Row(
        Modifier.fillMaxWidth().padding(vertical = 1.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(label, color = Ink.TextDim, fontSize = 11.sp)
        Text(value, color = colour, fontSize = 11.sp)
    }
}

@Composable
private fun Note(text: String, colour: Color = Ink.TextDim) {
    Text(text, color = colour, fontSize = 10.sp, modifier = Modifier.padding(vertical = 1.dp))
}

/**
 * A chip that can show it is the current choice. The editor's own chip is a
 * plain button — it never needs to say "this is what you picked" — and these
 * rows are the one place in the app that does.
 */
@Composable
private fun PlanChip(label: String, selected: Boolean = false, onClick: () -> Unit) {
    TextButton(onClick = onClick, modifier = Modifier.alpha(if (selected) 1f else 0.55f)) {
        Text(
            label,
            color = if (selected) Ink.Accent else Ink.Text,
            fontSize = 11.sp,
            maxLines = 1,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
        )
    }
}

@Composable
private fun ChipRow(labels: List<String>, selected: Int, onPick: (Int) -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .horizontalScroll(rememberScrollState())
            .padding(vertical = 2.dp),
    ) {
        labels.forEachIndexed { index, label ->
            PlanChip(label, selected = index == selected, onClick = { onPick(index) })
            Spacer(Modifier.size(4.dp))
        }
    }
}

private fun hours(seconds: Double): String = when {
    seconds < 90.0 -> "${seconds.toInt()}s"
    seconds < 5400.0 -> "${(seconds / 60.0).toInt()} min"
    else -> "${Math.round(seconds / 360.0) / 10.0} h"
}
