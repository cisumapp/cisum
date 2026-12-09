//
//  CoverMotion.metal
//  Aesthetics
//
//  A still cover made to breathe, for albums with no animated artwork. Ported from the
//  "tv_girl.py" embrace animation, minus the parts that only fit that one picture (her head
//  tipping round a fixed neck point). Two effects, run in this order under `.asciiArt()`:
//
//  1. `coverBreath` (distortion): the picture swells gently away from a point low in the frame
//     and sinks a hair with each breath.
//  2. `coverLight` (colour): warm and cool light take turns swelling and fading, and film grain
//     shimmers over what is lit.
//

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

/// One loop of the animation, in seconds, and the slow breaths in it: four breaths in 20 seconds.
constant float kLoop = 20.0;
constant float kBreaths = 4.0;
constant float kTau = 6.2831853;

/// Where the output pixel `position` reads its colour from.
/// - time: seconds into the loop.
/// - bounds: the layer's rect, as `.boundingRect`.
[[ stitchable ]] float2 coverBreath(float2 position, float time, float4 bounds) {
    // 0 = breathed out, 1 = breathed in.
    float breath = 0.5 - 0.5 * cos(kTau * kBreaths * time / kLoop);
    float2 pivot = bounds.xy + bounds.zw * float2(0.5, 0.75);
    float scale = 1.0 + 0.011 * breath;
    float2 source = pivot + (position - pivot) / scale;
    // Sinks 3.5 px of a 759 px tall picture, whatever the picture's height here.
    source.y += bounds.w * (3.5 / 759.0) * breath;
    return source;
}

static float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

/// - time: seconds into the loop.
/// - grain: how strong the shimmer is, 0 for none.
[[ stitchable ]] half4 coverLight(float2 position, half4 color, float time, float grain) {
    half alpha = max(color.a, 0.001h);
    half3 rgb = color.rgb / alpha;

    // Warm and cool light breathe in turn: where the picture leans red the light swells, where it
    // leans blue it fades, and back, twice a loop.
    half pulse = half(0.16 * sin(kTau * 2.0 * time / kLoop));
    half warm = saturate((rgb.r - rgb.b) * 3.0h);
    half cool = saturate((rgb.b - rgb.r) * 3.0h);
    rgb *= 1.0h + pulse * warm - pulse * cool;

    // Grain: 24 fixed frames of noise cycled at 12 a second, in blocks of 3 points, over what is
    // lit; the black stays black.
    float frame = floor(time * 12.0);
    frame = frame - 24.0 * floor(frame / 24.0);
    half noise = half(hash21(floor(position / 3.0) + frame * 17.0) - 0.5);
    half lit = step(0.08h, max(rgb.r, max(rgb.g, rgb.b)));
    rgb += noise * half(grain) * lit;

    return half4(saturate(rgb) * alpha, color.a);
}
