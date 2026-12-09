//
//  ASCIIArt.metal
//  Aesthetics
//
//  Redraws a layer as text. The layer is cut into a grid of cells and each cell becomes one
//  character:
//
//  - Where the picture has a strong edge through the cell, a line glyph drawn along it
//    (`|`, `/`, `-`, `\`), so outlines read as strokes, like the walls of `|` in the denis.ascii
//    scenes.
//  - Everywhere else, a glyph from a ramp ordered by how much ink it lays down (" .:-=+*#%@"),
//    picked by the brightness at the cell's centre.
//

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

static half lumaAt(SwiftUI::Layer layer, float2 point) {
    // Rec. 709 luma: green reads brightest to the eye, blue darkest.
    return saturate(dot(layer.sample(point).rgb, half3(0.2126h, 0.7152h, 0.0722h)));
}

/// - cell: one character's size, in the layer's points.
/// - atlas: the ramp's glyphs then the four line glyphs `| / - \`, one cell each, white on clear
///   (`ASCIIGlyphAtlas`).
/// - rampCount: how many of the atlas's glyphs are the ramp; the four after it are the lines.
/// - edgeThreshold: how much brighter one neighbouring cell must be than the opposite one for the
///   cell to draw a line. 0 turns lines off.
/// - ink: the glyphs' colour when `colored` is 0.
/// - colored: 1 to colour each cell with the layer's own colour there instead of `ink`.
[[ stitchable ]] half4 asciiArt(
    float2 position,
    SwiftUI::Layer layer,
    float2 cell,
    texture2d<half> atlas,
    float rampCount,
    float edgeThreshold,
    half4 ink,
    float colored,
    float4 bounds
) {
    // Which cell this pixel is in, and where it sits inside it (0…1 on each axis).
    float2 grid = position / cell;
    float2 local = fract(grid);

    // Every pixel of a cell samples the same point, its centre, so the cell is one character.
    float2 centre = (floor(grid) + 0.5) * cell;
    half4 source = layer.sample(centre);
    half luma = saturate(dot(source.rgb, half3(0.2126h, 0.7152h, 0.0722h)));

    // Brightness 0…1 onto ramp glyphs 0…n-1. Exactly 1.0 would index past the end, hence the min.
    float glyph = min(floor(float(luma) * rampCount), rampCount - 1.0);

    // The brightness gradient across the neighbouring cells' centres. A line runs across the
    // gradient: brightness changing left to right means a vertical edge, so `|`.
    if (edgeThreshold > 0.0) {
        // Neighbours past the layer's edge read transparent, i.e. black, which would rim the
        // picture with a border of lines; clamped, an edge cell compares against itself instead.
        float2 lo = bounds.xy + 0.5 * cell;
        float2 hi = bounds.xy + bounds.zw - 0.5 * cell;
        float2 right = clamp(centre + float2(cell.x, 0), lo, hi), left = clamp(centre - float2(cell.x, 0), lo, hi);
        float2 down = clamp(centre + float2(0, cell.y), lo, hi), up = clamp(centre - float2(0, cell.y), lo, hi);
        float gx = float(lumaAt(layer, right) - lumaAt(layer, left));
        float gy = float(lumaAt(layer, down) - lumaAt(layer, up));
        // A space stays a space: an edge in the black would draw lines out of nothing.
        if (length(float2(gx, gy)) > edgeThreshold && glyph > 0.0) {
            float angle = atan2(abs(gy), abs(gx)); // 0 = horizontal gradient, π/2 = vertical
            float line;
            if (angle < M_PI_F / 8.0) {
                line = 0.0; // |
            } else if (angle > 3.0 * M_PI_F / 8.0) {
                line = 2.0; // -
            } else {
                // y grows downward: a gradient towards bottom-right has an edge running up-right.
                line = gx * gy > 0.0 ? 1.0 : 3.0; // / or \.
            }
            glyph = rampCount + line;
        }
    }

    // The atlas is one row: glyph i spans u = i/n … (i+1)/n.
    float glyphCount = rampCount + 4.0;
    constexpr sampler atlasSampler(filter::linear, address::clamp_to_edge);
    half coverage = atlas.sample(atlasSampler, float2((glyph + local.x) / glyphCount, local.y)).a;

    // Layer colours arrive premultiplied; un-premultiply before using one as the ink. Then lift
    // it to full brightness, keeping its hue: the glyph's density already says how bright the
    // cell is, and a dark colour on a sparse glyph would say it twice and grey the art out.
    half3 tint = source.rgb / max(source.a, 0.001h);
    tint /= max(max(tint.r, max(tint.g, tint.b)), 0.001h);
    half3 rgb = colored > 0.5 ? tint : ink.rgb;
    half alpha = colored > 0.5 ? source.a : ink.a;

    // Returned premultiplied, as SwiftUI expects.
    return half4(rgb, 1.0h) * (coverage * alpha);
}
