package com.steroidos.cinema.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

/**
 * An editor's palette, not an app's.
 *
 * A colourist cannot judge an image against a bright chrome, so everything
 * around the viewer is near-black and desaturated, and saturated colour is
 * reserved for things that carry meaning: role colours on clips, the playhead,
 * a selection. This is dark-only on purpose — a light grading surface would
 * misrepresent what the user is looking at.
 */
object Ink {
    val Void = Color(0xFF07080A)        // behind the viewer
    val Panel = Color(0xFF0B0D10)       // chrome
    val PanelHigh = Color(0xFF14181D)   // raised chrome
    val Line = Color(0xFF232931)
    val Text = Color(0xFFE7EBF0)
    val TextDim = Color(0xFF8A94A2)
    val Accent = Color(0xFF5AC8FA)
    val Playhead = Color(0xFFFF4D4D)
    val Selection = Color(0xFFFFD166)
    val Warn = Color(0xFFFFB020)

    // Role colours, following the convention editors already read at a glance.
    val Video = Color(0xFF3E7BFA)
    val Title = Color(0xFF9B6BFF)
    val Audio = Color(0xFF2FBF71)
    val Gap = Color(0xFF2A3038)
    val Missing = Color(0xFF8A3B3B)
}

private val scheme = darkColorScheme(
    primary = Ink.Accent,
    onPrimary = Ink.Void,
    background = Ink.Panel,
    onBackground = Ink.Text,
    surface = Ink.PanelHigh,
    onSurface = Ink.Text,
    surfaceVariant = Ink.Line,
    onSurfaceVariant = Ink.TextDim,
    error = Ink.Playhead,
)

/** Timecode and durations are monospaced, so digits stop shifting as they run. */
val MonoDigits = TextStyle(
    fontFamily = FontFamily.Monospace,
    fontWeight = FontWeight.Medium,
    fontSize = 13.sp,
    letterSpacing = 0.sp,
)

@Composable
fun CinemaTheme(content: @Composable () -> Unit) {
    @Suppress("UNUSED_EXPRESSION") isSystemInDarkTheme()   // deliberately ignored
    MaterialTheme(
        colorScheme = scheme,
        typography = Typography(),
        content = content,
    )
}
