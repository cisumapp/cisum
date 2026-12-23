package aaravgupta.cisum.ui.components

import android.content.Context
import android.graphics.Bitmap
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.core.graphics.drawable.toBitmap
import androidx.core.graphics.scale
import coil.imageLoader
import coil.request.ImageRequest
import coil.request.SuccessResult
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.abs

/**
 * Aesthetics/ImageColorExtractor.swift, ported as is: iTunes-style colours from a 36×36 thumbnail.
 * The background is the dominant colour of the edge pixels; title and songs are the top two other
 * colours, kept legible against it (W3C contrast).
 */
data class ImageColorPalette(
    val dominant: Color,
    val background: Color,
    val title: Color,
    val songs: Color,
)

private data class RGB(val r: Float, val g: Float, val b: Float)
private class Bucket(var r: Float, var g: Float, var b: Float, var weight: Int) {
    val mean get() = RGB(r / weight, g / weight, b / weight)
}
private class WPixel(val r: Float, val g: Float, val b: Float, val weight: Int)

object ImageColorExtractor {
    private val cache = object : LinkedHashMap<String, ImageColorPalette>(128, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, ImageColorPalette>?) = size > 128
    }

    /** `paletteURL(from:)`: ask YouTube's image server for a 72 px copy (≈3 KB) instead of the full cover. */
    fun paletteUrl(url: String, px: Int = 72): String = when {
        Regex("""w\d+-h\d+""").containsMatchIn(url) -> url.replace(Regex("""w\d+-h\d+"""), "w$px-h$px")
        Regex("""(?<==)s\d+""").containsMatchIn(url) -> url.replace(Regex("""(?<==)s\d+"""), "s$px")
        else -> url
    }

    suspend fun palette(context: Context, url: String, isDark: Boolean = true): ImageColorPalette? {
        val key = "$url|$isDark"
        synchronized(cache) { cache[key] }?.let { return it }
        val result = context.imageLoader.execute(
            ImageRequest.Builder(context).data(paletteUrl(url)).size(72).allowHardware(false).build()
        ) as? SuccessResult ?: return null
        return withContext(Dispatchers.Default) {
            compute(result.drawable.toBitmap(), isDark)
        }?.also { synchronized(cache) { cache[key] = it } }
    }

    fun compute(image: Bitmap, isDark: Boolean, side: Int = 36): ImageColorPalette? {
        val thumb = image.scale(side, side)
        val w = side; val h = side
        if (w - 2 <= 1 || h - 2 <= 1) return null
        val px = IntArray(w * h).also { thumb.getPixels(it, 0, w, 0, 0, w, h) }

        val all = tally((1 until h - 1).flatMap { row -> (1 until w - 1).map { col -> px[row * w + col] } })
        val r0 = 1; val r1 = h - 2; val c0 = 1; val c1 = w - 2
        val edge = tally(
            (c0..c1).flatMap { listOf(px[r0 * w + it], px[r1 * w + it]) } +
                (r0 + 1 until r1).flatMap { listOf(px[it * w + c0], px[it * w + c1]) }
        )
        if (all.isEmpty()) return null

        val tSq = 0.1f * 0.1f; val divSq = 0.2f * 0.2f; val conSq = 0.5f * 0.5f
        val dom = dominant(all, tSq, 1, divSq).firstOrNull() ?: return null
        val bg = dominant(edge, tSq, 1, divSq).firstOrNull() ?: dom
        val hilites = dominant(all, tSq, 2, divSq, bg, conSq)
        val title = hilites.getOrNull(0) ?: contrasting(bg)
        val songs = hilites.getOrNull(1)?.color() ?: title.color().copy(alpha = 0.7f)
        val bgColor = bg.color()
        return ImageColorPalette(
            dominant = regulated(dom.color(), isDark),
            background = bgColor,
            title = readableHighlight(title.color(), bgColor, isDark),
            songs = readableHighlight(songs, bgColor, isDark),
        )
    }

    /** Six bits a channel, deduplicated, exact means kept. Transparent pixels are skipped. */
    private fun tally(pixels: List<Int>): List<WPixel> {
        val bins = HashMap<Int, FloatArray>()
        for (p in pixels) {
            if (android.graphics.Color.alpha(p) == 0) continue
            val r = android.graphics.Color.red(p); val g = android.graphics.Color.green(p); val b = android.graphics.Color.blue(p)
            val key = (r shr 2) shl 12 or ((g shr 2) shl 6) or (b shr 2)
            val bin = bins.getOrPut(key) { FloatArray(4) }
            bin[0] += r / 255f; bin[1] += g / 255f; bin[2] += b / 255f; bin[3] += 1f
        }
        return bins.values.map { WPixel(it[0] / it[3], it[1] / it[3], it[2] / it[3], it[3].toInt()) }
    }

    private fun dominant(pixels: List<WPixel>, tSq: Float, n: Int, divSq: Float, filter: RGB? = null, filterSq: Float = 0.25f): List<RGB> {
        var buckets = ArrayList<Bucket>(32)
        for (p in pixels) {
            val c = RGB(p.r, p.g, p.b)
            val hit = buckets.firstOrNull { yuvDistSq(c, it.mean) < tSq }
            if (hit != null) { hit.r += p.r * p.weight; hit.g += p.g * p.weight; hit.b += p.b * p.weight; hit.weight += p.weight }
            else buckets += Bucket(p.r * p.weight, p.g * p.weight, p.b * p.weight, p.weight)
        }
        if (filter != null) buckets = ArrayList(buckets.filter { yuvDistSq(it.mean, filter) > filterSq })
        buckets.sortByDescending { it.weight } // stable, as Swift's sort is in practice for ties here
        val out = ArrayList<RGB>()
        var prev: RGB? = null
        for (b in buckets) {
            if (out.size >= n) break
            val m = b.mean
            if (prev != null && yuvDistSq(m, prev) < divSq) continue
            out += m; prev = m
        }
        return out
    }

    private fun yuvDistSq(a: RGB, b: RGB): Float {
        val dr = a.r - b.r; val dg = a.g - b.g; val db = a.b - b.b
        val dy = 0.299f * dr + 0.587f * dg + 0.114f * db
        val du = -0.14713f * dr - 0.28886f * dg + 0.436f * db
        val dv = 0.615f * dr - 0.51499f * dg - 0.10001f * db
        return dy * dy + du * du + dv * dv
    }

    private fun contrasting(c: RGB) = if (c.r * 299 + c.g * 587 + c.b * 114 > 500) RGB(0f, 0f, 0f) else RGB(1f, 1f, 1f)
    private fun RGB.color() = Color(r, g, b)

    /** W3C YIQ brightness, 0–255. */
    fun perceivedBrightness(c: Color) = (c.red * 299 + c.green * 587 + c.blue * 114) / 1000 * 255

    private fun colorDifference(a: Color, b: Color) = (abs(a.red - b.red) + abs(a.green - b.green) + abs(a.blue - b.blue)) * 255

    fun meetsW3CContrast(a: Color, b: Color) =
        abs(perceivedBrightness(a) - perceivedBrightness(b)) > 125 && colorDifference(a, b) > 500

    fun w3cTextColor(bg: Color) = if (perceivedBrightness(bg) > 125) Color.Black else Color.White

    /** `cisumRegulatedForInterfaceStyle`: at least 0.42 brightness in dark mode, at most 0.64 in light. */
    private fun regulated(c: Color, isDark: Boolean): Color {
        val hsv = FloatArray(3).also { android.graphics.Color.colorToHSV(c.toArgb(), it) }
        val target = if (isDark) maxOf(hsv[2], 0.42f) else minOf(hsv[2], 0.64f)
        if (target == hsv[2]) return c
        return Color(android.graphics.Color.HSVToColor((c.alpha * 255).toInt(), floatArrayOf(hsv[0], maxOf(hsv[1], 0.18f), target)))
    }

    private fun readableHighlight(c: Color, bg: Color, isDark: Boolean): Color {
        val r = regulated(c, isDark)
        return if (meetsW3CContrast(r, bg)) r else w3cTextColor(bg)
    }
}

