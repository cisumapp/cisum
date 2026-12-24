//
//  PlayerThemeSettings.swift
//  Player
//

import Observation
import SwiftUI

/// What the iOS 26 lock screen shows behind a song that has no video of its own (and, when the
/// user asks, behind every song). Rendered once per cover into a short loop kept on the device.
public enum LockScreenStyle: String, CaseIterable, Sendable {
    /// The player's vinyl, turning.
    case vinyl
    /// The cover breathing, with warm and cool light and grain.
    case breathing

    public var title: String {
        switch self {
        case .vinyl: String(localized: "Vinyl")
        case .breathing: String(localized: "Breathing Cover")
        }
    }
}

/// Which player theme the user has chosen.
///
/// Persisted immediately rather than debounced: unlike a slider, this changes at most once per
/// user decision, and losing it because the app was suspended would be worse than the write.
@MainActor
@Observable
public final class PlayerThemeSettings {
    public static let shared = PlayerThemeSettings()

    public var selected: PlayerThemeID {
        didSet {
            guard selected != oldValue else { return }
            defaults.set(selected.rawValue, forKey: Key.selected)
        }
    }

    /// The Animated Artwork theme redrawn as ASCII art: its video, or the cover standing in for
    /// one. The Vinyl theme ignores it.
    public var asciiArtwork: Bool {
        didSet {
            guard asciiArtwork != oldValue else { return }
            defaults.set(asciiArtwork, forKey: Key.asciiArtwork)
        }
    }

    /// One ASCII character's height in points: smaller is finer detail (and more characters to
    /// draw), bigger is coarser. Its width follows at the usual 2:3.
    public var asciiCellHeight: Double {
        didSet {
            guard asciiCellHeight != oldValue else { return }
            defaults.set(asciiCellHeight, forKey: Key.asciiCellHeight)
        }
    }

    /// How strong the film grain on a cover without animated artwork is.
    public var coverGrain: Double {
        didSet {
            guard coverGrain != oldValue else { return }
            defaults.set(coverGrain, forKey: Key.coverGrain)
        }
    }

    /// How fast a cover without animated artwork breathes; 1 is normal.
    public var breatheSpeed: Double {
        didSet {
            guard breatheSpeed != oldValue else { return }
            defaults.set(breatheSpeed, forKey: Key.breatheSpeed)
        }
    }

    /// What the lock screen shows for a song with no video.
    public var lockScreenStyle: LockScreenStyle {
        didSet {
            guard lockScreenStyle != oldValue else { return }
            defaults.set(lockScreenStyle.rawValue, forKey: Key.lockScreenStyle)
        }
    }

    /// Show that on every song, even one with Apple Music motion artwork or a Spotify Canvas.
    public var lockScreenAlways: Bool {
        didSet {
            guard lockScreenAlways != oldValue else { return }
            defaults.set(lockScreenAlways, forKey: Key.lockScreenAlways)
        }
    }

    public static let asciiCellHeightRange: ClosedRange<Double> = 6 ... 18
    public static let coverGrainRange: ClosedRange<Double> = 0 ... 0.12
    public static let breatheSpeedRange: ClosedRange<Double> = 0.25 ... 3

    public var asciiCell: CGSize {
        CGSize(width: asciiCellHeight * 2 / 3, height: asciiCellHeight)
    }

    /// Everything the Player Appearance screen edits, as one value: the screen works on a copy and
    /// only writes it back on Save.
    public struct Appearance: Equatable, Sendable {
        public var theme: PlayerThemeID
        public var asciiArtwork: Bool
        public var asciiCellHeight: Double
        public var coverGrain: Double
        public var breatheSpeed: Double
        public var lockScreenStyle: LockScreenStyle
        public var lockScreenAlways: Bool

        public static let standard = Appearance(
            theme: .default, asciiArtwork: false, asciiCellHeight: 9, coverGrain: 0.04, breatheSpeed: 1,
            lockScreenStyle: .vinyl, lockScreenAlways: false
        )
    }

