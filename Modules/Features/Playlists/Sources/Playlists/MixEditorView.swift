import Models
import PlaybackCore
import SwiftUI

/// The pair of songs a transition is between, for the editor sheet.
struct MixPair: Identifiable {
    let from: PlayableRef
    let to: PlayableRef
    let id: String

    @MainActor
    init(from: PlayableRef, to: PlayableRef) {
        self.from = from
        self.to = to
        id = PlaybackQueue.songKey(from) + "\u{1}" + PlaybackQueue.songKey(to)
    }
}

/// Edits one transition of a mixed playlist: where each song is cued, how long they overlap, and
/// the preset that shapes the hand-over. Preview plays it through the real scheduler.
struct MixEditorView: View {
    let pair: MixPair
    let onPreview: (MixRecipe) -> Void
    let onSave: (MixRecipe) -> Void
    let onReset: () -> Void

    @State private var editor: MixEditor
    @Environment(\.dismiss) private var dismiss

    init(
        pair: MixPair, recipe: MixRecipe?,
        onPreview: @escaping (MixRecipe) -> Void,
        onSave: @escaping (MixRecipe) -> Void,
        onReset: @escaping () -> Void
    ) {
        self.pair = pair
        self.onPreview = onPreview
        self.onSave = onSave
        self.onReset = onReset
        let library = TrackAnalysisLibrary.shared
        _editor = State(initialValue: MixEditor(
            recipe: recipe,
            fromKey: PlaybackQueue.songKey(pair.from), toKey: PlaybackQueue.songKey(pair.to),
            outgoing: library.analysis(for: pair.from), incoming: library.analysis(for: pair.to),
            outgoingDuration: pair.from.durationSeconds ?? 0, incomingDuration: pair.to.durationSeconds ?? 0
        ))
    }

    var body: some View {
        // Reading these in the body is what re-runs it when the library finishes an analysis.
        let library = TrackAnalysisLibrary.shared
        let outgoing = library.analysis(for: pair.from), incoming = library.analysis(for: pair.to)
        return VStack(spacing: 0) {
            // Same frame as Spotify's editor: Cancel, title, Save. The lanes' drag gestures also
            // keep a swipe-down from dismissing the sheet, so this is the way out.
            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Text("Edit transition").font(.headline)
                Spacer()
                Button("Save") { onSave(editor.recipe); dismiss() }.fontWeight(.semibold)
            }
            .padding([.horizontal, .top])
            ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                trackLane(
                    title: "Leaving", ref: pair.from, analysis: editor.outgoing,
                    duration: editor.outgoingDuration, cue: editor.outCue, overlap: editor.overlap
                ) { editor.setOutCue($0) }

                trackLane(
                    title: "Arriving", ref: pair.to, analysis: editor.incoming,
                    duration: editor.incomingDuration, cue: editor.inCue, overlap: editor.overlap
                ) { editor.setInCue($0) }

                Picker("Style", selection: Binding(get: { editor.preset }, set: { editor.setPreset($0) })) {
                    ForEach(editor.availablePresets) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Overlap").font(.subheadline.weight(.medium))
                        Spacer()
                        Text(String(format: "%.1f s", editor.overlap)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    Slider(
                        value: Binding(get: { editor.overlap }, set: { editor.setOverlap($0) }),
                        in: MixEditor.overlapRange
                    )
                }

                Button { onPreview(editor.recipe) } label: {
                    Label("Preview", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button("Let AutoMix decide again", role: .destructive) { onReset(); dismiss() }
                    .font(.footnote)
                    .frame(maxWidth: .infinity)

                Text("Volume, EQ and effects curves are not editable yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            }
        }
        .onChange(of: outgoing) { editor.update(outgoing: outgoing, incoming: incoming) }
        .onChange(of: incoming) { editor.update(outgoing: outgoing, incoming: incoming) }
    }

    private func trackLane(
        title: String, ref: PlayableRef, analysis: TrackAnalysis?, duration: Double,
        cue: Double, overlap: Double, set: @escaping (Double) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text("\(ref.title) · \(ref.artist)").font(.subheadline.weight(.medium)).lineLimit(1)
                Spacer()
                Text(analysis?.chip ?? "not analysed").font(.caption).foregroundStyle(.secondary)
            }
            WaveformLane(peaks: analysis?.peaks ?? [], duration: duration, cue: cue, overlap: overlap, onCue: set)
                .frame(height: 64)
            Text("Opens at \(Self.clock(cue))").font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
    }

    private static func clock(_ seconds: Double) -> String {
        let whole = Int(seconds.rounded())
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

/// A track's peaks, with the overlap drawn as a highlighted window that drags to move the cue.
private struct WaveformLane: View {
    let peaks: [UInt8]
    let duration: Double
    let cue: Double
    let overlap: Double
    let onCue: (Double) -> Void

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let scale = duration > 0 ? width / duration : 0
            ZStack(alignment: .leading) {
                Canvas { context, size in
                    guard !peaks.isEmpty else {
                        context.fill(Path(CGRect(x: 0, y: size.height / 2 - 0.5, width: size.width, height: 1)), with: .color(.secondary.opacity(0.4)))
                        return
                    }
                    let step = size.width / CGFloat(peaks.count)
                    for (i, peak) in peaks.enumerated() {
                        let h = max(CGFloat(peak) / 255 * size.height, 1)
                        let bar = CGRect(x: CGFloat(i) * step, y: (size.height - h) / 2, width: max(step - 0.5, 0.5), height: h)
                        context.fill(Path(bar), with: .color(.primary.opacity(0.55)))
                    }
                }
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.accentColor.opacity(0.25))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.accentColor, lineWidth: 2))
                    .frame(width: max(overlap * scale, 6))
                    .offset(x: cue * scale)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                guard scale > 0 else { return }
                // The window centres on the finger.
                onCue(value.location.x / scale - overlap / 2)
            })
        }
        .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.5)))
    }
}
