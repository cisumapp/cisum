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
import androidx.compose.material.icons.automirrored.filled.ArrowBackIos
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.UnfoldMore
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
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
import kotlin.math.roundToInt

/**
 * SwiftUI's `Form` as cisum draws it (`.listRowBackground(.surfaceRaised)` on `surfaceBackground`):
 * inset grouped sections, rows at least 44 tall, separators inset to the text.
 */
@Composable
fun FormScreen(
    title: String,
    onBack: (() -> Unit)?,
    modifier: Modifier = Modifier,
    leading: (@Composable RowScope.() -> Unit)? = null,
    trailing: (@Composable RowScope.() -> Unit)? = null,
    header: (@Composable ColumnScope.() -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    val c = Cisum.colors
    Column(modifier.fillMaxSize().background(c.surfaceBackground).statusBarsPadding()) {
        // Inline navigation title with a back chevron, as `.navigationBarTitleDisplayMode(.inline)`.
        Box(Modifier.fillMaxWidth().heightIn(min = 44.dp).padding(horizontal = 8.dp)) {
            Row(Modifier.align(Alignment.CenterStart), verticalAlignment = Alignment.CenterVertically) {
                if (leading != null) leading()
                else if (onBack != null) Row(
                    Modifier.clip(RoundedCornerShape(8.dp)).clickable(onClick = onBack).padding(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(Icons.AutoMirrored.Filled.ArrowBackIos, "Back", tint = c.textLink, modifier = Modifier.size(18.dp))
                }
            }
            Text(title, style = IOSFont.headline, color = c.textPrimary, modifier = Modifier.align(Alignment.Center))
            if (trailing != null) Row(Modifier.align(Alignment.CenterEnd), verticalAlignment = Alignment.CenterVertically) { trailing() }
        }
        if (header != null) header()
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(bottom = 120.dp),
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
    Column(Modifier.fillMaxWidth().padding(top = if (header == null) 24.dp else 20.dp)) {
        if (header != null) Text(
            header.uppercase(), style = IOSFont.footnote, color = c.textSecondary,
            modifier = Modifier.padding(start = 16.dp, bottom = 7.dp),
        )
        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(c.surfaceRaised), content = content)
        if (footer != null) Text(
            footer, style = IOSFont.footnote, color = c.textSecondary,
            modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 7.dp),
        )
    }
}

/** One row. Rows after the first in a section draw the inset separator above themselves. */
@Composable
fun FormRow(
    modifier: Modifier = Modifier,
    separator: Boolean = true,
    onClick: (() -> Unit)? = null,
    content: @Composable RowScope.() -> Unit,
) {
    Column {
        if (separator) HorizontalDivider(Modifier.padding(start = 16.dp), thickness = 0.5.dp, color = Cisum.colors.separatorLine)
        Row(
            modifier
                .fillMaxWidth()
                .then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
                .heightIn(min = 44.dp)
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
        Switch(
            checked, onChange,
            colors = SwitchDefaults.colors(
                checkedTrackColor = Color(0xFF34C759), checkedThumbColor = Color.White, checkedBorderColor = Color.Transparent,
                uncheckedTrackColor = Cisum.colors.fillStrong, uncheckedThumbColor = Color.White, uncheckedBorderColor = Color.Transparent,
            ),
        )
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
