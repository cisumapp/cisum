//
//  KaraokeText.swift
//  Player
//
//  Draws a lyric line glyph by glyph: a soft left-to-right fill across the syllable being sung,
//  and a travelling swell with a glow on held notes.
//

#if os(iOS) || os(macOS)
import Models
import SwiftUI

/// The numbers behind the drawing, kept free of SwiftUI so they can be tested.
enum KaraokeTiming {
    /// A syllable held at least this long gets the swell.
    static let longNote: TimeInterval = 1.0

    /// How much of the syllable has been sung, 0...1.
    static func fill(at time: TimeInterval, start: TimeInterval, end: TimeInterval) -> Double {
        min(max((time - start) / max(end - start, 0.05), 0), 1)
    }

    /// Swell of letter `index` of `count`, 0...1...0. Each letter starts a little after the one
    /// before it and the last one settles exactly as the note ends.
    static func swell(at time: TimeInterval, start: TimeInterval, end: TimeInterval, index: Int, count: Int) -> Double {
        let duration = end - start
        guard duration >= longNote else { return 0 }
        let each = duration * 0.6
        let delay = count > 1 ? (duration - each) * Double(index) / Double(count - 1) : 0
        let progress = (time - start - delay) / each
        guard progress > 0, progress < 1 else { return 0 }
        return sin(progress * .pi)
    }
}

@available(iOS 18.0, macOS 15.0, *)
private struct SungSyllable: TextAttribute {
    let start: TimeInterval
    let end: TimeInterval
}

@available(iOS 18.0, macOS 15.0, *)
private struct KaraokeRenderer: TextRenderer {
    /// Nil on lines that are not being sung, which draw as ordinary text.
    let time: TimeInterval?
    let swells: Bool

    /// Room for the swell and glow outside the text's own bounds.
    var displayPadding: EdgeInsets { EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            guard let time else {
                context.draw(line)
                continue
            }
            for run in line {
                guard let syllable = run[SungSyllable.self] else {
                    context.draw(run)
                    continue
                }
                draw(run, of: syllable, at: time, in: context)
            }
        }
    }

    private func draw(_ run: Text.Layout.Run, of syllable: SungSyllable, at time: TimeInterval, in context: GraphicsContext) {
        let fill = KaraokeTiming.fill(at: time, start: syllable.start, end: syllable.end)
        let bounds = run.typographicBounds.rect
        let rightToLeft = run.layoutDirection == .rightToLeft
        // The soft edge starts outside the syllable and ends outside it, so 0 is fully dim and 1 fully lit.
        let edge = min(bounds.height * 0.4, 16)
        let travelled = (bounds.width + edge) * fill - edge
        let from = rightToLeft ? bounds.maxX - travelled : bounds.minX + travelled
        let to = rightToLeft ? from - edge : from + edge

        for (index, glyph) in run.enumerated() {
            let swell = swells
                ? KaraokeTiming.swell(at: time, start: syllable.start, end: syllable.end, index: index, count: run.count)
                : 0
            var moved = context
            if swell > 0 {
                let box = glyph.typographicBounds.rect
                moved.translateBy(x: box.midX, y: box.maxY - swell * 3)
                moved.scaleBy(x: 1 + swell * 0.12, y: 1 + swell * 0.12)
                moved.translateBy(x: -box.midX, y: -box.maxY)
            }

            var unsung = moved
            unsung.opacity *= 0.3
            unsung.draw(glyph)

            guard fill > 0 else { continue }
            var sung = moved
            if swell > 0 {
                sung.addFilter(.shadow(color: .primary.opacity(0.9 * swell), radius: 10 * swell))
            }
            if fill < 1 {
                // Clip in layout space, so the fill front does not move with the swell.
                sung.transform = context.transform
                sung.clipToLayer { mask in
                    mask.fill(
                        Path(bounds.insetBy(dx: -40, dy: -30)),
                        with: .linearGradient(
                            Gradient(colors: [.black, .clear]),
                            startPoint: CGPoint(x: from, y: bounds.midY),
                            endPoint: CGPoint(x: to, y: bounds.midY)
                        )
                    )
                }
                sung.transform = moved.transform
            }
            sung.draw(glyph)
        }
    }
}

/// One line of timed lyrics. `time` is nil while the line is not being sung.
@available(iOS 18.0, macOS 15.0, *)
struct KaraokeText: View {
    let syllables: [LyricSyllable]
    let time: TimeInterval?
    /// Off for estimated timing, where a "held note" would be a guess.
    var swells = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        syllables.enumerated().reduce(Text("")) { text, item in
            let (index, syllable) = item
            let space = !syllable.isPartOfWord && index < syllables.count - 1 ? " " : ""
            return text
                + Text(syllable.text).customAttribute(SungSyllable(start: syllable.timestamp, end: syllable.endTime))
                + Text(space)
        }
        .textRenderer(KaraokeRenderer(time: time, swells: swells && !reduceMotion))
    }
}
#endif
