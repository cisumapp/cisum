// cisum: not in upstream. Switches for the fork's changes and a draw-cost meter, so each change can
// be measured against upstream behaviour: `-lgkUpstream YES` turns every change off, and
// `-lgkSkipHidden NO` (etc.) turns one off. `-lgkStats YES` prints draw cost every two seconds.

import UIKit

enum LiquidGlassTuning {
    private static func flag(_ key: String) -> Bool {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "lgkUpstream") { return false }
        return defaults.object(forKey: key) == nil ? true : defaults.bool(forKey: key)
    }

    /// Skip drawing (and capturing for) a surface that is hidden, transparent or off screen.
    static let skipHidden = flag("lgkSkipHidden")
    /// Blur encoded into the draw's command buffer (no CPU wait) and a ring of snapshot buffers.
    static let pipeline = flag("lgkPipeline")
    /// Cap on main-thread time spent on snapshots per 1/30 s window; surplus draws are skipped.
    static let budget = flag("lgkBudget")
    static let budgetSeconds: Double = {
        let ms = UserDefaults.standard.double(forKey: "lgkBudgetMs")
        return (ms > 0 ? ms : 10) / 1000
    }()
    static let stats = UserDefaults.standard.bool(forKey: "lgkStats")
}

/// Main-thread-only draw meter. Prints per-interval totals: draws, main-thread ms inside `draw`,
/// snapshots taken and their ms.
/// Keeps snapshot work from starving the main thread. Surfaces over the per-window budget skip a
/// frame, except the one whose picture is oldest, which is let through once per window.
@MainActor
final class LiquidGlassBudget {
    static let shared = LiquidGlassBudget()
    private let views = NSHashTable<LiquidGlassView>.weakObjects()
    private var windowStart = 0.0, spent = 0.0, forced = false

    func admit(_ view: LiquidGlassView) -> Bool {
        let now = CACurrentMediaTime()
        if now - windowStart >= 1.0 / 30 { windowStart = now; spent = 0; forced = false }
        views.add(view)
        if spent < LiquidGlassTuning.budgetSeconds { return true }
        guard !forced else { return false }
        let stalest = views.allObjects.filter { $0.isOnScreen }.min { $0.lastCapture < $1.lastCapture }
        if stalest === view { forced = true; return true }
        return false
    }

    func spend(_ seconds: Double) { spent += seconds }
}

@MainActor
enum LiquidGlassStats {
    private static var draws = 0, skipped = 0, captures = 0
    private static var drawTime = 0.0, captureTime = 0.0
    private static var windowStart = CACurrentMediaTime()

    static func recordDraw(_ seconds: Double, skipped wasSkipped: Bool) {
        guard LiquidGlassTuning.stats else { return }
        if wasSkipped { skipped += 1 } else { draws += 1; drawTime += seconds }
        flushIfDue()
    }

    static func recordCapture(_ seconds: Double) {
        guard LiquidGlassTuning.stats else { return }
        captures += 1
        captureTime += seconds
    }

    private static func flushIfDue() {
        let now = CACurrentMediaTime()
        let span = now - windowStart
        guard span >= 2 else { return }
        let busy = drawTime / span * 100
        NSLog("%@", String(format: "LGKSTATS draws/s %.1f skipped/s %.1f captures/s %.1f drawMs/s %.0f (main thread %.0f%% busy) captureMs/s %.0f",
                     Double(draws) / span, Double(skipped) / span, Double(captures) / span,
                     drawTime * 1000 / span, busy, captureTime * 1000 / span))
        draws = 0; skipped = 0; captures = 0; drawTime = 0; captureTime = 0
        windowStart = now
    }
}
