//
//  MixRecipe.swift
//  PlaybackCore
//
//  Spotify-style Mixing: the transition between two tracks of a playlist, kept so it plays the same
//  every time. Plain data; the playlist stores it as a blob and the editor will change it later.
//

import Foundation

/// One saved transition: a `TransitionSpec` for a pair of tracks.
public struct MixRecipe: Codable, Equatable, Sendable {
    public enum Origin: String, Codable, Sendable {
        /// Planned by AutoMix from analysis, and replaceable by a newer plan.
        case auto
        /// Changed by the user: never overwritten.
        case edited
    }

    /// `PlaybackQueue.songKey` of the outgoing and incoming tracks.
    public var fromKey: String
    public var toKey: String
    public var style: TransitionSpec.Style
    public var overlap: Double
    public var startTime: Double?
    public var incomingCue: Double
    public var incomingRate: Float
    public var incomingGain: Float
    public var filter: FilterStyle
    /// Optional so recipes stored before these lanes existed still decode: `nil` is the old behaviour.
    public var volume: VolumeShape?
    public var effect: EffectStyle?
    public var volumeCurve: LaneCurve?
    public var eqCurve: LaneCurve?
    public var effectCurve: LaneCurve?
    public var origin: Origin

    public init(from fromKey: String, to toKey: String, spec: TransitionSpec, origin: Origin = .auto) {
        self.fromKey = fromKey
        self.toKey = toKey
        style = spec.style
        overlap = spec.overlap
        startTime = spec.startTime
        incomingCue = spec.incomingCue
        incomingRate = spec.incomingRate
        incomingGain = spec.incomingGain
        filter = spec.filter
        volume = spec.volume == .fade ? nil : spec.volume
        effect = spec.effect == .none ? nil : spec.effect
        volumeCurve = spec.volumeCurve
        eqCurve = spec.eqCurve
        effectCurve = spec.effectCurve
        self.origin = origin
    }

    public var spec: TransitionSpec {
        TransitionSpec(
            style: style, overlap: overlap, startTime: startTime, incomingCue: incomingCue,
            incomingRate: incomingRate, incomingGain: incomingGain, filter: filter,
            volume: volume ?? .fade, effect: effect ?? .none,
            volumeCurve: volumeCurve, eqCurve: eqCurve, effectCurve: effectCurve
        )
    }
}

/// The recipes of one playlist, found by the pair they join.
///
/// Keyed on the pair of songs, not on positions, so reordering a playlist keeps the recipes of
/// pairs that are still next to each other and the rest simply never match (`pruned` drops them).
public struct MixBook: Equatable, Sendable {
    private var recipes: [String: MixRecipe] = [:]

    public init() {}

    /// `nil` data, or data from an unknown future, is an empty book: recipes are a cache of
    /// decisions AutoMix can make again, so a book that cannot be read is not an error.
    public init(data: Data?) {
        guard let data, let list = try? JSONDecoder().decode([MixRecipe].self, from: data) else { return }
        for recipe in list { recipes[Self.key(recipe.fromKey, recipe.toKey)] = recipe }
    }

    /// Sorted, so the same book always encodes to the same bytes.
    public var data: Data? {
        let list = recipes.values.sorted { ($0.fromKey, $0.toKey) < ($1.fromKey, $1.toKey) }
        guard !list.isEmpty else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys  // field order is otherwise unspecified, so bytes would differ run to run
        return try? encoder.encode(list)
    }

    public var count: Int { recipes.count }
    public var isEmpty: Bool { recipes.isEmpty }

    public func recipe(from fromKey: String, to toKey: String) -> MixRecipe? {
        recipes[Self.key(fromKey, toKey)]
    }

    public mutating func set(_ recipe: MixRecipe) {
        recipes[Self.key(recipe.fromKey, recipe.toKey)] = recipe
    }

    public mutating func remove(from fromKey: String, to toKey: String) {
        recipes[Self.key(fromKey, toKey)] = nil
    }

    /// Keeps only the recipes for pairs that are next to each other in `keys`, in that order.
    public mutating func prune(toOrder keys: [String]) {
        let adjacent = Set(zip(keys, keys.dropFirst()).map { Self.key($0, $1) })
        recipes = recipes.filter { adjacent.contains($0.key) }
    }

    // A control character cannot appear in a song key, so two pairs cannot collide.
    private static func key(_ from: String, _ to: String) -> String { from + "\u{1}" + to }
}

/// A mixed playlist that is playing: its recipes, and where changes to them go.
@MainActor
public final class MixSession {
    public let playlistID: String
    public private(set) var book: MixBook
    private let save: @MainActor (Data?) -> Void

    public init(playlistID: String, recipes: Data?, save: @escaping @MainActor (Data?) -> Void) {
        self.playlistID = playlistID
        book = MixBook(data: recipes)
        self.save = save
    }

    public func recipe(from fromKey: String, to toKey: String) -> MixRecipe? {
        book.recipe(from: fromKey, to: toKey)
    }

    /// Remembers a recipe and hands the whole book to the playlist to keep.
    public func store(_ recipe: MixRecipe) {
        book.set(recipe)
        save(book.data)
    }

    public func prune(toOrder keys: [String]) {
        let before = book
        book.prune(toOrder: keys)
        if book != before { save(book.data) }
    }
}
