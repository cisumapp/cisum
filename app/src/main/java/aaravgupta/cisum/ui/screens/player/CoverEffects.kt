package aaravgupta.cisum.ui.screens.player

import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RenderEffect
import android.graphics.RuntimeShader
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.compose.foundation.background
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asComposeRenderEffect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.DpSize
import kotlinx.coroutines.android.awaitFrame
import kotlinx.coroutines.delay

/*
 * Aesthetics/UI/Shaders: CoverMotion.metal and ASCIIArt.metal, ported to AGSL line for line.
 * AGSL needs Android 13 (API 33). On 12 and 12L the cover shows still, with no ASCII.
 */

private const val COVER_MOTION = """
uniform shader content;
uniform float time;
uniform float grain;
uniform float density;
uniform float4 bounds;

const float kLoop = 20.0;
const float kBreaths = 4.0;
const float kTau = 6.2831853;

float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

half4 main(float2 position) {
    // coverBreath: swell away from a point low in the frame, sink a hair with each breath.
    float breath = 0.5 - 0.5 * cos(kTau * kBreaths * time / kLoop);
    float2 pivot = bounds.xy + bounds.zw * float2(0.5, 0.75);
    float scale = 1.0 + 0.011 * breath;
    float2 source = pivot + (position - pivot) / scale;
    source.y += bounds.w * (3.5 / 759.0) * breath;
    half4 color = content.eval(source);

    // coverLight: warm and cool light breathe in turn; grain over what is lit.
    half alpha = max(color.a, 0.001);
    half3 rgb = color.rgb / alpha;
    half pulse = half(0.16 * sin(kTau * 2.0 * time / kLoop));
    half warm = saturate((rgb.r - rgb.b) * 3.0);
    half cool = saturate((rgb.b - rgb.r) * 3.0);
    rgb *= 1.0 + pulse * warm - pulse * cool;

    float frame = floor(time * 12.0);
    frame = frame - 24.0 * floor(frame / 24.0);
    // Blocks of 3 points, as iOS: position is in pixels here.
    half noise = half(hash21(floor(position / (3.0 * density)) + frame * 17.0) - 0.5);
    half lit = step(0.08, max(rgb.r, max(rgb.g, rgb.b)));
    rgb += noise * half(grain) * lit;
    return half4(saturate(rgb) * alpha, color.a);
}
"""

private const val ASCII_ART = """
uniform shader content;
uniform shader atlas;
uniform float2 cell;
uniform float2 atlasSize;
uniform float rampCount;
uniform float edgeThreshold;
uniform float4 bounds;

half lumaAt(float2 p) { return saturate(dot(content.eval(p).rgb, half3(0.2126, 0.7152, 0.0722))); }

half4 main(float2 position) {
    float2 grid = position / cell;
    float2 local = fract(grid);
    float2 centre = (floor(grid) + 0.5) * cell;
    half4 source = content.eval(centre);
    half luma = saturate(dot(source.rgb, half3(0.2126, 0.7152, 0.0722)));
    float glyph = min(floor(float(luma) * rampCount), rampCount - 1.0);

    if (edgeThreshold > 0.0) {
        float2 lo = bounds.xy + 0.5 * cell;
        float2 hi = bounds.xy + bounds.zw - 0.5 * cell;
        float2 right = clamp(centre + float2(cell.x, 0), lo, hi);
        float2 left = clamp(centre - float2(cell.x, 0), lo, hi);
        float2 down = clamp(centre + float2(0, cell.y), lo, hi);
        float2 up = clamp(centre - float2(0, cell.y), lo, hi);
        float gx = float(lumaAt(right) - lumaAt(left));
        float gy = float(lumaAt(down) - lumaAt(up));
        if (length(float2(gx, gy)) > edgeThreshold && glyph > 0.0) {
            float angle = atan(abs(gy), abs(gx));
            float line;
            if (angle < 3.14159265 / 8.0) { line = 0.0; }
            else if (angle > 3.0 * 3.14159265 / 8.0) { line = 2.0; }
            else { line = gx * gy > 0.0 ? 1.0 : 3.0; }
            glyph = rampCount + line;
        }
    }

    float glyphCount = rampCount + 4.0;
    half coverage = atlas.eval(float2((glyph + local.x) / glyphCount, local.y) * atlasSize).a;

    half3 tint = source.rgb / max(source.a, 0.001);
    tint /= max(max(tint.r, max(tint.g, tint.b)), 0.001);
    return half4(tint, 1.0) * (coverage * source.a);
}
"""

