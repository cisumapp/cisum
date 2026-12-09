#include <metal_stdlib>
using namespace metal;

// Refractive glass for cisum below iOS 26.
//
// The edge profile follows the Snell's-law approach published in iyinchao/liquid-glass-studio
// (MIT, Copyright (c) 2024 Charles Yin): the bend is strong in the outermost few points of the
// rim and falls to nothing inside, so the interior can stay a plain live backdrop. The CPU hands this a snapshot of what is behind the
// glass; the shader bends and blurs it. Recipe: a signed-distance rounded rectangle gives a
// depth map, the depth map gives a bevel, the bevel bends the sample point, and the three colour
// channels bend by slightly different amounts. Clean-room; no code taken from other projects.

struct GlassUniforms {
    float2 size;          // view size, points
    float2 texSize;       // snapshot size, pixels
    float margin;         // snapshot margin around the view, points
    float scale;          // pixels per point
    float radius;         // corner radius, points
    float bevel;          // width of the bent band at the rim, points
    float refraction;     // how far the rim bends the sample point, points
    float dispersion;     // 0...1, per-channel difference in that bend
    float blur;           // blur radius, points
    float adapt;          // extra wash per unit of luminance gap to the surface colour
    float texScale;       // snapshot pixels per point (lower than `scale`: it is blurred anyway)
    float ringOnly;       // 1: draw only the bent rim band (the interior is a live backdrop layer)
    float4 tint;          // rgb = theme surface colour, a = how much of it washes over the glass
    float4 look;          // x lift towards white, y rim light, z magnification, w saturation
    float2 shift;         // where the page is now relative to when the snapshot was taken, points
    float marginY;        // snapshot margin above and below the view, points
    float4 valid;         // the part of the snapshot that holds page (x0, y0, x1, y1, points)
};

struct VOut { float4 position [[position]]; };

vertex VOut cisumGlassVertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    VOut o;
    o.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    return o;
}

static float sdRoundRect(float2 p, float2 c, float2 h, float r) {
    float2 q = abs(p - c) - h + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

fragment float4 cisumGlassFragment(VOut in [[stage_in]],
                                   constant GlassUniforms &u [[buffer(0)]],
                                   texture2d<float> tex [[texture(0)]])
{
    constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::linear);

    float2 p = in.position.xy / u.scale;                 // points, origin top-left
    float2 c = u.size * 0.5;
    float2 h = u.size * 0.5;
    float r = min(u.radius, min(h.x, h.y));
    float d = sdRoundRect(p, c, h, r);
    if (d > 0.75) { return float4(0.0); }

    const float e = 0.75;
    float2 n = float2(sdRoundRect(p + float2(e, 0), c, h, r) - sdRoundRect(p - float2(e, 0), c, h, r),
                      sdRoundRect(p + float2(0, e), c, h, r) - sdRoundRect(p - float2(0, e), c, h, r));
    n = n / max(length(n), 1e-4);

    // Snell edge profile. x runs 1 at the rim to 0 at `bevel` points inside; the surface slope is
    // x^2, the ray bends by refraction index 1.4, and the bend is -tan(thetaT - thetaI): about
    // 0.98 at the rim, 0.07 halfway in, 0 past the bevel.
    float depthIn = max(-d, 0.0);
    float bevel = min(u.bevel, min(h.x, h.y) * 0.9);    // small shapes get a narrower band
    float t = clamp(1.0 + d / max(bevel, 1.0), 0.0, 1.0);
    float ef = 0.0;
    if (depthIn < bevel) {
        float xx = 1.0 - depthIn / max(bevel, 1.0);
        float thetaI = asin(clamp(xx * xx, 0.0, 1.0));
        float thetaT = asin(sin(thetaI) / 1.4);
        ef = -tan(thetaT - thetaI);
    }
    float2 off = n * (u.refraction * ef);

    // The whole drop also magnifies a little around its centre.
    float2 mag = (c - p) * (1.0 - 1.0 / max(u.look.z, 1.0));
    mag *= min(1.0, 8.0 / max(length(mag), 1e-4));
    off += mag;

    // Blur comes from the snapshot's mip chain (already smooth, so no tap pattern shows); a
    // small cross of taps on top removes the blockiness of the chosen mip level.
    float lod = log2(max(u.blur * u.texScale * 0.6, 1.0));
    const float2 disc[5] = { float2(0, 0), float2(1, 0), float2(-1, 0), float2(0, 1), float2(0, -1) };
    float3 acc = float3(0.0);
    for (int k = 0; k < 5; k++) {
        float2 o = disc[k] * u.blur * 0.5;
        float2 pr = p + off * (1.0 + u.dispersion) + o + u.shift;
        float2 pg = p + off + o + u.shift;
        float2 pb = p + off * (1.0 - u.dispersion) + o + u.shift;
        // Past the edge of the page (a glass near the bottom of the screen) the snapshot is empty:
        // hold the last row of real content instead.
        float2 m = float2(u.margin, u.marginY);
        float2 lo = u.valid.xy + 1.0, hi = u.valid.zw - 1.0;
        float2 qr = clamp(pr + m, lo, hi), qg = clamp(pg + m, lo, hi), qb = clamp(pb + m, lo, hi);
        acc += float3(tex.sample(smp, qr * u.texScale / u.texSize, level(lod)).r,
                      tex.sample(smp, qg * u.texScale / u.texSize, level(lod)).g,
                      tex.sample(smp, qb * u.texScale / u.texSize, level(lod)).b);
    }
    float3 col = acc / 5.0;

    float luma = dot(col, float3(0.299, 0.587, 0.114));
    col = mix(float3(luma), col, u.look.w);
    if (u.ringOnly < 0.5) { col = mix(col, float3(1.0), u.look.x); }
    // Wash towards the theme surface colour. Where the backdrop is far from that colour in
    // brightness (a dark or vivid patch under pale text, or the reverse) the wash grows, so labels
    // keep their contrast; calm areas stay clear.
    float gap = abs(dot(col, float3(0.299, 0.587, 0.114)) - dot(u.tint.rgb, float3(0.299, 0.587, 0.114)));
    float wash = (u.tint.a > 0.0 && u.ringOnly < 0.5) ? min(u.tint.a + u.adapt * gap, 0.9) : 0.0;
    col = mix(col, u.tint.rgb, wash);
    if (u.ringOnly > 0.5) {
        // Over a live backdrop: output just the displaced rim band, fading to nothing inside,
        // with no wash (the caller lays one over both) and no rim light (the rim view draws it).
        // Opaque at the rim, handing over to the live backdrop over the inner 40% of the bevel.
        float band = 1.0 - smoothstep(0.6 * bevel, bevel, depthIn);
        float cov = smoothstep(0.75, -0.75, d);
        return float4(saturate(mix(col, float3(luma), 0.0)) * band * cov, band * cov);
    }

    // Rim light from the edge normal: strong facing the top-left, weaker facing the far corner,
    // quiet along the sides between them.
    const float2 L = normalize(float2(-0.6, -0.8));
    float facing = pow(max(dot(n, L), 0.0), 1.5) + 0.55 * pow(max(dot(n, -L), 0.0), 1.5);
    float rim = smoothstep(1.8, 0.0, -d) + 0.22 * smoothstep(7.0, 0.0, -d);
    col += u.look.y * facing * rim;

    float cover = smoothstep(0.75, -0.75, d);
    return float4(saturate(col) * cover, cover);
}

