#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Refractive glass for cisum on iOS 17+. Written from the standard recipe: a signed-distance
// rounded rectangle gives a depth map, the depth map gives a bevel, the bevel bends the sample
// point of the layer behind it, and the three colour channels bend by slightly different amounts.
// Clean-room; no code taken from other projects.

static float sdRoundRect(float2 p, float2 c, float2 h, float r) {
    float2 q = abs(p - c) - h + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

// shapes: 5 floats per glass: centre x, centre y, half width, half height, corner radius.
// backdrop: the page colour behind the content. SwiftUI hoists an opaque full-bleed fill out of
// the layer texture (alpha 0 there), so it is composited back under every sample.
// look: x lift towards white (0...1), y rim light strength, z magnification, w saturation.
// params: x bevel width (pt), y refraction strength (pt), z dispersion (0...1), w blur radius (pt).
[[ stitchable ]] half4 cisumGlass(float2 pos,
                                  SwiftUI::Layer layer,
                                  float4 bounds,
                                  device const float *shapes,
                                  int shapeFloats,
                                  float4 params,
                                  float4 backdrop,
                                  float4 look)
{
    float2 size = bounds.zw;
    int shapeCount = shapeFloats / 5;
    half4 base = layer.sample(pos);
    half3 bg = half3(backdrop.rgb);
    half3 baseColor = base.rgb + (1.0h - base.a) * bg;
    float bevel = max(params.x, 1.0);
    float strength = params.y;
    float dispersion = params.z;
    float blur = params.w;

    for (int i = 0; i < shapeCount; i++) {
        float2 c = float2(shapes[i * 5 + 0], shapes[i * 5 + 1]);
        float2 h = float2(shapes[i * 5 + 2], shapes[i * 5 + 3]);
        float r = shapes[i * 5 + 4];

        float d = sdRoundRect(pos, c, h, r);
        if (d > 0.75) { continue; }

        // Outward normal from the distance field's gradient.
        const float e = 0.75;
        float2 n = float2(sdRoundRect(pos + float2(e, 0), c, h, r) - sdRoundRect(pos - float2(e, 0), c, h, r),
                          sdRoundRect(pos + float2(0, e), c, h, r) - sdRoundRect(pos - float2(0, e), c, h, r));
        n = n / max(length(n), 1e-4);

        // 1 at the rim, 0 once we are `bevel` points inside. Squared so the middle stays flat
        // and the bend piles up at the edge, like the dome of a drop.
        float t = clamp(1.0 + d / bevel, 0.0, 1.0);
        float bend = strength * t * t;

        // Rays leave the rim bent towards the centre, so the pixel shows content from further out.
        // On top of that the whole drop magnifies a little around its centre.
        float2 mag = (c - pos) * (1.0 - 1.0 / max(look.z, 1.0));
        mag *= min(1.0, 8.0 / max(length(mag), 1e-4));   // stay inside maxSampleOffset
        float2 off = n * bend + mag;

        half3 acc = half3(0.0h);
        float taps = 0.0;
        // Small disc blur around the bent point; the first tap is the centre.
        const float2 disc[9] = {
            float2(0, 0), float2(1, 0), float2(-1, 0), float2(0, 1), float2(0, -1),
            float2(0.7, 0.7), float2(-0.7, 0.7), float2(0.7, -0.7), float2(-0.7, -0.7)
        };
        for (int k = 0; k < 9; k++) {
            float2 o = disc[k] * blur;
            float2 pr = clamp(pos + off * (1.0 + dispersion) + o, float2(0.0), size - 1.0);
            float2 pg = clamp(pos + off + o, float2(0.0), size - 1.0);
            float2 pb = clamp(pos + off * (1.0 - dispersion) + o, float2(0.0), size - 1.0);
            half4 sr = layer.sample(pr);
            half4 sg = layer.sample(pg);
            half4 sb = layer.sample(pb);
            acc += half3(sr.r + (1.0h - sr.a) * bg.r,
                         sg.g + (1.0h - sg.a) * bg.g,
                         sb.b + (1.0h - sb.a) * bg.b);
            taps += 1.0;
        }
        half3 col = acc / half(taps);

        // A little extra saturation and lift, as bright glass does to what is behind it.
        half luma = dot(col, half3(0.299h, 0.587h, 0.114h));
        col = mix(half3(luma), col, half(look.w));
        col = mix(col, half3(1.0h), half(look.x));

        // Rim light from the SDF normal: strong where the edge faces the top-left, weaker where
        // it faces the opposite corner, quiet along the sides in between.
        const float2 L = normalize(float2(-0.6, -0.8));
        float facing = pow(max(dot(n, L), 0.0), 1.5) + 0.55 * pow(max(dot(n, -L), 0.0), 1.5);
        float rimMask = smoothstep(1.8, 0.0, -d);       // hairline at the edge
        float bandMask = smoothstep(7.0, 0.0, -d);      // soft glow just inside it
        col += half(look.y * facing * (rimMask + 0.22 * bandMask));

        float cover = smoothstep(0.75, -0.75, d);
        return half4(mix(baseColor, col, half(cover)), 1.0h);
    }
    return base;
}
