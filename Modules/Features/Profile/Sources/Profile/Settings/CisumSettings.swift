//
//  CisumSettings.swift
//  Profile
//
//  What Settings contains, declared with SettingsKit (https://github.com/Aeastr/SettingsKit, MIT).
//  SettingsKit owns the page tree, the search index and navigation state; `SettingsPresentation`
//  draws it: a sidebar on the Mac's Settings window, a form inside the app's own stack elsewhere.
//

import Caching
import Models
import Networking
import Player
import SettingsKit
import SwiftUI
import Utilities

/// How Settings is laid out.
public enum SettingsLayout: Sendable {
    /// A form of grouped rows that pushes onto the surrounding navigation stack: iOS, and the Mac's
    /// main window, which already has a sidebar of its own.
    case embedded
    /// A sidebar of pages beside the selected page: the Mac's Settings window. Falls back to
    /// `embedded` off the Mac.
    case sidebar
}

struct CisumSettings: SettingsContainer {
    let layout: SettingsLayout
    let prefetch: PrefetchSettings
    let playback: PlaybackControlSettings
    let network: NetworkPathMonitor
    let themeSettings: PlayerThemeSettings
    let player: PlayerViewModel

    var body: some View {
        SettingsHost(container: self, title: "Settings") { context in
            SettingsPresentation(context: context, layout: layout, detail: detail(for:))
        }
    }

    /// The value shown at the trailing edge of a page's row, read where the row draws so a change
    /// updates the row and not the search index.
    private func detail(for page: SettingsNode) -> String? {
        switch page.title {
        case "Player Appearance": themeSettings.selected.displayName
        case "Playback": playback.transitionMode.title
        case "AirPods": playback.spatializesStereo ? "Spatial" : nil
        default: nil
        }
    }

    // MARK: - Declarations

    // Reads of observable values stay out of these builders (they would make the index rebuild on
    // every change): the rows that show a live value are small views that read it themselves.
    var settingsBody: some SettingsContent {
        SettingsSection {
            appearance
            playbackPage
            airPods
        }
        SettingsSection {
            networkPage
            #if os(iOS)
            volumeButtons
            #endif
        }
        SettingsSection {
            diagnostics
        }
    }

    private var appearance: some SettingsContent {
        // The editor draws its own screen, with a live preview over its own list.
        SettingsPage("Player Appearance", systemImage: "paintpalette") {
            PlayerAppearanceView(settings: themeSettings)
                .environment(player)
        }
        .settingsTags(["theme", "artwork", "cover", "ascii", "vinyl", "grain", "breathing"])
    }

    private var playbackPage: some SettingsContent {
        SettingsPage("Playback", systemImage: "waveform") {
            SettingsPageIntro(
                symbol: "waveform",
                title: "Playback",
                summary: "How one song hands over to the next, and how it sounds."
            )
            SettingsSection(footer: "AutoMix lines up the beats of two songs when it can tell their tempos, and otherwise crossfades. Songs from the same album never crossfade.") {
                TransitionControls(playback: playback)
                    .indexed("Song Transitions", tags: ["crossfade", "automix", "mix", "fade", "gapless"])
            }
            SettingsSection {
                // A plain link, not a nested SettingsPage: SettingsKit can't find a page nested
                // in another page's section ("Content not available").
                NavigationLink {
                    EqualizerView().modifier(SettingsSurface())
                } label: {
                    Label("Equalizer", systemImage: "slider.vertical.3")
                }
                .indexed("Equalizer", tags: ["eq", "bass", "treble", "preset", "bands"])
            }
        }
        .settingsTags(["crossfade", "transitions"])
    }

    private var airPods: some SettingsContent {
        SettingsPage("AirPods", systemImage: "airpodspro") {
            SettingsPageIntro(
                symbol: "airpodspro",
                title: "AirPods",
                summary: "Spatial audio, and nodding or shaking your head to control playback."
            )
            SettingsSection(footer: "Plays stereo music as spatial audio. Head tracking follows the setting in Control Center.") {
                Toggle("Spatialize Stereo", isOn: Bindable(playback).spatializesStereo)
                    .indexed("Spatialize Stereo", tags: ["spatial audio", "surround", "head tracking"])
            }
            SettingsSection(footer: "With AirPods Pro, AirPods (3rd generation or later) or AirPods Max: nod twice or shake your head. Nodding along to music can look like a double nod.") {
                HeadGestureControls(playback: playback)
                    .indexed("Head Gestures", tags: ["nod", "shake", "double nod", "sensitivity"])
            }
        }
        .settingsTags(["spatial", "head gestures"])
    }

