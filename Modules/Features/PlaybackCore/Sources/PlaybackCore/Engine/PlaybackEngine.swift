#if canImport(AVFoundation) // Apple audio stack. Android: Media3 engine in Kotlin; analysis is phase 5 (docs/ANDROID-ARCHITECTURE.md)
//
//  PlaybackEngine.swift
//  Player
//
//  The single AVPlayer owner. Nothing else in the package creates one.
//

import AVFoundation
import Foundation
import Models
import ProviderSDK
import Utilities

/// Drives `AVPlayer`. Knows about audio, not about music.
///
/// This is the whole of cisum's interaction with `AVFoundation`: one player, one place that
/// configures the audio session, one place that observes item status. The previous implementation
/// configured the audio session in two separate files and spread item observation across the view
/// model and three of its extensions.
///
/// It takes a URL and plays it. Deciding *which* URL — matching, quality selection, provider
/// choice — happens before anything gets here.
@MainActor
@Observable
public final class PlaybackEngine {
    /// Two players: one plays, the other holds the next track loaded so it can start the instant
    /// this one ends, or fade in over its last seconds.
    private let decks = [AVPlayer(), AVPlayer()]
    private var live = 0

    /// The player that is playing now. Changes at each handover.
    public var player: AVPlayer { decks[live] }
    private var idle: AVPlayer { decks[1 - live] }

    /// Published position, driven by the periodic time observer.
    public let progress: ProgressState

    /// Published transport state.
    public let transport: TransportState

    /// Fires when the current item plays to its end, so the queue can advance.
    public var onPlaybackEnded: (@MainActor () -> Void)?

    /// Fires when the current item fails, carrying the reason.
    ///
    /// The caller decides what to do — usually invalidate the cached stream URL and re-resolve,
    /// since the overwhelmingly common cause is an expired CDN URL rather than a dead track.
    public var onPlaybackFailed: (@MainActor (Error) -> Void)?

    /// Fires when an item finishes loading and is ready to play.
    ///
    /// Carries the item so the caller can read `duration` for the scrubber when search metadata
    /// lacked a parseable timestamp (common with YouTube Music results).
    public var onReadyForPlayback: (@MainActor (AVPlayerItem) -> Void)?

    /// Fires on every periodic time tick (4 Hz) with the position in seconds.
    ///
    /// For listeners that need the clock but must not observe `ProgressState` — the lyric-line
    /// index, which changes about once a line rather than once a tick.
    public var onTick: (@MainActor (Double) -> Void)?

    /// Fires when the prepared track has taken over, so the queue can move on without resolving it
    /// again. `onPlaybackEnded` does not fire for that track.
    public var onAdvancedToNext: (@MainActor () -> Void)?

    /// Asked just before the prepared track takes over: whether it is still what plays next. The
    /// queue can change after a track is prepared; on `false` the prepared track is dropped and the
    /// end is reported through `onPlaybackEnded` as usual.
    public var isPreparedStillNext: (@MainActor () -> Bool)?

    /// How the track waiting on the idle deck takes over; `nil` when none is waiting.
    private var preparedTransition: TransitionSpec?
    /// A track to prepare once the running fade has finished with the idle deck.
    private var pendingPrepare: (stream: SourceStream, cacheKey: String?, transition: TransitionSpec, title: String)?
    /// The deck fading out, while a fade runs.
    private var fadingOut: AVPlayer?
    private var fadeTask: Task<Void, Never>?
    /// The running fade, when its volumes ride the items' audio mixes (see `rampFade`): where the
    /// outgoing track's fade began on its own timeline, and how long it lasts.
    private var rampedFade: (outgoingStart: Double, length: Double)?
    /// How long a fade takes to finish when the listener skips or seeks in the middle of it.
    private static let quickFade = 0.25

    /// Where the idle deck stands in getting ready to start on a beat (`prepareAligned`).
    private enum AlignState { case idle, preparing, ready, failed }
    private var alignState = AlignState.idle
    /// Seconds before a beat-aligned start that the incoming deck is seeked and prerolled.
    private static let alignPrep = 3.0
    /// Seconds before it that the start is scheduled against the host clock.
    private static let alignLead = 0.75
    /// The incoming track's rate eases from the tempo-matched value back to 1 over this long.
    private static let easeDuration = 4.0
    private var rateEase: Task<Void, Never>?

    private var timeObservers: [Any] = []

    /// Lets the system spatialize stereo tracks — and, on AirPods that support it, follow the head.
    ///
    /// By default AVPlayer leaves stereo alone and spatializes only multichannel audio, which
    /// YouTube never serves. Head tracking itself is the user's choice in Control Center; an app can
    /// only allow spatialization, not force it.
    public var spatializesStereo = false {
        didSet {
            for deck in decks {
                deck.currentItem?.allowedAudioSpatializationFormats = spatializationFormats
            }
        }
    }

