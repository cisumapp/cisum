package aaravgupta.cisum.ui.components

import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBackIosNew
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.UnfoldMore
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.foundation.layout.height
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.Dp
import kotlin.math.roundToInt

/**
 * SwiftUI's `Form` as iOS 26 draws it in cisum: inset grouped cards (26 radius) on
 * `surfaceBackground`, rows at least 52 tall, separators inset to the text on both sides.
 * `topInset` is List's top content margin; Settings passes 0 (its hidden search field eats it).
 */
@Composable
fun FormScreen(
    title: String,
    onBack: (() -> Unit)?,
    modifier: Modifier = Modifier,
    topInset: Dp = 35.dp,
    leading: (@Composable RowScope.() -> Unit)? = null,
    trailing: (@Composable RowScope.() -> Unit)? = null,
    header: (@Composable ColumnScope.() -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    val c = Cisum.colors
    Column(modifier.fillMaxSize().background(c.surfaceBackground).statusBarsPadding()) {
        // Inline navigation title, the back button a 44 glass circle as on iOS 26.
        Box(Modifier.fillMaxWidth().height(54.dp).padding(horizontal = 16.dp)) {
            Row(Modifier.align(Alignment.CenterStart), verticalAlignment = Alignment.CenterVertically) {
                if (leading != null) leading()
                else if (onBack != null) GlassSurface(Modifier.size(44.dp), CircleShape) {
                    Box(Modifier.fillMaxSize().clickable(onClick = onBack), contentAlignment = Alignment.Center) {
                        Icon(Icons.Filled.ArrowBackIosNew, "Back", tint = c.textPrimary, modifier = Modifier.size(20.dp))
                    }
                }
            }
            Text(title, style = IOSFont.headline, color = c.textPrimary, modifier = Modifier.align(Alignment.Center))
            if (trailing != null) Row(Modifier.align(Alignment.CenterEnd), verticalAlignment = Alignment.CenterVertically) { trailing() }
        }
        if (header != null) header()
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp).padding(top = topInset, bottom = 120.dp),
            verticalArrangement = Arrangement.spacedBy(26.dp),
            content = content,
        )
    }
}

/** A toolbar text button (Cancel / Save), in the link colour, dimmed when disabled. */
@Composable
fun ToolbarButton(text: String, enabled: Boolean = true, bold: Boolean = false, onClick: () -> Unit) {
    val c = Cisum.colors
    Text(
        text,
        style = IOSFont.body,
        fontWeight = if (bold) FontWeight.SemiBold else FontWeight.Normal,
        color = if (enabled) c.textLink else c.textTertiary,
        modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable(enabled = enabled, onClick = onClick).padding(horizontal = 10.dp, vertical = 8.dp),
    )
}

@Composable
fun FormSection(
    header: String? = null,
    footer: String? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    val c = Cisum.colors
    Column(Modifier.fillMaxWidth()) {
        if (header != null) Text(header, style = IOSFont.headline, color = c.textPrimary, modifier = Modifier.padding(start = 16.dp, bottom = 8.dp))
        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(26.dp)).background(LocalFormRowColor.current ?: c.formRow), content = content)
        // iOS spaces sections 36 apart, 26 after a footer.
        if (footer != null) Text(
            footer, style = IOSFont.footnote, color = c.textPrimary,
            modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 8.dp),
        ) else Spacer(Modifier.height(10.dp))
    }
}

/** Rows take the system's grouped white; Profile's List overrides it with `surfaceRaised`. */
val LocalFormRowColor = androidx.compose.runtime.compositionLocalOf<Color?> { null }
private val aaravgupta.cisum.ui.theme.CisumColors.formRow: Color
    get() = if (isDark) Color(0xFF1C1C1E) else Color.White

/**
 * The Settings app's tinted square: a white symbol on the colour, top-lit when [gradient]
 * (SwiftUI's `Color.gradient`).
 */
@Composable
fun IconTile(icon: ImageVector, tint: Color, size: Dp = 29.dp, radius: Dp = size * 0.25f, gradient: Boolean = true, symbol: Dp = size * 0.52f) {
    val bg = if (gradient) Brush.verticalGradient(listOf(lerp(tint, Color.White, 0.15f), tint)) else SolidColor(tint)
    Box(Modifier.size(size).clip(RoundedCornerShape(radius)).background(bg), contentAlignment = Alignment.Center) {
        Icon(icon, null, tint = Color.White, modifier = Modifier.size(symbol))
    }
}

/** One row. Rows after the first in a section draw the inset separator above themselves. */
@Composable
fun FormRow(
    modifier: Modifier = Modifier,
    separator: Boolean = true,
    onClick: (() -> Unit)? = null,
    separatorInset: Dp = 16.dp,
    minHeight: Dp = 52.dp,
    content: @Composable RowScope.() -> Unit,
) {
    Column {
        if (separator) HorizontalDivider(Modifier.padding(start = separatorInset, end = 16.dp), thickness = 0.5.dp, color = Cisum.colors.separatorLine)
        Row(
            modifier
                .fillMaxWidth()
                .then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
                .heightIn(min = minHeight)
                .padding(horizontal = 16.dp, vertical = 11.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            content = content,
        )
    }
}

/** `LabeledContent(label, value:)`. */
@Composable
fun FormLabeled(label: String, value: String, separator: Boolean = true) = FormRow(separator = separator) {
    Text(label, style = IOSFont.body, color = Cisum.colors.textPrimary, modifier = Modifier.weight(1f))
    Text(value, style = IOSFont.body, color = Cisum.colors.textSecondary, textAlign = TextAlign.End)
}

/** `NavigationLink { } label: { LabeledContent(...) }`: a chevron row. */
@Composable
fun FormLink(label: String, value: String? = null, separator: Boolean = true, onClick: () -> Unit) = FormRow(separator = separator, onClick = onClick) {
    Text(label, style = IOSFont.body, color = Cisum.colors.textPrimary, modifier = Modifier.weight(1f))
    if (value != null) Text(value, style = IOSFont.body, color = Cisum.colors.textSecondary)
    Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = Cisum.colors.textTertiary, modifier = Modifier.size(20.dp))
}

