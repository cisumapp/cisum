# LiquidGlassKit (local fork)

Vendored from https://github.com/DnV1eX/LiquidGlassKit at commit
`2eb41c5d0115d23179d7a3eb133cb07bac7bb7d8` (1.0.1, 2026-01-08).

**Local trial only.** Upstream has no LICENSE file, so this code is all rights reserved by its author.
It is here so we can measure changes against it. It is not cleared for release: ask the author first
(then either keep this fork under their licence or drop it). Remove by deleting this folder, the
`LiquidGlassKit` target in `Package.swift`, and `CisumLiquidGlassKitView.swift`.

The pristine upstream files for diffing: `git clone` the commit above.
Every deviation from upstream is marked `// cisum:`.

## What changed (output is 1:1 with upstream: same shader, same capture technique)

Shader (`*.metal`) and capture (`drawHierarchy` of a `CABackdropLayer` into an IOSurface, MPS blur,
one snapshot per surface) are byte-identical to upstream. Only *when* and *how* the work is done differs.
Switches: `-lgkUpstream YES` turns all of it off; `-lgkSkipHidden`, `-lgkPipeline`, `-lgkBudget NO` one each;
`-lgkBudgetMs N` (default 10); `-lgkStats YES` prints a meter.

1. `skipHidden`: no draw/snapshot for surfaces that are hidden, transparent, off screen.
2. `pipeline`: MPS blur kernel built once per sigma (upstream rebuilds it every frame); blur encoded in the
   draw's command buffer instead of `waitUntilCompleted`; ring of 3 snapshot buffers + semaphore so the CPU
   never writes a buffer the GPU still reads (upstream races here).
3. `budget`: at most 10 ms of snapshot time per 1/30 s window; the surplus skips a frame (last frame stays),
   the stalest surface always gets through once per window.
4. `LiquidGlassEffectView`: `masksToBounds` so the backdrop layer does not show as a square.
5. Wrapper (`CisumLiquidGlassKitView.swift`): MTKView paused when off window / app inactive; 30 fps while
   touched, 1 fps at rest.

Tried and dropped: one shared snapshot per window (visibly different, no cheaper), snapshot downscaling
(cost is per call, not per pixel), `captureOnly` on the backdrop layer (blanks the snapshot).

## Measured (iOS 18 simulator, Home screen, mini player + tab bar + search + profile)

| | idle main thread | 6 s scroll main thread |
|---|---|---|
| upstream, 60 fps | ~98% | ~98% |
| upstream + wrapper gating | 11% | 67-89% |
| this fork | 2-3% | 38-39% |

A snapshot costs ~7.7 ms on the simulator whatever its size; wins come from taking fewer of them.
Simulator only: not yet measured on a device.

## Later changes
- Dark tint is neutral grey (0.13, 0.13, 0.14) instead of upstream's navy; light tint unchanged. The tint is resolved for the view's own appearance and rebuilt when light/dark flips.
- `trackAnimatedGeometry`: uniforms and drawable follow the presentation layer's size and corner radius, so a surface that is animating no longer draws its final shape stretched into the in-between frame. `autoResizeDrawable` is off for this. Capture is scaled to the buffer for the same reason.
- `LiquidGlassEffectView` clips its own layer too, so the sibling backdrop layer cannot show as a rectangle.
- Switch and slider (`LiquidGlassSwitch`, `LiquidGlassSlider`) are used through `CisumGlassControls.swift` (`.cisumGlassControls()` at the app root, `CisumSlider`, `CisumGlassSegmented`).