    public var appearance: Appearance {
        get {
            Appearance(
                theme: selected, asciiArtwork: asciiArtwork, asciiCellHeight: asciiCellHeight,
                coverGrain: coverGrain, breatheSpeed: breatheSpeed,
                lockScreenStyle: lockScreenStyle, lockScreenAlways: lockScreenAlways
            )
        }
        set {
            selected = newValue.theme
            asciiArtwork = newValue.asciiArtwork
            asciiCellHeight = newValue.asciiCellHeight
            coverGrain = newValue.coverGrain
            breatheSpeed = newValue.breatheSpeed
            lockScreenStyle = newValue.lockScreenStyle
            lockScreenAlways = newValue.lockScreenAlways
        }
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // An unrecognised stored value means a theme was removed or renamed between builds.
        // Falling back is correct; the raw values are fixed precisely so this stays rare.
        self.selected = (defaults.string(forKey: Key.selected))
            .flatMap(PlayerThemeID.init(rawValue:)) ?? .default
        self.asciiArtwork = defaults.bool(forKey: Key.asciiArtwork)
        // A key never written reads 0, which is not a usable value: fall back to the default.
        func stored(_ key: String, _ range: ClosedRange<Double>, _ fallback: Double) -> Double {
            defaults.object(forKey: key) == nil ? fallback : min(max(defaults.double(forKey: key), range.lowerBound), range.upperBound)
        }
        self.asciiCellHeight = stored(Key.asciiCellHeight, Self.asciiCellHeightRange, Appearance.standard.asciiCellHeight)
        self.coverGrain = stored(Key.coverGrain, Self.coverGrainRange, Appearance.standard.coverGrain)
        self.breatheSpeed = stored(Key.breatheSpeed, Self.breatheSpeedRange, Appearance.standard.breatheSpeed)
        self.lockScreenStyle = defaults.string(forKey: Key.lockScreenStyle).flatMap(LockScreenStyle.init(rawValue:))
            ?? Appearance.standard.lockScreenStyle
        self.lockScreenAlways = defaults.bool(forKey: Key.lockScreenAlways)
    }

    private enum Key {
        static let selected = "player.theme.selected"
        static let asciiArtwork = "player.artwork.ascii"
        static let asciiCellHeight = "player.artwork.ascii.cellHeight"
        static let coverGrain = "player.artwork.grain"
        static let breatheSpeed = "player.artwork.breatheSpeed"
        static let lockScreenStyle = "player.lockScreen.style"
        static let lockScreenAlways = "player.lockScreen.always"
    }
}

/// Renders the selected theme.
///
/// A `PlayerTheme` has associated types, so it cannot be stored in a variable of protocol type.
/// This switches on the id instead — which also keeps the set of themes checked by the compiler,
/// so adding a case here without implementing it is a build error rather than a runtime surprise.
#if os(iOS)
@MainActor
enum PlayerThemeRenderer {
    @ViewBuilder
    static func background(
        _ id: PlayerThemeID,
        expanded: Bool,
        fullyExpanded: Bool,
        collapsedHeight: CGFloat
    ) -> some View {
        switch id {
        case .default, .animatedArtwork:
            DefaultPlayerTheme(showsMotionArtwork: id == .animatedArtwork).background(
                expanded: expanded,
                fullyExpanded: fullyExpanded,
                collapsedHeight: collapsedHeight
            )
            .modifier(OnMediaAppearance(active: expanded))
        }
    }

    @ViewBuilder
    static func miniPlayer(
        _ id: PlayerThemeID,
        expanded: Binding<Bool>,
        namespace: Namespace.ID
    ) -> some View {
        switch id {
        case .default, .animatedArtwork:
            DefaultPlayerTheme().miniPlayer(expanded: expanded, namespace: namespace)
        }
    }

    @ViewBuilder
    static func expanded(
        _ id: PlayerThemeID,
        expanded: Bool,
        size: CGSize,
        namespace: Namespace.ID
    ) -> some View {
        switch id {
        case .default:
            DefaultPlayerTheme().expanded(expanded: expanded, size: size, namespace: namespace)
                .modifier(OnMediaAppearance(active: true))
        case .animatedArtwork:
            ArtworkNowPlayingView(isPlayerExpanded: expanded, size: size, namespace: namespace)
                .modifier(OnMediaAppearance(active: true))
        }
    }
}

/// The open player always sits on artwork under a dark scrim, so it renders as dark mode in either
/// system appearance: its materials go dark and every token resolves to its light ink. In light mode
/// it was mixing near-black `.primary` lyrics with the controls' white. The collapsed pill keeps
/// following the app.
private struct OnMediaAppearance: ViewModifier {
    let active: Bool
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.environment(\.colorScheme, active ? .dark : colorScheme)
    }
}
#endif