    private var networkPage: some SettingsContent {
        SettingsPage("Prefetch & Network", systemImage: "antenna.radiowaves.left.and.right") {
            SettingsPageIntro(
                symbol: "antenna.radiowaves.left.and.right",
                title: "Prefetch & Network",
                summary: "Load the next songs ahead of time, as much as your connection allows."
            )
            SettingsSection("Prefetch") {
                Toggle("Adaptive Prefetch", isOn: Bindable(prefetch).adaptivePrefetchEnabled)
                    .indexed("Adaptive Prefetch", tags: ["preload", "buffer", "ahead"])
                PrefetchModePicker(prefetch: prefetch)
                    .indexed("Prefetch Mode", tags: ["auto", "metadata", "warmup", "aggressive"])
                SliderRow(
                    "Wi-Fi Prefetch Count",
                    value: Binding(
                        get: { Double(prefetch.wifiPrefetchCount) },
                        set: { prefetch.wifiPrefetchCount = Int($0.rounded()) }
                    ),
                    range: 1 ... 10,
                    step: 1
                ) { "\(Int($0))" }
                    .indexed("Wi-Fi Prefetch Count", tags: ["wifi", "songs ahead"])
                SliderRow(
                    "Cellular Prefetch Count",
                    value: Binding(
                        get: { Double(prefetch.cellularPrefetchCount) },
                        set: { prefetch.cellularPrefetchCount = Int($0.rounded()) }
                    ),
                    range: 1 ... 5,
                    step: 1
                ) { "\(Int($0))" }
                    .indexed("Cellular Prefetch Count", tags: ["mobile data", "songs ahead"])
                Toggle("Suggestion Preload Pipeline", isOn: Bindable(prefetch).suggestionPipelineEnabled)
                    .indexed("Suggestion Preload Pipeline", tags: ["suggestions", "recommendations", "preload"])
            }
            SettingsSection("Connection") {
                NetworkRows(monitor: network)
            }
        }
        .settingsTags(["prefetch", "wifi", "cellular", "data"])
    }

    #if os(iOS)
    private var volumeButtons: some SettingsContent {
        SettingsPage("Volume Buttons", systemImage: "speaker.wave.2") {
            SettingsPageIntro(
                symbol: "speaker.wave.2",
                title: "Volume Buttons",
                summary: "Hold a volume button to skip. Single taps still change the volume."
            )
            SettingsSection(footer: "Skip starts only after the activation delay while playback is active. At exactly 0% or 100% while playing, cisum keeps a tiny headroom reserve so hold-to-skip can still latch reliably.") {
                Toggle("Hold Volume Buttons To Skip", isOn: Bindable(playback).volumeButtonHoldSkipEnabled)
                    .indexed("Hold Volume Buttons To Skip", tags: ["skip", "hardware", "buttons"])
                Toggle("Volume Up Skips Forward", isOn: Bindable(playback).volumeButtonHoldUpSkipsForward)
                    .indexed("Volume Up Skips Forward", tags: ["direction", "next", "previous"])
                Toggle("Lock Volume During Hold", isOn: Bindable(playback).volumeButtonHoldRestoreVolume)
                    .indexed("Lock Volume During Hold", tags: ["restore volume"])
            }
            SettingsSection("Timing") {
                SliderRow(
                    "Activation Delay",
                    value: Bindable(playback).volumeButtonHoldThreshold,
                    range: 0.6 ... 1.2,
                    step: 0.05
                ) { "\(Int($0 * 1000)) ms" }
                    .indexed("Activation Delay", tags: ["hold", "threshold"])
                SliderRow(
                    "Repeat Interval",
                    value: Bindable(playback).volumeButtonHoldRepeatInterval,
                    range: 0.35 ... 0.8,
                    step: 0.05
                ) { "\(Int($0 * 1000)) ms" }
                    .indexed("Repeat Interval", tags: ["hold", "repeat"])
                SliderRow(
                    "Release Timeout",
                    value: Bindable(playback).volumeButtonHoldReleaseTimeout,
                    range: 0.12 ... 0.35,
                    step: 0.01
                ) { "\(Int($0 * 1000)) ms" }
                    .indexed("Release Timeout", tags: ["hold", "release"])
            }
        }
        .settingsTags(["skip", "hardware"])
    }
    #endif

    private var diagnostics: some SettingsContent {
        SettingsPage("Diagnostics", systemImage: "stethoscope") {
            SettingsPageIntro(
                symbol: "stethoscope",
                title: "Diagnostics",
                summary: "What playback is using right now."
            )
            SettingsSection("Active Stream", footer: "The stream playback was handed, including a fallback that replaced the ranked first choice.") {
                DiagnosticRows(player: player)
            }
        }
        .settingsTags(["stream", "bitrate", "codec", "debug"])
    }
}
