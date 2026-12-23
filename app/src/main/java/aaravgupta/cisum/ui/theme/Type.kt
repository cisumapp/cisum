package aaravgupta.cisum.ui.theme

import aaravgupta.cisum.R
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.Typography
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.ExperimentalTextApi
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.isSpecified
import androidx.compose.ui.unit.sp

/**
 * Inter (OFL, assets/licenses) stands in for SF Pro, which may not ship on Android. Like SF it has
 * an optical size axis: the text cut below 20, the display cut above.
 */
@OptIn(ExperimentalTextApi::class)
private fun inter(opticalSize: Float) = FontFamily(
    listOf(400, 500, 600, 700, 800, 900).map {
        Font(R.font.inter, FontWeight(it), variationSettings = FontVariation.Settings(FontVariation.weight(it), FontVariation.Setting("opsz", opticalSize)))
    },
)

private val InterText = inter(16f)
private val InterDisplay = inter(28f)

/** Tracking, in em, that gives Inter SF Pro's advance widths: measured with CoreText per size and weight. */
private val trackingSizes = floatArrayOf(10f, 11f, 12f, 13f, 15f, 16f, 17f, 20f, 22f, 24f, 28f, 30f, 34f)
private val tracking = mapOf(
    400 to floatArrayOf(.0079f, .0020f, -.0038f, -.0097f, -.0171f, -.0187f, -.0223f, -.0262f, -.0279f, -.0257f, -.0163f, -.0122f, -.0095f),
    500 to floatArrayOf(.0152f, .0094f, .0035f, -.0024f, -.0100f, -.0119f, -.0156f, -.0199f, -.0214f, -.0191f, -.0104f, -.0067f, -.0044f),
    600 to floatArrayOf(.0193f, .0135f, .0076f, .0018f, -.0062f, -.0082f, -.0122f, -.0168f, -.0185f, -.0162f, -.0081f, -.0049f, -.0032f),
    700 to floatArrayOf(.0267f, .0208f, .0150f, .0091f, .0009f, -.0014f, -.0056f, -.0104f, -.0120f, -.0096f, -.0021f, .0006f, .0018f),
)

/** A SwiftUI `.system(size:weight:)` font. */
fun sf(size: Float, weight: FontWeight = FontWeight.Normal): TextStyle {
    val row = tracking.getValue(weight.weight.coerceIn(400, 700) / 100 * 100)
    val i = trackingSizes.indexOfLast { it <= size }.coerceIn(0, trackingSizes.size - 2)
    val t = ((size - trackingSizes[i]) / (trackingSizes[i + 1] - trackingSizes[i])).coerceIn(0f, 1f)
    return TextStyle(
        fontFamily = if (size < 20f) InterText else InterDisplay,
        fontSize = size.sp,
        fontWeight = weight,
        letterSpacing = (row[i] + (row[i + 1] - row[i]) * t).em,
        // SF Pro's own line: 1.193 of the size.
        lineHeight = 1.193.em,
        lineHeightStyle = LineHeightStyle(LineHeightStyle.Alignment.Center, LineHeightStyle.Trim.None),
    )
}

/** SwiftUI's Dynamic Type sizes (iOS "Large" default), so `.font(.caption)` etc. port by name. */
object IOSFont {
    val largeTitle = sf(34f, FontWeight.Bold)
    val title = sf(28f)
    val title2 = sf(22f)
    val title3 = sf(20f)
    val headline = sf(17f, FontWeight.SemiBold)
    val body = sf(17f)
    val callout = sf(16f)
    val subheadline = sf(15f)
    val footnote = sf(13f)
    val caption = sf(12f)
    val caption2 = sf(11f)
}

/**
 * Material's Text set in the system font as iOS sets it: whatever size and weight a call ends up
 * with, it takes that pair's cut and tracking.
 */
@Composable
fun Text(
    text: AnnotatedString,
    modifier: Modifier = Modifier,
    color: Color = Color.Unspecified,
    fontSize: TextUnit = TextUnit.Unspecified,
    fontWeight: FontWeight? = null,
    fontFamily: FontFamily? = null,
    textAlign: TextAlign? = null,
    lineHeight: TextUnit = TextUnit.Unspecified,
    overflow: TextOverflow = TextOverflow.Clip,
    softWrap: Boolean = true,
    maxLines: Int = Int.MAX_VALUE,
    minLines: Int = 1,
    onTextLayout: (TextLayoutResult) -> Unit = {},
    style: TextStyle = LocalTextStyle.current,
) {
    val size = if (fontSize.isSpecified && fontSize.isSp) fontSize else if (style.fontSize.isSpecified) style.fontSize else 17.sp
    val face = sf(size.value, fontWeight ?: style.fontWeight ?: FontWeight.Normal)
    androidx.compose.material3.Text(
        text, modifier, color,
        textAlign = textAlign, overflow = overflow, softWrap = softWrap, maxLines = maxLines, minLines = minLines, onTextLayout = onTextLayout,
        style = style.merge(if (fontFamily == null) face else face.copy(fontFamily = fontFamily, letterSpacing = TextUnit.Unspecified)).merge(TextStyle(lineHeight = if (lineHeight.isSpecified) lineHeight else face.lineHeight)),
    )
}

@Composable
fun Text(
    text: String,
    modifier: Modifier = Modifier,
    color: Color = Color.Unspecified,
    fontSize: TextUnit = TextUnit.Unspecified,
    fontWeight: FontWeight? = null,
    fontFamily: FontFamily? = null,
    textAlign: TextAlign? = null,
    lineHeight: TextUnit = TextUnit.Unspecified,
    overflow: TextOverflow = TextOverflow.Clip,
    softWrap: Boolean = true,
    maxLines: Int = Int.MAX_VALUE,
    minLines: Int = 1,
    onTextLayout: (TextLayoutResult) -> Unit = {},
    style: TextStyle = LocalTextStyle.current,
) = Text(AnnotatedString(text), modifier, color, fontSize, fontWeight, fontFamily, textAlign, lineHeight, overflow, softWrap, maxLines, minLines, onTextLayout, style)

val Typography = Typography(
    bodyLarge = IOSFont.body,
    bodyMedium = IOSFont.subheadline,
    bodySmall = IOSFont.caption,
    titleLarge = IOSFont.title2,
    titleMedium = IOSFont.headline,
    labelLarge = IOSFont.body,
    labelMedium = IOSFont.caption,
    labelSmall = IOSFont.caption2,
    headlineSmall = IOSFont.headline,
)