    private var spatializationFormats: AVAudioSpatializationFormats {
        spatializesStereo ? .monoStereoAndMultichannel : .multichannel
    }
    private var endObserver: NSObjectProtocol?
    private var stalledObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?

    /// Whether the current item has started playing. A stall before that is a slow start, not a
    /// stall mid-playback (and not the end of the data).
    private var hasAdvanced = false

    /// The start being timed, until its first audible frame. See `PlaybackStartTrace`.
    private var startTrace: PlaybackStartTrace?
    /// The title of the track on the idle deck, for its trace when it takes over.
    private var preparedTitle = "next track"
    /// The title of the track on the live deck, for log lines.
    private var currentTitle = "track"
    /// When the current stall began, so its recovery can say how long it lasted.
    private var stallBegan: ContinuousClock.Instant?
    private var waitObservations: [NSKeyValueObservation] = []
    /// A 50 Hz observer that exists only while a start is timed, so `audible` is not rounded up to
    /// the 4 Hz clock tick.
    private var firstFrameWatch: (deck: AVPlayer, token: Any)?

    public init(progress: ProgressState, transport: TransportState) {
        self.progress = progress
        self.transport = transport
        observeTimeUpdates()
        observeWaitingReasons()
        Equalizer.shared.onEnabled = { [weak self] in self?.tapPlayingItems() }
    }

    /// The equalizer was switched on: items loaded while it was off get their tap now.
    private func tapPlayingItems() {
        for item in decks.compactMap(\.currentItem) where !ItemMix.of(item).hasTap {
            Task { await Equalizer.shared.attach(to: item) }
        }
    }

    // MARK: - Transport

