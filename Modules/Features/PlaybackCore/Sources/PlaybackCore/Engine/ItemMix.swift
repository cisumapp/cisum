#if canImport(AVFoundation) // Apple audio stack. Android: Media3 engine in Kotlin; analysis is phase 5 (docs/ANDROID-ARCHITECTURE.md)
//
//  ItemMix.swift
//  PlaybackCore
//
//  The one place an item's audio mix is built.
//

import AVFoundation
import MediaToolbox
import ObjectiveC

/// What an `AVPlayerItem`'s `audioMix` holds: the equalizer's tap and, during a handover, volume
/// ramps.
///
/// An item has one audio mix, and whoever sets it last wins. The equalizer used to set it alone;
/// once fades ride the same mix, a second writer would silently drop the tap (or the fade). So both
/// ask this type, which keeps what each wants and rebuilds the whole mix from it.
@MainActor
final class ItemMix {
    private static var key: UInt8 = 0

    /// The item's mix state, made on first use and kept for the item's life.
    static func of(_ item: AVPlayerItem) -> ItemMix {
        if let existing = objc_getAssociatedObject(item, &key) as? ItemMix { return existing }
        let made = ItemMix(item)
        objc_setAssociatedObject(item, &key, made, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return made
    }

    private weak var item: AVPlayerItem?
    private var track: AVAssetTrack?
    private var loading: Task<Void, Never>?
    private var tap: MTAudioProcessingTap?
    private(set) var hasTap = false
    private var ramps: [VolumeRamp] = []
    /// The item's volume outside any ramp: below 1 when it was turned down to match the track it
    /// followed (loudness matching), and kept for the rest of the track.
    private(set) var baseGain: Float = 1
    /// What the item's tap filters with, set during a transition.
    private let automation = TapAutomation()

    private init(_ item: AVPlayerItem) {
        self.item = item
    }

    /// Whether ramps can be applied this instant: the item's audio track is known. An item that
    /// is still opening (or has no audio track, as with an HLS manifest) is not ready.
    var isReady: Bool { track != nil }

    /// Loads the audio track, once, and publishes whatever was asked for meanwhile.
    func load() async {
        if track == nil {
            if loading == nil, let asset = item?.asset {
                loading = Task { [weak self] in
                    let loaded = try? await asset.loadTracks(withMediaType: .audio).first
                    self?.track = loaded
                }
            }
            await loading?.value
        }
        publish()
    }

    /// Puts the equalizer's tap in the mix.
    func enableTap() async {
        hasTap = true
        await load()
    }

    /// Replaces the item's ramps; an empty list removes them. A no-op until the track is loaded
    /// (`isReady`), and published by `load` once it is.
    func setRamps(_ new: [VolumeRamp]) {
        ramps = new
        publish()
    }

    /// Sets the filters the item's tap runs; `nil` removes them. Needs the tap (`enableTap`) in
    /// the mix, and puts it there when it is not.
    func setFilters(_ filters: FilterAutomation?) {
        automation.set(filters)
        if filters != nil, !hasTap {
            hasTap = true
            publish()
        }
    }

    /// Sets the volume the item plays at outside its ramps.
    func setBaseGain(_ gain: Float) {
        baseGain = gain
        publish()
    }

    private func publish() {
        guard let item, let track else { return }
        if hasTap, tap == nil { tap = Equalizer.makeTap(automation: automation) }
        let mix = Self.mix(track: track, tap: hasTap ? tap : nil, ramps: ramps, baseGain: baseGain)
        // Setting nil on an item with no mix still costs the pipeline a reconfigure.
        if mix != nil || item.audioMix != nil { item.audioMix = mix }
    }

    /// `nil` when there is nothing to put in it.
    static func mix(track: AVAssetTrack, tap: MTAudioProcessingTap?, ramps: [VolumeRamp], baseGain: Float = 1) -> AVAudioMix? {
        guard tap != nil || !ramps.isEmpty || baseGain != 1 else { return nil }
        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.audioTapProcessor = tap
        if baseGain != 1 { parameters.setVolume(baseGain, at: .zero) }
        for ramp in ramps {
            parameters.setVolumeRamp(
                fromStartVolume: ramp.from,
                toEndVolume: ramp.to,
                timeRange: CMTimeRange(
                    start: CMTime(seconds: ramp.start, preferredTimescale: 48000),
                    duration: CMTime(seconds: ramp.duration, preferredTimescale: 48000)
                )
            )
        }
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]
        return mix
    }
}
#endif