@Composable
fun FormToggle(label: String, checked: Boolean, separator: Boolean = true, onChange: (Boolean) -> Unit) =
    FormRow(separator = separator, onClick = { onChange(!checked) }) {
        Text(label, style = IOSFont.body, color = Cisum.colors.textPrimary, modifier = Modifier.weight(1f))
        IOSToggle(checked)
    }

/** iOS 26's switch: a 62x28 capsule with a 37x24 capsule thumb; on takes cisum's grey tint. */
@Composable
fun IOSToggle(checked: Boolean) {
    val x by androidx.compose.animation.core.animateDpAsState(if (checked) 23.dp else 2.dp, IOSMotion.spring(0.3, 0.8), label = "thumb")
    val track by androidx.compose.animation.animateColorAsState(if (checked) Color(0xFF8E8E93) else Cisum.colors.fillStrong, label = "track")
    Box(Modifier.size(62.dp, 28.dp).clip(CircleShape).background(track)) {
        Box(Modifier.offset(x = x, y = 2.dp).size(37.dp, 24.dp).shadow(2.dp, CircleShape).background(Color.White, CircleShape))
    }
}

/** `Picker` in a Form: the label, the current choice, and a menu of the choices. */
@Composable
fun <T> FormPicker(label: String, selection: T, options: List<T>, title: (T) -> String, separator: Boolean = true, onSelect: (T) -> Unit) {
    var open by remember { mutableStateOf(false) }
    FormRow(separator = separator, onClick = { open = true }) {
        Text(label, style = IOSFont.body, color = Cisum.colors.textPrimary, modifier = Modifier.weight(1f))
        Box {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(title(selection), style = IOSFont.body, color = Cisum.colors.textSecondary)
                Icon(Icons.Default.UnfoldMore, null, tint = Cisum.colors.textSecondary, modifier = Modifier.size(16.dp))
            }
            DropdownMenu(open, { open = false }, containerColor = Cisum.colors.surfaceElevated) {
                options.forEach { option ->
                    DropdownMenuItem(
                        text = { Text(title(option), color = Cisum.colors.textPrimary) },
                        leadingIcon = { if (option == selection) Icon(Icons.Default.Check, null, tint = Cisum.colors.textPrimary) else Spacer(Modifier.width(24.dp)) },
                        onClick = { open = false; onSelect(option) },
                    )
                }
            }
        }
    }
}

@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
/** `CisumSlider(value:in:step:)`: the brand-tinted slider. Snaps to whole steps when `step` is given. */
@Composable
fun CisumSlider(
    value: Float,
    range: ClosedFloatingPointRange<Float>,
    onChange: (Float) -> Unit,
    modifier: Modifier = Modifier,
    step: Float? = null,
    enabled: Boolean = true,
) {
    val c = Cisum.colors
    val steps = step?.let { ((range.endInclusive - range.start) / it).roundToInt() - 1 } ?: 0
    val colors = SliderDefaults.colors(
        thumbColor = Color.White, activeTrackColor = c.accentFill, inactiveTrackColor = c.fillStrong,
        activeTickColor = Color.Transparent, inactiveTickColor = Color.Transparent,
    )
    // UISlider's look: a 4 dp track with no gap and no stop dot, a 28 dp white thumb with a soft shadow.
    Slider(
        value, { v -> onChange(step?.let { s -> range.start + ((v - range.start) / s).roundToInt() * s } ?: v) },
        modifier, enabled = enabled, valueRange = range, steps = steps.coerceAtLeast(0), colors = colors,
        thumb = {
            androidx.compose.foundation.layout.Box(
                Modifier.size(28.dp).shadow(3.dp, androidx.compose.foundation.shape.CircleShape)
                    .background(Color.White, androidx.compose.foundation.shape.CircleShape),
            )
        },
        track = { state ->
            SliderDefaults.Track(
                state, Modifier.height(4.dp), enabled = enabled, colors = colors,
                drawStopIndicator = null, thumbTrackGapSize = 0.dp,
            )
        },
    )
}

/** A slider row with its label and value above it, as Settings lays out `LabeledContent` + slider. */
@Composable
fun FormSlider(
    label: String,
    value: String,
    current: Float,
    range: ClosedFloatingPointRange<Float>,
    step: Float? = null,
    separator: Boolean = true,
    onChange: (Float) -> Unit,
) {
    Column {
        FormLabeled(label, value, separator)
        Box(Modifier.padding(horizontal = 16.dp).padding(bottom = 4.dp)) { CisumSlider(current, range, onChange, step = step) }
    }
}