    /// Loads a stream and begins playback.
    ///
    /// Takes the whole `SourceStream` rather than a bare URL because the headers are not optional
    /// extra: a googlevideo URL is signed for one client and the CDN checks the User-Agent. Losing
    /// them is silent — nothing throws, AVFoundation only logs `CRABS ... ReadError`, and the
    /// player sits at 0:00 looking paused.
    ///
    /// `trace` times this start (see `PlaybackStartTrace`); the engine marks the phases it owns
    /// and logs the summary at the first audible frame.
    /// `cacheKey` (`AudioCache.key(for:)`) routes the bytes through the disk cache; `nil` streams
    /// straight from the URL.
    /// `startAt` resumes a track part-way, for a fallback that replaces a stream that died mid-play.
    public func play(_ stream: SourceStream, cacheKey: String? = nil, trace: PlaybackStartTrace? = nil, startAt: Double = 0) {
        // The prepared track stays: if it is still next, the view model leaves it; if not, it is
        // replaced as soon as the queue says what is.
        finishFade(quickly: true)
        cancelRateEase()
        let cache = cacheKey.map { AudioCache.shared.state(for: $0) }
        trace?.detail("cache=\(cache ?? "off")")
        let item = self.item(for: stream, cacheKey: cacheKey)
        observe(item)
        startTrace = trace
        currentTitle = trace?.title ?? "track"
        trace?.detail(Equalizer.shared.isEnabled ? "eq=tap" : "eq=off")

        player.replaceCurrentItem(with: item)
        if startAt > 0 {
            player.seek(to: CMTime(seconds: startAt, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            progress.currentTime = startAt
        }
        // Every byte is on disk: skip AVPlayer's buffering-rate evaluation, measured at ~320 ms
        // between ready and the first audible frame on a cache hit.
        if cache == "hit" {
            player.playImmediately(atRate: player.defaultRate)
        } else {
            player.play()
        }
        transport.isPlaying = true
        trace?.phase("hand-off")
        watchFirstFrame()
    }

    /// Loads the track that plays next on the idle deck, so it starts with no gap when this one
    /// ends — or fades in over this one's last `transition.overlap` seconds.
    public func prepareNext(_ stream: SourceStream, cacheKey: String? = nil, transition: TransitionSpec, title: String = "next track") {
        // The idle deck is the one still fading out; it takes the next track once that is done.
        guard fadingOut == nil else {
            pendingPrepare = (stream, cacheKey, transition, title)
            return
        }
        // Loading the next track competes for bandwidth with the one starting, so it waits for the
        // first audible frame. On a good link that is ~0.5 s; on a lossy one the two loads together
        // left the starting track with too little to ever play its first range.
        if let startTrace, !startTrace.isFinished {
            startTrace.event("next track's deck waits for this one to sound: '\(title)'")
            pendingPrepare = (stream, cacheKey, transition, title)
            return
        }
        let next = item(for: stream, cacheKey: cacheKey)
        // A tempo match plays the track faster or slower than it is: keep its pitch where it was.
        if transition.style == .beatBlend { next.audioTimePitchAlgorithm = .spectral }
        idle.replaceCurrentItem(with: next)
        idle.automaticallyWaitsToMinimizeStalling = true
        alignState = .idle
        preparedTransition = transition
        preparedTitle = title
        // Both items' audio tracks are loaded ahead, so the handover can set their volume ramps in
        // the same instant it starts rather than waiting on a load.
        if transition.overlap > 0 {
            loadMixes(of: [next, player.currentItem], tapped: transition.usesFilters)
        }
    }

    /// Loads both items' audio tracks ahead of a handover, and puts the tap in their mix when the
    /// transition filters, so neither has to be changed while it plays.
    private func loadMixes(of items: [AVPlayerItem?], tapped: Bool) {
        for item in items.compactMap({ $0 }) {
            Task { tapped ? await ItemMix.of(item).enableTap() : await ItemMix.of(item).load() }
        }
    }

    /// Changes how the prepared track will take over (its analysis arrived after it was prepared).
    /// Ignored once the handover is being set up, or when nothing is prepared.
    public func updatePreparedTransition(_ transition: TransitionSpec) {
        guard preparedTransition != nil, alignState == .idle, preparedTransition != transition else { return }
        preparedTransition = transition
        if transition.style == .beatBlend { idle.currentItem?.audioTimePitchAlgorithm = .spectral }
        if transition.overlap > 0 {
            loadMixes(of: [idle.currentItem, player.currentItem], tapped: transition.usesFilters)
        }
    }

    /// Drops the prepared track, if any.
    public func clearPrepared() {
        pendingPrepare = nil
        alignState = .idle
        guard preparedTransition != nil else { return }
        preparedTransition = nil
        idle.replaceCurrentItem(with: nil)
    }

    private func item(for stream: SourceStream, cacheKey: String?) -> AVPlayerItem {
        let owner = WeakItem()
        let asset = if let cacheKey {
            AudioCache.shared.asset(for: stream, key: cacheKey, onRefused: { [weak self, owner] in
                Task { @MainActor in
                    guard let self, let item = owner.item else { return }
                    self.rangeRefused(item)
                }
            })
        } else if stream.headers.isEmpty {
            AVURLAsset(url: stream.url)
        } else {
            AVURLAsset(url: stream.url, options: ["AVURLAssetHTTPHeaderFieldsKey": stream.headers])
        }

        let item = AVPlayerItem(asset: asset)
        owner.item = item
        // A small target gets audio out sooner: on device a fresh item sat 1.4 s in
        // `WaitingWhileEvaluatingBufferingRate` before playing (Logging trace). Once the clock moves the
        // target goes back to the system default, so the rest of the track buffers deeply instead of
        // living 2 s ahead of a stall. Same split SmartTube's iOS player uses.
        item.preferredForwardBufferDuration = 0.5
        // End where the service says the file ends. AVFoundation estimates a fragmented MP4's length
        // (measured at up to twice the real one), so the item never reached its *own* end: the clock
        // ran on past the last byte, no did-play-to-end arrived, and the queue never advanced.
        if let duration = stream.durationSeconds, duration > 0 {
            item.forwardPlaybackEndTime = CMTime(seconds: duration, preferredTimescale: 600)
        }
        item.allowedAudioSpatializationFormats = spatializationFormats
        // Tapped only while the equalizer is on; switching it on taps playing items then.
        if Equalizer.shared.isEnabled {
            Task { await Equalizer.shared.attach(to: item) }
        }
        return item
    }

    /// Items whose file the server refused while they were not the current one (the idle deck).
    private var refusedItems = Set<ObjectIdentifier>()

    /// The server refused a later range of the current item's file. Playing on would end in a stall at
    /// the end of the buffered part, so this is a failure now, carrying where it happened.
    private func rangeRefused(_ item: AVPlayerItem) {
        guard isCurrent(item) else {
            refusedItems.insert(ObjectIdentifier(item))
            return
        }
        let position = player.currentTime().seconds
        PerfLog.warning("[CACHE] '\(currentTitle)': the server refuses the rest of this file (playing at \(String(format: "%.1f", position)) s); falling back")
        onPlaybackFailed?(PlaybackError.rangeRefused(at: position.isFinite ? position : 0))
    }

    /// Where an item stops: the service's stated length when it gave one, else the file's own.
    private static func end(of item: AVPlayerItem) -> Double? {
        if item.forwardPlaybackEndTime.isNumeric { return item.forwardPlaybackEndTime.seconds }
        return item.duration.isNumeric ? item.duration.seconds : nil
    }

    // MARK: - Handover

    /// The current track reached its end: the prepared one takes over at once, or the queue is told.
    private func trackEnded() {
        if !handOver(fade: 0) {
            onPlaybackEnded?()
        }
    }

    /// Starts the fade into the prepared track once the current one is that close to its end.
    private func startFadeIfDue(at seconds: Double) {
        guard let spec = preparedTransition, spec.overlap > 0, transport.isPlaying,
              let item = player.currentItem, let end = Self.end(of: item)
        else { return }
        let fade = spec.overlap
        // An explicit start time (AutoMix's beat blend, or a saved edit of any style) opens the
        // incoming track at its cue on that moment of this one; without it the fade ends with the track.
        if let start = spec.startTime {
            startAlignedIfDue(spec, start: start, at: seconds, end: end)
            return
        }
        let length = Crossfade.length(fade, trackLength: end)
        if seconds >= end - length {
            // The remaining time, not the full length: a late tick must not fade past the end.
            handOver(fade: max(end - seconds, 0))
        }
    }

    /// The beat-aligned handover, in two steps. A few seconds ahead the idle deck is seeked to its
    /// cue and prerolled; just before the outgoing track reaches `start` the incoming one is
    /// scheduled against the host clock, so it begins on that beat rather than on the next tick.
    /// If the deck is not ready in time, the plain fade runs instead.
    private func startAlignedIfDue(_ spec: TransitionSpec, start: Double, at seconds: Double, end: Double) {
        if alignState == .idle, seconds >= start - Self.alignPrep { prepareAligned(spec) }
        guard seconds >= start - Self.alignLead else { return }
        switch alignState {
        case .ready:
            handOver(fade: spec.overlap, aligned: spec)
        case .preparing where seconds < start - 0.1:
            return
        default:
            PerfLog.warning("[AUTOMIX] incoming deck not ready for a beat-aligned start (\(alignState), at \(String(format: "%.2f", seconds)) s, opens \(String(format: "%.2f", start)) s, ends \(String(format: "%.2f", end)) s); plain fade instead")
            handOver(fade: min(spec.overlap, max(end - seconds, 0)))
        }
    }

    private func prepareAligned(_ spec: TransitionSpec) {
        guard let item = idle.currentItem, item.status == .readyToPlay else { return }
        alignState = .preparing
        let incoming = idle
        incoming.automaticallyWaitsToMinimizeStalling = false
        let cue = CMTime(seconds: spec.incomingCue, preferredTimescale: 48000)
        incoming.seek(to: cue, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] seeked in
            guard seeked else {
                Task { @MainActor in self?.alignState = .failed }
                return
            }
            incoming.preroll(atRate: spec.incomingRate) { prerolled in
                Task { @MainActor in self?.alignState = prerolled ? .ready : .failed }
            }
        }
    }

    /// Makes the prepared track the current one, fading over `fade` seconds. `aligned` is the plan
    /// when the incoming track starts on a beat of this one instead of now. `false` when there was
    /// nothing usable prepared.
    @discardableResult
    private func handOver(fade: Double, aligned: TransitionSpec? = nil) -> Bool {
        guard let spec = preparedTransition else { return false }
        preparedTransition = nil
        alignState = .idle
        cancelRateEase()
        guard let next = idle.currentItem, next.status != .failed, isPreparedStillNext?() ?? true else {
            idle.replaceCurrentItem(with: nil)
            return false
        }

        let outgoing = player
        // Before the incoming track plays a frame: its volume ramp must already be in its mix.
        let ramped = fade > 0 && rampFade(from: outgoing, to: idle, over: fade, plan: spec, aligned: aligned != nil)
        PerfLog.info("Handing over to the prepared track (fade \(String(format: "%.1f", fade)) s, \(fade == 0 ? "gapless" : ramped ? "ramped" : "stepped")\(aligned != nil ? ", on a beat" : ""))")
        removeItemObservers()
        live = 1 - live
        let trace = PlaybackStartTrace(title: preparedTitle)
        trace.detail(next.status == .readyToPlay ? "prepared=ready" : "prepared=loading")
        trace.detail(fade > 0 ? (ramped ? "crossfade=ramped" : "crossfade") : "gapless")
        player.volume = fade > 0 && !ramped ? 0 : 1
        var wait = 0.0
        if let aligned, ramped {
            // Read both clocks together: the outgoing track's position now, and the host time it
            // corresponds to. The incoming track is told to be at its cue at the host time the
            // outgoing one reaches `start`.
            let position = outgoing.currentTime().seconds
            let now = CMClockGetTime(CMClockGetHostTimeClock())
            wait = max((aligned.startTime ?? position) - position, 0) / max(Double(outgoing.rate), 0.1)
            let begin = CMTimeAdd(now, CMTime(seconds: wait, preferredTimescale: 1_000_000_000))
            player.setRate(aligned.incomingRate, time: CMTime(seconds: aligned.incomingCue, preferredTimescale: 48000), atHostTime: begin)
            trace.detail("on a beat")
            verifyAlignment(begin, cue: aligned.incomingCue, rate: aligned.incomingRate)
        } else {
            player.play()
        }
        transport.isPlaying = true
        progress.currentTime = aligned.map(\.incomingCue) ?? player.currentTime().seconds
        // Before observing the new item: the queue's bookkeeping for the new track has to be in
        // place when that item's readiness (and its duration) is reported.
        onAdvancedToNext?()
        observe(next)
        startTrace = trace
        currentTitle = preparedTitle
        watchFirstFrame()
        // Refused while it was still the idle deck: it was not current then, so say so now.
        if refusedItems.remove(ObjectIdentifier(next)) != nil { rangeRefused(next) }

        fadingOut = outgoing
        guard fade > 0 else {
            finishFade()
            return true
        }
        if ramped {
            // The audio mixes do the fading; this only ends it (and stops the outgoing deck).
            let settle = aligned.map { _ in spec.incomingRate }
            fadeTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(wait + fade))
                guard !Task.isCancelled else { return }
                self?.finishFade()
                if let settle { self?.easeRate(from: settle) }
            }
            return true
        }
        fadeTask = Task { [weak self] in
            let start = Date()
            while !Task.isCancelled, let self {
                let elapsed = Date().timeIntervalSince(start) / fade
                let gains = Crossfade.gains(at: elapsed)
                outgoing.volume = gains.outgoing
                self.player.volume = gains.incoming
                if elapsed >= 1 {
                    self.finishFade()
                    return
                }
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
        return true
    }

    /// Fades by the items' audio mixes instead of by setting `volume` on a timer: the mix is
    /// applied inside the audio pipeline, in each item's own time, so a busy main thread cannot
    /// make a fade stutter. Both items' ramps are set here, before the incoming track plays.
    ///
    /// `false` when either item's audio track is not loaded yet (or it has none): the caller fades
    /// by `volume` as before.
    private func rampFade(from outgoing: AVPlayer, to incoming: AVPlayer, over fade: Double, plan: TransitionSpec, aligned: Bool) -> Bool {
        guard let outgoingItem = outgoing.currentItem, let incomingItem = incoming.currentItem else { return false }
        let outgoingMix = ItemMix.of(outgoingItem), incomingMix = ItemMix.of(incomingItem)
        guard outgoingMix.isReady, incomingMix.isReady else {
            PerfLog.warning("[AUTOMIX] volume ramps not applied: outgoing audio track \(outgoingMix.isReady ? "loaded" : "not loaded"), incoming \(incomingMix.isReady ? "loaded" : "not loaded")")
            return false
        }
        let start = aligned ? (plan.startTime ?? outgoing.currentTime().seconds) : outgoing.currentTime().seconds
        let cue = aligned ? plan.incomingCue : incoming.currentTime().seconds
        // Turned down to match the track it follows; the cut stays after the fade, for the whole track.
        incomingMix.setBaseGain(plan.incomingGain)
        let speed = aligned ? Double(plan.incomingRate) : 1
        let ramps: (outgoing: [VolumeRamp], incoming: [VolumeRamp])
        if let drawn = plan.volumeCurve, drawn.isValid {
            ramps = VolumeRamp.curve(
                drawn, over: fade, outgoingStart: start, incomingStart: cue,
                outgoingGain: outgoingMix.baseGain, incomingGain: plan.incomingGain, incomingSpeed: speed
            )
        } else if plan.volume == .hold {
            ramps = VolumeRamp.hold(over: fade, outgoingStart: start, outgoingGain: outgoingMix.baseGain)
        } else {
            ramps = VolumeRamp.fade(
                over: fade, outgoingStart: start, incomingStart: cue,
                outgoingGain: outgoingMix.baseGain, incomingGain: plan.incomingGain, incomingSpeed: speed
            )
        }
        outgoingMix.setRamps(ramps.outgoing)
        incomingMix.setRamps(ramps.incoming)
        if plan.usesFilters {
            let filters = FilterAutomation.transition(
                plan.filter, effect: plan.effect, eqCurve: plan.eqCurve, effectCurve: plan.effectCurve, over: fade, outgoingStart: start, incomingStart: cue,
                incomingSpeed: aligned ? Double(plan.incomingRate) : 1
            )
            outgoingMix.setFilters(filters.outgoing)
            incomingMix.setFilters(filters.incoming)
        }
        PerfLog.info("[AUTOMIX] ramps applied: volume \(plan.volume.rawValue), filter \(plan.filter.rawValue), effect \(plan.effect.rawValue), drawn curves volume \(plan.volumeCurve != nil) eq \(plan.eqCurve != nil) effect \(plan.effectCurve != nil), over \(String(format: "%.1f", fade)) s")
        rampedFade = (start, fade)
        return true
    }

    /// Logs how closely the scheduled start was kept: where the incoming track is a second after it
    /// should have begun, against where it should be. This is the clock half of beat alignment (the
    /// planner's grid arithmetic is covered by its tests).
    private func verifyAlignment(_ begin: CMTime, cue: Double, rate: Float) {
        let deck = player
        Task { [weak self] in
            let wait = CMTimeGetSeconds(CMTimeSubtract(begin, CMClockGetTime(CMClockGetHostTimeClock()))) + 1
            try? await Task.sleep(for: .seconds(max(wait, 0)))
            guard !Task.isCancelled, let self, deck === player else { return }
            let now = CMClockGetTime(CMClockGetHostTimeClock())
            let position = deck.currentTime().seconds
            let expected = cue + CMTimeGetSeconds(CMTimeSubtract(now, begin)) * Double(rate)
            PerfLog.info("[AUTOMIX] aligned start: incoming at \(String(format: "%.3f", position)) s, expected \(String(format: "%.3f", expected)) s, off \(Int(((position - expected) * 1000).rounded())) ms")
        }
    }

    // MARK: - Tempo easing

    /// Brings the incoming track's rate back to 1 once the overlap is over, so only the blend runs
    /// at the matched tempo and the track is then heard as it was made.
    private func easeRate(from rate: Float) {
        guard abs(rate - 1) > 0.001 else { return }
        rateEase?.cancel()
        let steps = 20
        rateEase = Task { [weak self] in
            for step in 1 ... steps {
                try? await Task.sleep(for: .seconds(Self.easeDuration / Double(steps)))
                // Setting a rate on a paused player would resume it.
                guard !Task.isCancelled, let self, transport.isPlaying else { return }
                let t = Float(step) / Float(steps)
                player.rate = rate + (1 - rate) * (t * t * (3 - 2 * t))
            }
            self?.rateEase = nil
        }
    }

    private func cancelRateEase() {
        guard rateEase != nil else { return }
        rateEase?.cancel()
        rateEase = nil
        if transport.isPlaying { player.rate = 1 }
    }

    /// Ends a running fade at once: the outgoing track stops, the incoming one is at full volume.
    ///
    /// `quickly` is for a skip or a seek in the middle of a ramped fade: the outgoing track fades
    /// the rest of the way out over `quickFade` rather than being cut, and the deck is released when
    /// that is done.
    private func finishFade(quickly: Bool = false) {
        fadeTask?.cancel()
        fadeTask = nil
        guard let outgoing = fadingOut else { return }
        if quickly, let fade = rampedFade, let item = outgoing.currentItem {
            let now = outgoing.currentTime().seconds
            let gain = Crossfade.gains(at: (now - fade.outgoingStart) / fade.length).outgoing
            ItemMix.of(item).setRamps([VolumeRamp(from: gain, to: 0, start: now, duration: Self.quickFade)])
            PerfLog.info("Fade cut short: the outgoing track leaves from \(String(format: "%.2f", gain)) over \(Self.quickFade) s")
            rampedFade = nil
            fadeTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(Self.quickFade))
                guard !Task.isCancelled else { return }
                self?.finishFade()
            }
            return
        }
        fadingOut = nil
        outgoing.pause()
        outgoing.replaceCurrentItem(with: nil)
        outgoing.volume = 1
        outgoing.automaticallyWaitsToMinimizeStalling = true
        player.volume = 1
        player.automaticallyWaitsToMinimizeStalling = true
        if rampedFade != nil {
            rampedFade = nil
            if let item = player.currentItem {
                // Both would replay if the listener went back into the start of the track.
                ItemMix.of(item).setRamps([])
                ItemMix.of(item).setFilters(nil)
            }
        }
        if let pending = pendingPrepare {
            pendingPrepare = nil
            prepareNext(pending.stream, cacheKey: pending.cacheKey, transition: pending.transition, title: pending.title)
        }
    }

    public func resume() {
        player.play()
        transport.isPlaying = true
    }

    public func pause() {
        finishFade()
        player.pause()
        transport.isPlaying = false
    }

    public func togglePlayPause() {
        if transport.isPlaying {
            pause()
        } else {
            resume()
        }
    }

    public func seek(to seconds: Double) {
        finishFade(quickly: true)
        cancelRateEase()
        player.seek(
            to: CMTime(seconds: seconds, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
        progress.currentTime = seconds
    }

    public func stop() {
        finishFade()
        cancelRateEase()
        clearPrepared()
        player.pause()
        // Observers are torn down *before* the item is detached. `replaceCurrentItem(with: nil)` can
        // make the outgoing item report a failure, and a stopped player has no current item to fail.
        removeItemObservers()
        player.replaceCurrentItem(with: nil)
        transport.isPlaying = false
        transport.isBuffering = false
        progress.currentTime = 0
        hasAdvanced = false
        startTrace = nil
        stopWatchingFirstFrame()
        stallBegan = nil
    }

    // MARK: - Observation

    /// One periodic observer for the lifetime of the engine.
    ///
    /// Writes only to `ProgressState`, which nothing but the scrubber observes. That isolation is
    /// what keeps a 30 Hz tick from invalidating the entire player UI — see `PlayerState.swift`.
    private func observeTimeUpdates() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObservers = decks.map { deck in
            deck.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
            return deck.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self, weak deck] time in
                MainActor.assumeIsolated {
                    // Only the live deck drives the clock; the other is idle or fading out.
                    guard let self, deck === self.player else { return }
                    self.progress.currentTime = time.seconds
                    self.onTick?(time.seconds)
                    if !self.hasAdvanced, time.seconds > 0, self.player.timeControlStatus == .playing {
                        self.hasAdvanced = true
                        self.player.currentItem?.preferredForwardBufferDuration = 0
                        self.finishStartTrace()
                    }
                    self.clearBufferingIfRecovered()
                    self.startFadeIfDue(at: time.seconds)
                }
            }
        }
    }

    private func watchFirstFrame() {
        stopWatchingFirstFrame()
        guard startTrace != nil else { return }
        let deck = player
        let token = deck.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 50), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, deck === self.player, time.seconds > 0, deck.timeControlStatus == .playing else { return }
                self.finishStartTrace()
            }
        }
        firstFrameWatch = (deck, token)
    }

    private func stopWatchingFirstFrame() {
        guard let watch = firstFrameWatch else { return }
        firstFrameWatch = nil
        watch.deck.removeTimeObserver(watch.token)
    }

    /// The first audible frame: logs the start's summary.
    private func finishStartTrace() {
        startTrace?.finish(item: player.currentItem)
        startTrace = nil
        // Not from inside the observer's own callback.
        Task { @MainActor [weak self] in
            guard let self else { return }
            stopWatchingFirstFrame()
            if fadingOut == nil, let pending = pendingPrepare {
                pendingPrepare = nil
                prepareNext(pending.stream, cacheKey: pending.cacheKey, transition: pending.transition, title: pending.title)
            }
        }
    }

    /// Clears the buffering flag once the current item is rendering again.
    ///
    /// Without this the flag set by a stall would stay on until the next track, which is worse than
    /// not reporting the stall at all.
    private func clearBufferingIfRecovered() {
        guard transport.isBuffering, player.timeControlStatus == .playing else { return }
        transport.isBuffering = false
        if let began = stallBegan {
            stallBegan = nil
            let lasted = PlaybackStartTrace.ms(ContinuousClock.now - began)
            PerfLog.warning("[STALL] recovered after \(lasted) ms at \(String(format: "%.1f", player.currentTime().seconds)) s")
        }
    }

    /// Logs why the live deck is waiting while a start is being timed: the difference between
    /// "evaluating buffering rate" and "no item yet" is the difference between two different fixes.
    private func observeWaitingReasons() {
        waitObservations = decks.map { deck in
            deck.observe(\.timeControlStatus, options: [.new]) { [weak self] deck, _ in
                let status = deck.timeControlStatus
                let reason = deck.reasonForWaitingToPlay?.rawValue
                Task { @MainActor [weak self, weak deck] in
                    guard let self, let deck, deck === self.player,
                          let trace = self.startTrace, !trace.isFinished
                    else { return }
                    switch status {
                    case .waitingToPlayAtSpecifiedRate:
                        trace.event("waiting: \(reason.map(Self.shortReason) ?? "unknown")")
                    case .playing:
                        trace.event("rate 1 (clock not moved yet)")
                    case .paused:
                        trace.event("paused")
                    @unknown default:
                        break
                    }
                }
            }
        }
    }

    private nonisolated static func shortReason(_ raw: String) -> String {
        raw.replacingOccurrences(of: "AVPlayerWaiting", with: "").replacingOccurrences(of: "Reason", with: "")
    }

    private func observe(_ item: AVPlayerItem) {
        // Nothing observed for the outgoing item survives: an item that is no longer current must not
        // be able to report an end, a failure or a stall.
        removeItemObservers()

        hasAdvanced = false

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self, weak item] _ in
            MainActor.assumeIsolated {
                guard let self, self.isCurrent(item) else { return }
                self.trackEnded()
            }
        }

        stalledObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: item,
            queue: .main
        ) { [weak self, weak item] _ in
            MainActor.assumeIsolated {
                guard let self, self.isCurrent(item) else { return }
                // A stall before the item ever advanced is a slow start, not a stall mid-playback.
                guard self.hasAdvanced else { return }
                // A stall in the last seconds before the stated end is the end of the data: the
                // stated length runs a fraction past the last audio sample, so playback waits there
                // for bytes that do not exist and `forwardPlaybackEndTime` is never reached.
                if let item, item.forwardPlaybackEndTime.isNumeric,
                   self.player.currentTime().seconds >= item.forwardPlaybackEndTime.seconds - 2
                {
                    self.trackEnded()
                    return
                }
                self.transport.isBuffering = true
                self.stallBegan = .now
                let position = String(format: "%.1f", self.player.currentTime().seconds)
                PerfLog.warning("[STALL] '\(self.currentTitle)' stalled at \(position) s; waiting for data")
            }
        }

        // `.initial` too: a prepared item that takes over is often ready already.
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            MainActor.assumeIsolated {
                guard let self, self.isCurrent(item) else { return }
                switch item.status {
                case .readyToPlay:
                    self.transport.isBuffering = false
                    self.startTrace?.phase("ready")
                    self.onReadyForPlayback?(item)
                case .failed:
                    self.transport.isBuffering = false
                    self.transport.isPlaying = false
                    let error = item.error ?? PlaybackError.unknown
                    // AVFoundation reports most stream failures as -11800 "unknown error"; the cause
                    // (an OSStatus such as -12660 for HTTP 403) is only in the underlying error and the
                    // item's error log, so both are logged. Host only — the URL is a signed credential.
                    let ns = error as NSError
                    let underlying = (ns.userInfo[NSUnderlyingErrorKey] as? NSError).map { "\($0.domain) \($0.code)" } ?? "none"
                    let event = item.errorLog()?.events.last
                    if let trace = self.startTrace {
                        PerfLog.error("[START-FAIL] '\(trace.title)' +\(PlaybackStartTrace.ms(trace.elapsed)) ms: \(ns.domain) \(ns.code)")
                        self.startTrace = nil
                    }
                    PerfLog.error(
                        "Playback failed: \(ns.domain) \(ns.code) underlying=\(underlying)"
                            + " http=\(event?.errorStatusCode ?? 0) \(event?.errorDomain ?? "")"
                            + " \(event?.errorComment ?? "") host=\((item.asset as? AVURLAsset)?.url.host ?? "?")"
                    )
                    self.onPlaybackFailed?(error)
                default:
                    self.transport.isBuffering = true
                }
            }
        }
    }

    /// Whether an event for `item` still belongs to the item playback is using.
    ///
    /// The observers are created per item, but an item can be detached *while it is still loading* —
    /// by `stop()`, or by a replacement racing that item's first `readyToPlay` — and a detached item
    /// still reports its status and its failures. Without this check an outgoing item's late failure
    /// is indistinguishable from the current item failing: it would re-resolve the track the user
    /// just asked for, or write a duration for a track that is no longer playing.
    private func isCurrent(_ item: AVPlayerItem?) -> Bool {
        PlaybackItemScope.isCurrent(eventItem: item, currentItem: player.currentItem)
    }

    private func removeItemObservers() {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        if let stalledObserver {
            NotificationCenter.default.removeObserver(stalledObserver)
            self.stalledObserver = nil
        }
        statusObservation?.invalidate()
        statusObservation = nil
    }

    /// Tears down observers.
    ///
    /// Explicit rather than in `deinit`: this type is `@MainActor`, and `deinit` is nonisolated, so
    /// it cannot touch the stored observers at all. The owner calls this when playback is finished
    /// with — which is also the only point at which teardown ordering is actually knowable.
    public func teardown() {
        for (deck, observer) in zip(decks, timeObservers) {
            deck.removeTimeObserver(observer)
        }
        timeObservers = []
        stop()
    }
}

/// Whether a player-item event belongs to the item playback is using.
///
/// A value type with one pure function, separated from `PlaybackEngine` so the rule that makes the
/// item-scoped callbacks safe is testable without a running player. It is the guard behind three
/// requirements at once: an outgoing item's failure cannot disturb newer playback, an outgoing
/// item's readiness cannot rewrite the current timeline, and a stall is only ever reported for the
/// item that is actually playing.
enum PlaybackItemScope {
    static func isCurrent(eventItem: AVPlayerItem?, currentItem: AVPlayerItem?) -> Bool {
        guard let eventItem, let currentItem else { return false }
        return eventItem === currentItem
    }
}

/// Lets the cache loader's refusal callback find the item it belongs to, which is made after the asset.
private final class WeakItem: @unchecked Sendable {
    weak var item: AVPlayerItem?
}

public enum PlaybackError: Error, LocalizedError {
    case unknown
    /// The server served the start of the file and refuses the rest, from `at` seconds on.
    case rangeRefused(at: Double)

    public var errorDescription: String? {
        switch self {
        case .unknown: String(localized: "Playback failed for an unknown reason.")
        case .rangeRefused: String(localized: "The server stopped serving this stream part-way through.")
        }
    }
}
#endif