// MARK: - Rim shading (no backdrop needed)
// The light a glass lens adds on its own: a specular rim, warm and cool dispersion fringes just
// inside the edge, a dark inner shade on the side facing away from the light, and a faint gloss.
// Drawn once per size, over a live backdrop supplied by the render server.

struct RimUniforms {
    float2 size;
    float scale;
    float radius;
    float rim;        // specular strength
    float fringe;     // dispersion fringe strength
    float shade;      // inner shade strength
    float gloss;      // top gloss strength
};

fragment float4 cisumRimFragment(VOut in [[stage_in]], constant RimUniforms &u [[buffer(0)]])
{
    float2 p = in.position.xy / u.scale;
    float2 c = u.size * 0.5;
    float2 h = u.size * 0.5;
    float r = min(u.radius, min(h.x, h.y));
    float d = sdRoundRect(p, c, h, r);
    if (d > 0.75) { return float4(0.0); }

    const float e = 0.75;
    float2 n = float2(sdRoundRect(p + float2(e, 0), c, h, r) - sdRoundRect(p - float2(e, 0), c, h, r),
                      sdRoundRect(p + float2(0, e), c, h, r) - sdRoundRect(p - float2(0, e), c, h, r));
    n = n / max(length(n), 1e-4);

    const float2 L = normalize(float2(-0.6, -0.8));
    float toward = max(dot(n, L), 0.0);
    float away = max(dot(n, -L), 0.0);
    float depth = -d;

    // Specular rim: crisp hairline plus a soft band, strongest facing the light.
    float spec = (pow(toward, 1.5) + 0.55 * pow(away, 1.5)) * (smoothstep(1.6, 0.0, depth) + 0.22 * smoothstep(7.0, 0.0, depth));
    float3 col = float3(1.0) * spec * u.rim;
    float a = spec * u.rim;

    // Fresnel lift: the rim catches a little extra light, a few points wide.
    float fres = pow(1.0 - smoothstep(0.0, 4.0, depth), 3.0) * u.fringe;
    col += float3(1.0) * fres;
    a += fres;

    // Thin dark edge (the system glass has one since iOS 27): a hairline of black just inside.
    float dark = smoothstep(1.6, 0.0, depth) * u.shade;
    a += dark;

    // Gloss: a soft white wash across the top third.
    float g = smoothstep(0.65, 0.0, (p.y / u.size.y)) * u.gloss;
    col += float3(1.0) * g;
    a += g;

    a = saturate(a);
    float cover = smoothstep(0.75, -0.75, d);
    return float4(saturate(col) * cover, a * cover);
}
