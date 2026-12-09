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

/// Edits one transition of a mixed playlist, laid out like Spotify's "Edit transition": the two
/// songs stacked and zoomed around where they meet, one shared overlap window with the beat grid
/// in it, and a lane each for volume, EQ and effect. Preview plays it through the real scheduler.
struct MixEditorView: View {
    let pair: MixPair
    let onPreview: (MixRecipe) -> Void
    let onSave: (MixRecipe) -> Void
    let onReset: () -> Void

    @State private var editor: MixEditor
    @State private var outWave = ZoomedWave()
    @State private var inWave = ZoomedWave()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.playbackCommands) private var playbackCommands
    @Environment(NowPlayingState.self) private var nowPlaying
    @Environment(TransportState.self) private var transport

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
        let outgoing = library.analysis(for: pair.from), incoming = library.analysis(for: pair.to)
        let plan = TransitionPlanner.plan(
            from: .init(ref: pair.from, duration: outgoing?.duration ?? pair.from.durationSeconds ?? 0, analysis: outgoing),
            to: .init(ref: pair.to, duration: incoming?.duration ?? pair.to.durationSeconds ?? 0, analysis: incoming),
            requestedOverlap: MixEditor.defaultOverlap
        )
        _editor = State(initialValue: MixEditor(
            recipe: recipe, auto: plan,
            fromKey: PlaybackQueue.songKey(pair.from), toKey: PlaybackQueue.songKey(pair.to),
            outgoing: outgoing, incoming: incoming,
            outgoingDuration: pair.from.durationSeconds ?? 0, incomingDuration: pair.to.durationSeconds ?? 0
        ))
    }

    /// Seconds of context shown either side of the overlap window.
    private var pad: Double { max(editor.overlap * 0.6, 4) }

    var body: some View {
        // Reading these in the body is what re-runs it when the library finishes an analysis.
        let library = TrackAnalysisLibrary.shared
        let outgoing = library.analysis(for: pair.from), incoming = library.analysis(for: pair.to)
        return VStack(spacing: 0) {
            // Cancel, title, Save as in Spotify's. The waveform drags also stop a swipe-down from
            // dismissing the sheet, so this is the way out.
            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Text("Edit transition").font(.headline)
                Spacer()
                Button("Save") { save() }.fontWeight(.semibold)
            }
            .padding([.horizontal, .top])
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    presetRow
                    trackHeader(pair.from, analysis: editor.outgoing, duration: editor.outgoingDuration)
                    VStack(spacing: 8) {
                        WaveRow(
                            wave: outWave, beats: editor.outgoing?.beats ?? [], downbeats: editor.outgoing?.downbeats ?? [],
                            cue: editor.outCue, overlap: editor.overlap, rate: 1, pad: pad,
                            tint: .blue, onCue: { editor.setOutCue($0) }
                        )
                        WaveRow(
                            wave: inWave, beats: editor.incoming?.beats ?? [], downbeats: editor.incoming?.downbeats ?? [],
                            cue: editor.inCue, overlap: editor.overlap, rate: editor.incomingRate, pad: pad,
                            tint: .pink, onCue: { editor.setInCue($0) }
                        )
                    }
                    .overlay { Playhead(editor: editor, from: pair.from, to: pair.to, pad: pad) }
                    trackHeader(pair.to, analysis: editor.incoming, duration: editor.incomingDuration)

                    HStack {
                        Menu {
                            ForEach(editor.lengths, id: \.seconds) { length in
                                Button(length.label) { editor.setOverlap(length.seconds) }
                            }
                        } label: {
                            Label(editor.lengthLabel, systemImage: "chevron.up.chevron.down")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .background(.quaternary, in: Capsule())
                        }
                        Spacer()
                        Toggle("Match tempo", isOn: Binding(get: { editor.matchTempo }, set: { editor.setMatchTempo($0) }))
                            .font(.subheadline)
                            .fixedSize()
                            .disabled(!editor.canMatchTempo)
                    }

                    ForEach(MixEditor.Lane.allCases) { laneRow($0) }

                    Button {
                        if isPreviewing { playbackCommands?.togglePlayPause() } else { onPreview(editor.recipe) }
                    } label: {
                        Label(isPreviewing ? "Stop" : "Preview", systemImage: isPreviewing ? "stop.fill" : "play.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Let AutoMix decide again", role: .destructive) { onReset(); dismiss() }
                        .font(.footnote)
                        .frame(maxWidth: .infinity)
                }
                .padding()
            }
        }
        .onChange(of: outgoing) { editor.update(outgoing: outgoing, incoming: incoming) }
        .onChange(of: incoming) { editor.update(outgoing: outgoing, incoming: incoming) }
        // Reload only when the shown part leaves what was read: a coarse bucket of the cue and length.
        .task(id: WaveKey(cue: Int(editor.outCue / 10), overlap: Int(editor.overlap / 10), ready: outgoing != nil)) {
            outWave = await load(pair.from, around: editor.outCue, length: editor.overlap)
        }
        .task(id: WaveKey(cue: Int(editor.inCue / 10), overlap: Int(editor.overlap / 10), ready: incoming != nil)) {
            inWave = await load(pair.to, around: editor.inCue, length: editor.overlap * editor.incomingRate)
        }
    }

    /// One of the two songs is playing: the Preview, or the user's own play of them.
    private var isPreviewing: Bool {
        guard transport.isPlaying, let ref = nowPlaying.ref else { return false }
        let key = PlaybackQueue.songKey(ref)
        return key == editor.fromKey || key == editor.toKey
    }

    private func save() {
        if editor.isAuto { onReset() } else { onSave(editor.recipe) }
        dismiss()
    }

    // MARK: - Waveforms

    private struct WaveKey: Equatable { var cue: Int; var overlap: Int; var ready: Bool }

    private func load(_ ref: PlayableRef, around cue: Double, length: Double) async -> ZoomedWave {
        let bucket = (cue / 10).rounded(.down) * 10
        let start = max(bucket - 30, 0), span = bucket + 10 + length + 30 - start
        let peaks = await TrackAnalysisLibrary.shared.windowPeaks(for: ref, start: start, length: span, count: Int(span * ZoomedWave.peaksPerSecond))
        return ZoomedWave(start: start, length: span, peaks: peaks)
    }

    // MARK: - Rows

    private var presetRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(MixPreset.allCases.filter { $0 != .auto || editor.auto != nil }) { preset in
                    Button(preset.title) { editor.setPreset(preset) }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(editor.preset == preset ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary), in: Capsule())
                        .foregroundStyle(editor.preset == preset ? Color.white : .primary)
                }
            }
        }
    }

    private func trackHeader(_ ref: PlayableRef, analysis: TrackAnalysis?, duration: Double) -> some View {
        HStack(spacing: 10) {
            AsyncImage(url: ref.artworkURL) { $0.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.3) }
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 1) {
                Text(ref.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(ref.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let analysis, analysis.tempoStrength >= TrackAnalysis.minimumTempoStrength {
                Text("\(Int(analysis.bpm.rounded()))").font(.caption.weight(.semibold)).monospacedDigit()
            }
            if let key = analysis?.key, key.confidence >= TrackAnalysis.minimumKeyConfidence {
                Text(key.camelot)
                    .font(.caption.weight(.bold)).monospacedDigit()
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Color(hue: Double(key.camelotNumber - 1) / 12, saturation: 0.55, brightness: 0.9), in: RoundedRectangle(cornerRadius: 5))
                    .foregroundStyle(.black)
            }
            if analysis == nil { Text("not analysed").font(.caption).foregroundStyle(.secondary) }
            Text(Self.clock(duration)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
    }

    private func laneRow(_ lane: MixEditor.Lane) -> some View {
        let tint: Color = lane == .volume ? .blue : lane == .eq ? .yellow : .purple
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(lane.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                laneMenu(lane)
            }
            CurveBox(editor: editor, lane: lane, tint: tint) { outgoing, index, level in
                editor.setNode(lane, outgoing: outgoing, index: index, level: level)
            }
            .frame(height: 64)
        }
    }

    private func laneMenu(_ lane: MixEditor.Lane) -> some View {
        let label: String
        switch lane {
        case .volume: label = editor.volume.title
        case .eq: label = editor.eq.title
        case .effect: label = editor.effect.title
        }
        return Menu {
            switch lane {
            case .volume: ForEach(VolumeShape.allCases, id: \.self) { shape in Button(shape.title) { editor.setVolume(shape) } }
            case .eq: ForEach(EQLane.allCases, id: \.self) { eq in Button(eq.title) { editor.setEQ(eq) } }
            case .effect: ForEach(EffectStyle.allCases, id: \.self) { fx in Button(fx.title) { editor.setEffect(fx) } }
            }
        } label: {
            Label(label, systemImage: "chevron.up.chevron.down").font(.caption.weight(.semibold))
        }
    }

    private static func clock(_ seconds: Double) -> String {
        let whole = Int(seconds.rounded())
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

/// The green line that sweeps the two waveforms while the Preview plays. It is its own view so
/// the 30-times-a-second progress only redraws this, not the editor.
private struct Playhead: View {
    let editor: MixEditor
    let from: PlayableRef
    let to: PlayableRef
    let pad: Double

    @Environment(NowPlayingState.self) private var nowPlaying
    @Environment(TransportState.self) private var transport
    @Environment(ProgressState.self) private var progress

    var body: some View {
        GeometryReader { geometry in
            if transport.isPlaying, let ref = nowPlaying.ref {
                let key = PlaybackQueue.songKey(ref)
                let outgoing = key == editor.fromKey
                if outgoing || key == editor.toKey {
                    let time = editor.windowTime(position: progress.currentTime, isOutgoing: outgoing)
                    if time >= -pad, time <= editor.overlap + pad {
                        Capsule().fill(.green)
                            .frame(width: 3)
                            .offset(x: geometry.size.width * (time + pad) / (editor.overlap + 2 * pad) - 1.5)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// A stretch of a song's waveform, read at beat resolution for the editor.
struct ZoomedWave: Equatable {
    static let peaksPerSecond = 24.0
    var start = 0.0
    var length = 0.0
    var peaks: [UInt8] = []
}

/// One song's waveform scrolled so the overlap window sits in the middle, with beat lines. Drag
/// sideways to move where the song opens; the cue snaps to a beat.
private struct WaveRow: View {
    let wave: ZoomedWave
    let beats: [Double]
    let downbeats: [Double]
    let cue: Double
    let overlap: Double
    /// Playback rate of this song during the overlap, so the window is the same width on both rows.
    let rate: Double
    let pad: Double
    let tint: Color
    let onCue: (Double) -> Void

    @State private var base: Double?

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let span = overlap + 2 * pad
            // Points per second of real time; the song's own time passes `rate` times as fast.
            let scale = width / span
            let x = { (time: Double) -> CGFloat in CGFloat(((time - cue) / rate + pad) * scale) }
            Canvas { context, size in
                let frame = CGRect(x: CGFloat(pad * scale), y: 0, width: CGFloat(overlap * scale), height: size.height)
                if wave.peaks.isEmpty {
                    context.fill(Path(CGRect(x: 0, y: size.height / 2 - 0.5, width: size.width, height: 1)), with: .color(.secondary.opacity(0.4)))
                } else {
                    let perPeak = wave.length / Double(wave.peaks.count)
                    let first = max(Int((cue - pad * rate - wave.start) / perPeak), 0)
                    let last = min(Int((cue + (overlap + pad) * rate - wave.start) / perPeak) + 1, wave.peaks.count)
                    guard first < last else { return }
                    for i in first ..< last {
                        let left = x(wave.start + Double(i) * perPeak), right = x(wave.start + Double(i + 1) * perPeak)
                        let h = max(CGFloat(wave.peaks[i]) / 255 * size.height * 0.9, 1)
                        let bar = CGRect(x: left, y: (size.height - h) / 2, width: max(right - left - 0.6, 0.5), height: h)
                        context.fill(Path(bar), with: .color(tint.opacity(frame.intersects(bar) ? 0.9 : 0.35)))
                    }
                }
                for beat in beats where beat >= cue - pad * rate && beat <= cue + (overlap + pad) * rate {
                    let line = Path(CGRect(x: x(beat) - 0.5, y: 0, width: downbeats.contains(where: { abs($0 - beat) < 0.02 }) ? 1.5 : 0.6, height: size.height))
                    context.fill(line, with: .color(.white.opacity(0.35)))
                }
                context.stroke(Path(roundedRect: frame, cornerRadius: 6), with: .color(.white), lineWidth: 2)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let start = base ?? cue
                    base = start
                    // The waveform follows the finger: dragging right opens the song earlier.
                    onCue(start - value.translation.width / scale * rate)
                }
                .onEnded { _ in base = nil })
        }
        .frame(height: 72)
        .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.5)))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

/// The two songs' curves for one lane across the overlap: the outgoing one solid, the incoming
/// one lighter. Drag a point up or down to draw the curve; the first outgoing and last incoming
/// point are fixed at full.
private struct CurveBox: View {
    let editor: MixEditor
    let lane: MixEditor.Lane
    let tint: Color
    let onNode: (_ outgoing: Bool, _ index: Int, _ level: Double) -> Void

    @State private var active: (outgoing: Bool, index: Int)?

    private static let inset = 0.12

    /// A level's y in the box, and back.
    private func y(_ level: Double, _ height: CGFloat) -> CGFloat { height * (Self.inset + (1 - 2 * Self.inset) * (1 - level)) }
    private func level(_ y: CGFloat, _ height: CGFloat) -> Double { 1 - (Double(y / height) - Self.inset) / (1 - 2 * Self.inset) }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let nodes = editor.nodes(lane)
            let last = LaneCurve.nodes - 1
            let x = { (index: Int) -> CGFloat in size.width * CGFloat(index) / CGFloat(last) }
            Canvas { context, size in
                for outgoing in [true, false] {
                    var path = Path()
                    for step in 0 ... 48 {
                        let t = Double(step) / 48
                        let level = outgoing ? editor.curve(lane, at: t).outgoing : editor.curve(lane, at: t).incoming
                        let point = CGPoint(x: size.width * t, y: y(level, size.height))
                        if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    context.stroke(path, with: .color(tint.opacity(outgoing ? 1 : 0.55)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    let levels = outgoing ? nodes.outgoing : nodes.incoming
                    for index in 0 ... last {
                        let fixed = outgoing ? index == 0 : index == last
                        let dot = CGRect(x: x(index) - 5, y: y(Double(levels[index]), size.height) - 5, width: 10, height: 10)
                        context.fill(Path(ellipseIn: dot), with: .color(fixed ? tint.opacity(0.3) : tint.opacity(outgoing ? 1 : 0.7)))
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if active == nil {
                        // The nearest point of either curve to where the finger landed.
                        var best: (outgoing: Bool, index: Int, distance: CGFloat)?
                        for outgoing in [true, false] {
                            let levels = outgoing ? nodes.outgoing : nodes.incoming
                            for index in 0 ... last where outgoing ? index != 0 : index != last {
                                let dx = x(index) - value.startLocation.x, dy = y(Double(levels[index]), size.height) - value.startLocation.y
                                let distance = dx * dx + dy * dy
                                if distance < (best?.distance ?? .infinity) { best = (outgoing, index, distance) }
                            }
                        }
                        active = best.map { ($0.outgoing, $0.index) }
                    }
                    if let active { onNode(active.outgoing, active.index, level(value.location.y, size.height)) }
                }
                .onEnded { _ in active = nil })
        }
        .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.5)))
    }
}