/** `Color.safeTextColor(over:)`. */
fun Color.safeTextColor(background: Color): Color =
    if (ImageColorExtractor.meetsW3CContrast(this, background)) this else ImageColorExtractor.w3cTextColor(background)

/** `.legibleForeground` for text on [background]: the palette's inks where they read on it, else the brand's. */
class PageInk(background: Color, palette: ImageColorPalette? = null) {
    private val brand = if (ImageColorExtractor.perceivedBrightness(background) > 125) Color(0xFF151515) else Color(0xFFF7F4EC)
    val primary = palette?.title?.safeTextColor(background) ?: brand
    val secondary = palette?.songs?.safeTextColor(background)?.copy(alpha = 0.8f) ?: brand.copy(alpha = 0.7f)
    val accent = palette?.dominant?.safeTextColor(background) ?: brand
}

/** The palette for [url] in the app's current scheme (iOS resolves its dynamic colours per trait), or null while it loads. */
@Composable
fun rememberPalette(url: String?, isDark: Boolean = aaravgupta.cisum.ui.theme.Cisum.colors.isDark): ImageColorPalette? {
    val context = LocalContext.current
    var palette by remember(url) { mutableStateOf<ImageColorPalette?>(null) }
    LaunchedEffect(url, isDark) { palette = url?.let { ImageColorExtractor.palette(context, it, isDark) } }
    return palette
}