/** ASCIIGlyphAtlas.defaultRamp, then the line glyphs the shader indexes after it. */
private const val RAMP = " .:-=+*#%@"
private const val LINE_GLYPHS = "|/-\\"

/** The glyph strip, white on clear, rendered at 3× so glyphs stay crisp when stretched. */
private val atlasCache = HashMap<String, Bitmap>()

private fun glyphAtlas(cellW: Float, cellH: Float): Bitmap = atlasCache.getOrPut("${cellW}x$cellH") {
    val glyphs = RAMP + LINE_GLYPHS
    val scale = 3f
    val w = (cellW * scale).toInt().coerceAtLeast(1)
    val h = (cellH * scale).toInt().coerceAtLeast(1)
    val bitmap = Bitmap.createBitmap(w * glyphs.length, h, Bitmap.Config.ARGB_8888)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = android.graphics.Color.WHITE
        typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
        textSize = h * 0.8f
        textAlign = Paint.Align.CENTER
    }
    val canvas = Canvas(bitmap)
    val baseline = h / 2f - (paint.descent() + paint.ascent()) / 2f
    glyphs.forEachIndexed { i, ch -> canvas.drawText(ch.toString(), w * i + w / 2f, baseline, paint) }
    bitmap
}

/**
 * `.coverMotion()` then `.asciiArt()`, as CoverHero applies them. The clock runs at 20 fps (the
 * TimelineView's `minimumInterval: 1/20`) and is read only in the draw phase. A speed change
 * carries on from the phase reached, so the picture never jumps.
 */
@Composable
fun Modifier.coverEffects(
    motion: Boolean,
    paused: Boolean,
    grain: Double,
    speed: Double,
    ascii: Boolean,
    asciiCell: DpSize,
): Modifier {
    if (Build.VERSION.SDK_INT < 33) return this
    val phase = remember { mutableFloatStateOf(0f) }
    val currentSpeed by rememberUpdatedState(speed)
    LaunchedEffect(motion, paused) {
        if (!motion || paused) return@LaunchedEffect
        var last = awaitFrame()
        while (true) {
            delay(50)
            val now = awaitFrame()
            phase.floatValue = ((phase.floatValue + (now - last) / 1e9 * currentSpeed) % 20.0).toFloat()
            last = now
        }
    }
    val density = LocalDensity.current
    val cellW = with(density) { asciiCell.width.toPx() }
    val cellH = with(density) { asciiCell.height.toPx() }
    val shaders = remember { Shaders() }
    return this
        .then(if (ascii) Modifier.background(Color.Black) else Modifier)
        .graphicsLayer {
            if (!motion && !ascii) { renderEffect = null; return@graphicsLayer }
            renderEffect = shaders.effect(
                motion, phase.floatValue, grain.toFloat(), density.density, size.width, size.height,
                ascii, cellW, cellH,
            )?.asComposeRenderEffect()
        }
}

@RequiresApi(33)
private class Shaders {
    private val motion = RuntimeShader(COVER_MOTION)
    private val ascii = RuntimeShader(ASCII_ART)

    fun effect(
        motionOn: Boolean, time: Float, grain: Float, density: Float, w: Float, h: Float,
        asciiOn: Boolean, cellW: Float, cellH: Float,
    ): RenderEffect? {
        val motionEffect = if (motionOn) {
            motion.setFloatUniform("time", time)
            motion.setFloatUniform("grain", grain)
            motion.setFloatUniform("density", density)
            motion.setFloatUniform("bounds", 0f, 0f, w, h)
            RenderEffect.createRuntimeShaderEffect(motion, "content")
        } else null
        if (!asciiOn) return motionEffect
        val atlas = glyphAtlas(cellW / density, cellH / density)
        ascii.setInputShader("atlas", BitmapShader(atlas, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP).apply {
            filterMode = BitmapShader.FILTER_MODE_LINEAR
        })
        ascii.setFloatUniform("cell", cellW, cellH)
        ascii.setFloatUniform("atlasSize", atlas.width.toFloat(), atlas.height.toFloat())
        ascii.setFloatUniform("rampCount", RAMP.length.toFloat())
        ascii.setFloatUniform("edgeThreshold", 0.25f)
        ascii.setFloatUniform("bounds", 0f, 0f, w, h)
        val asciiEffect = RenderEffect.createRuntimeShaderEffect(ascii, "content")
        return if (motionEffect != null) RenderEffect.createChainEffect(asciiEffect, motionEffect) else asciiEffect
    }
}
