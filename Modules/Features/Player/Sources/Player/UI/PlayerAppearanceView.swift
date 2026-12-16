//
//  PlayerAppearanceView.swift
//  Player
//
//  Settings > Player Appearance: the player's theme and the look of its artwork, tried on a
//  live preview before anything is saved.
//

import Aesthetics
import SwiftUI

public struct PlayerAppearanceView: View {
    @Environment(PlayerViewModel.self) private var player
    @Environment(\.dismiss) private var dismiss

    private let settings: PlayerThemeSettings
    /// The screen edits this copy; `settings` only changes on Save.
    @State private var draft: PlayerThemeSettings.Appearance
    @State private var confirmsDiscard = false

    public init(settings: PlayerThemeSettings) {
        self.settings = settings
        _draft = State(initialValue: settings.appearance)
    }

    private var hasChanges: Bool { draft != settings.appearance }

    public var body: some View {
        // The preview stays put above the list, so every change can be watched while it is made.
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                AppearancePreview(appearance: draft, url: player.currentImageURL)
                if player.currentImageURL == nil {
                    Text("Play a song to preview with its cover.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 4)

            form
        }
        .background(Color.surfaceBackground.ignoresSafeArea())
        .navigationTitle("Player Appearance")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        // Back would silently throw the edits away: Cancel says so.
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    if hasChanges { confirmsDiscard = true } else { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    settings.appearance = draft
                    dismiss()
                }
                .disabled(!hasChanges)
            }
        }
        #endif
        .confirmationDialog("Discard your changes?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
            Button("Discard Changes", role: .destructive) { dismiss() }
            Button("Keep Editing", role: .cancel) {}
        }
    }

    private var form: some View {
        Form {
            Group {
                Section {
                    Picker("Theme", selection: $draft.theme) {
                        ForEach(PlayerThemeID.allCases) { theme in
                            Text(theme.displayName).tag(theme)
                        }
                    }
                    Text(draft.theme.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if draft.theme == .animatedArtwork {
                    Section {
                        Toggle("ASCII Artwork", isOn: $draft.asciiArtwork)
                        if draft.asciiArtwork {
                            // Coarse on the left, fine on the right: the slider runs the opposite way
                            // to the character's height.
                            let range = PlayerThemeSettings.asciiCellHeightRange
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Detail")
                                CisumSlider(
                                    value: Binding(
                                        get: { range.upperBound + range.lowerBound - draft.asciiCellHeight },
                                        set: { draft.asciiCellHeight = range.upperBound + range.lowerBound - $0.rounded() }
                                    ),
                                    in: range,
                                    step: 1
                                ) {
                                    Text("Detail")
                                } minimumValueLabel: {
                                    Text("Coarse").font(.caption)
                                } maximumValueLabel: {
                                    Text("Fine").font(.caption)
                                }
                            }
                        }
                    } header: {
                        Text("ASCII")
                    } footer: {
                        if draft.asciiArtwork {
                            Text("Finer detail draws more characters, which can use more battery and cost smoothness on older devices. Coarser is lighter but rougher.")
                        }
                    }

                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            LabeledContent("Grain") { Text("\(Int((draft.coverGrain / PlayerThemeSettings.coverGrainRange.upperBound * 100).rounded()))%") }
                            CisumSlider(value: $draft.coverGrain, in: PlayerThemeSettings.coverGrainRange)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            LabeledContent("Breathing Speed") { Text("\(draft.breatheSpeed, specifier: "%.2g")×") }
                            CisumSlider(value: $draft.breatheSpeed, in: PlayerThemeSettings.breatheSpeedRange, step: 0.25)
                        }
                    } header: {
                        Text("Covers Without Animated Artwork")
                    } footer: {
                        Text("Albums with no video breathe slowly instead, with warm and cool light and film grain. Reduce Motion turns this off.")
                    }
                }

                #if os(iOS)
                Section {
                    Picker("Style", selection: $draft.lockScreenStyle) {
                        ForEach(LockScreenStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Toggle("Use on Every Song", isOn: $draft.lockScreenAlways)
                } header: {
                    Text("Lock Screen")
                } footer: {
                    Text("Songs with no animated artwork get this on the lock screen (iOS 26). Turn on Use on Every Song to prefer it over Apple Music and Spotify motion covers.")
                }
                #endif

                Section {
                    Button("Reset to Defaults") { draft = .standard }
                        .disabled(draft == .standard)
                }

                #if os(macOS)
                // The Mac window has no title bar to hold Cancel and Save.
                Section {
                    HStack {
                        Button("Cancel") {
                            if hasChanges { confirmsDiscard = true } else { dismiss() }
                        }
                        Spacer()
                        Button("Save") {
                            settings.appearance = draft
                            dismiss()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!hasChanges)
                    }
                }
                #endif
            }
            .listRowBackground(Color.surfaceRaised)
        }
        .scrollContentBackground(.hidden)
        #if os(macOS)
        // The default Mac form is two loose columns of labels and controls.
        .formStyle(.grouped)
        #endif
    }
}

/// What the player's artwork would look like with `appearance`, drawn by the same views as the
/// player, at the screen's size and scaled down so the characters keep their real proportions.
private struct AppearancePreview: View {
    let appearance: PlayerThemeSettings.Appearance
    let url: URL?

    // A phone screen on iOS; the Mac's backdrop is a wide band, so its preview is too.
    #if os(macOS)
    private static let screen = CGSize(width: 900, height: 420)
    private static let scale = 0.4
    #else
    private static let screen = CGSize(width: 393, height: 560)
    private static let scale = 0.4
    #endif

    var body: some View {
        ZStack {
            Color.black
            switch appearance.theme {
            case .animatedArtwork:
                CoverHero(
                    url: url,
                    showsCover: true,
                    ascii: appearance.asciiArtwork,
                    asciiCell: CGSize(width: appearance.asciiCellHeight * 2 / 3, height: appearance.asciiCellHeight),
                    grain: appearance.coverGrain,
                    speed: appearance.breatheSpeed,
                    animates: true
                )
                .frame(width: Self.screen.width, height: Self.screen.height)
                .scaleEffect(Self.scale)
            case .default:
                VinylDisk(size: 170) {
                    ArtworkImage(url: url, size: 200)
                }
            }
        }
        .frame(width: Self.screen.width * Self.scale, height: Self.screen.height * Self.scale)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.vertical, 8)
        .accessibilityLabel("Preview of the player")
    }
}
