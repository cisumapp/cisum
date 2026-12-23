package aaravgupta.cisum.ui.components

import com.kyant.backdrop.backdrops.layerBackdrop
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
import aaravgupta.cisum.ui.theme.CisumIcons
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import aaravgupta.cisum.ui.theme.Text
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
    val page = com.kyant.backdrop.backdrops.rememberLayerBackdrop()
    Box(modifier.fillMaxSize().background(c.surfaceBackground)) {
        Column(Modifier.fillMaxSize().layerBackdrop(page).background(c.surfaceBackground).statusBarsPadding().padding(top = 54.dp)) {
            if (header != null) header()
            Column(
                Modifier.fillMaxSize().verticalScroll(rememberScrollState(), flingBehavior = IOSFling)
                    .padding(horizontal = 16.dp).padding(top = topInset, bottom = 120.dp),
                verticalArrangement = Arrangement.spacedBy(26.dp),
                content = content,
            )
        }
        androidx.compose.runtime.CompositionLocalProvider(LocalGlassBackdrop provides page) {
            InlineNavigationBar(title, if (leading == null) onBack else null) { trailing?.invoke(this) }
            if (leading != null) Row(Modifier.statusBarsPadding().height(44.dp).padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) { leading() }
        }
    }
}

/** A toolbar text button (Cancel / Save): iOS 26 sets it in its own 44 pt glass capsule. */
@Composable
fun ToolbarButton(text: String, enabled: Boolean = true, bold: Boolean = false, onClick: () -> Unit) = GlassSurface {
    Box(Modifier.height(44.dp).clip(CircleShape).clickable(enabled = enabled, onClick = onClick).padding(horizontal = 16.dp), contentAlignment = Alignment.Center) {
        Text(text, style = IOSFont.body, fontWeight = if (bold) FontWeight.SemiBold else FontWeight.Normal, color = Cisum.colors.textPrimary)
    }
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
fun IconTile(icon: ImageVector, tint: Color, size: Dp = 29.dp, radius: Dp = size * 0.25f, gradient: Boolean = true, symbol: Dp = size * 0.64f) {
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
                .then(if (onClick != null) Modifier.rowClickable(onClick = onClick) else Modifier)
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
    Text(value, style = IOSFont.body, color = Cisum.colors.systemSecondary, textAlign = TextAlign.End)
}

/** The disclosure chevron a `NavigationLink` row draws. */
@Composable
fun FormChevron() = Icon(CisumIcons.ChevronRight, null, tint = Cisum.colors.systemTertiary, modifier = Modifier.offset(x = 3.dp).size(15.5.dp))

/** `NavigationLink { } label: { LabeledContent(...) }`: a chevron row. */
@Composable
fun FormLink(label: String, value: String? = null, separator: Boolean = true, onClick: () -> Unit) = FormRow(separator = separator, onClick = onClick) {
    Text(label, style = IOSFont.body, color = Cisum.colors.textPrimary, modifier = Modifier.weight(1f))
    if (value != null) Text(value, style = IOSFont.body, color = Cisum.colors.systemSecondary)
    FormChevron()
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
                Text(title(selection), style = IOSFont.body, color = Cisum.colors.systemSecondary)
                Icon(CisumIcons.ChevronUpDown, null, tint = Cisum.colors.systemSecondary, modifier = Modifier.size(16.dp))
            }
            CisumMenu(open, { open = false }) {
                options.forEach { option -> CisumMenuItem(title(option), if (option == selection) CisumIcons.Check else null) { open = false; onSelect(option) } }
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
    // iOS 26's slider: a 6 pt track the full width and a 37x24 capsule thumb inside its ends.
    Slider(
        value, { v -> onChange(step?.let { s -> range.start + ((v - range.start) / s).roundToInt() * s } ?: v) },
        modifier, enabled = enabled, valueRange = range, steps = steps.coerceAtLeast(0), colors = colors,
        thumb = { Box(Modifier.size(37.dp, 24.dp).shadow(3.dp, CircleShape).background(Color.White, CircleShape)) },
        track = {
            val at = (value - range.start) / (range.endInclusive - range.start)
            androidx.compose.foundation.Canvas(Modifier.fillMaxWidth().height(6.dp)) {
                // Material lays the track between the thumb's end positions; iOS runs it under them.
                val over = 18.5.dp.toPx()
                val radius = androidx.compose.ui.geometry.CornerRadius(size.height / 2)
                val start = androidx.compose.ui.geometry.Offset(-over, 0f)
                drawRoundRect(c.fillStrong, start, androidx.compose.ui.geometry.Size(size.width + over * 2, size.height), radius)
                drawRoundRect(c.accentFill, start, androidx.compose.ui.geometry.Size(over + size.width * at, size.height), radius)
            }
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
        if (separator) HorizontalDivider(Modifier.padding(horizontal = 16.dp), thickness = 0.5.dp, color = Cisum.colors.separatorLine)
        Column(Modifier.padding(horizontal = 16.dp, vertical = 13.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(Modifier.height(27.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(label, style = IOSFont.body, color = Cisum.colors.textPrimary, modifier = Modifier.weight(1f))
                Text(value, style = IOSFont.body.copy(fontFeatureSettings = "tnum"), color = Cisum.colors.textPrimary)
            }
            Box(Modifier.height(26.dp), contentAlignment = Alignment.Center) { CisumSlider(current, range, onChange, step = step) }
        }
    }
}
