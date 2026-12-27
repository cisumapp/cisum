//
//  SettingsComponents.swift
//  Profile
//
//  The rows Settings pages are made of. Each reads the setting it shows in its own `body`, so a
//  drag on a slider redraws that row and not the page tree SettingsKit indexed.
//

import Aesthetics
import Caching
import Networking
import Player
import SwiftUI

// MARK: - Icon tile

/// The Settings app's tinted square: a white symbol on a gradient of the page's colour.
struct SettingsIcon: View {
    let symbol: String
    var size: CGFloat = 29

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.52, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Self.tint(for: symbol).gradient, in: .rect(cornerRadius: size * 0.25, style: .continuous))
            .accessibilityHidden(true)
    }

    static func tint(for symbol: String) -> Color {
        switch symbol {
        case "paintpalette": .pink
        case "waveform": .orange
        case "slider.vertical.3": .purple
        case "airpodspro": .blue
        case "antenna.radiowaves.left.and.right": .green
        case "speaker.wave.2": .indigo
        case "dot.radiowaves.left.and.right": .red
        default: .gray
        }
    }
}

/// A page's header: its tile, name and a line on what is inside.
struct SettingsPageIntro: View {
    let symbol: String
    let title: String
    let summary: String

    var body: some View {
        VStack(spacing: 8) {
            SettingsIcon(symbol: symbol, size: 56)
            Text(title)
                .font(.title2.weight(.bold))
            Text(summary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Slider

/// A label with its value, over a slider.
struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String

    init(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        format: @escaping (Double) -> String
    ) {
        self.title = title
        _value = value
        self.range = range
        self.step = step
        self.format = format
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent(title) {
                Text(format(value)).monospacedDigit()
            }
            CisumSlider(value: $value, in: range, step: step)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Playback

struct TransitionControls: View {
    let playback: PlaybackControlSettings

    var body: some View {
        @Bindable var playback = playback
        Picker("Song Transitions", selection: $playback.transitionMode) {
            ForEach(PlaybackControlSettings.TransitionMode.allCases, id: \.self) { mode in
                Text(mode.title).tag(mode)
            }
        }
        if playback.transitionMode != .off {
            SliderRow(
                playback.transitionMode == .autoMix ? "Length (about)" : String(localized: "Crossfade"),
                value: $playback.crossfadeSeconds,
                range: 0 ... 12,
                step: 1
            ) { $0 == 0 ? String(localized: "None") : "\(Int($0)) s" }
        }
    }
}

struct HeadGestureControls: View {
    let playback: PlaybackControlSettings

    var body: some View {
        @Bindable var playback = playback
        Toggle("Head Gestures", isOn: $playback.headGesturesEnabled)
        if playback.headGesturesEnabled {
            Picker("Double Nod", selection: $playback.nodAction) {
                ForEach(HeadGestureAction.allCases) { Text($0.title).tag($0) }
            }
            Picker("Shake", selection: $playback.shakeAction) {
                ForEach(HeadGestureAction.allCases) { Text($0.title).tag($0) }
            }
            SliderRow(String(localized: "Sensitivity"), value: $playback.headGestureSensitivity, range: 50 ... 200, step: 10) {
                "\(Int($0))%"
            }
        }
    }
}

// MARK: - Network

struct PrefetchModePicker: View {
    let prefetch: PrefetchSettings

    var body: some View {
        @Bindable var prefetch = prefetch
        Picker("Mode", selection: $prefetch.prefetchModeOverride) {
            ForEach(PrefetchModeOverride.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
    }
}

struct NetworkRows: View {
    let monitor: NetworkPathMonitor

    var body: some View {
        LabeledContent("Profile", value: monitor.profileName)
        LabeledContent("Interface", value: monitor.interface.rawValue)
        LabeledContent("Expensive", value: monitor.isExpensive ? String(localized: "Yes") : "No")
        LabeledContent("Constrained", value: monitor.isConstrained ? String(localized: "Yes") : "No")
    }
}

// MARK: - Diagnostics

/// The stream playback was handed, including a fallback that replaced the ranked first choice.
/// Fields the source did not give say so rather than showing a default.
struct DiagnosticRows: View {
    let player: PlayerViewModel

    var body: some View {
        ForEach(ActiveStreamDiagnostic.rows(player.activeStreamState)) { row in
            LabeledContent(row.label, value: row.value)
        }
    }
}
