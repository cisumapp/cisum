// KEEP: important, do not delete — palette code (ImageColorExtractor) used by PlaylistCard. See docs/PROTECTED.md.
import Aesthetics
import Kingfisher
import Models
import PlaybackCore
import Player
import ProviderSDK
import SwiftData
import SwiftUI
import Tracks
import Utilities
import YouTubeSDK

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

public struct PlaylistCard: View {
    @State private var viewModel = PlaylistViewModel()
    @Environment(\.playlistLibraryStore) private var playlistLibraryStore
    public let playlist: Models.Playlist
    /// Set for a playlist that is not in the library: its tracks load when the card opens.
    let remote: RemotePlaylist?

    @State var showAllImages: Bool = true

    public init(playlist: Models.Playlist, showAllImages: Bool = true) {
        self.playlist = playlist
        self.remote = nil
        self.showAllImages = showAllImages
    }

    /// A playlist that is not in the library, from any provider. It looks and opens like a
    /// saved one; its tracks are loaded the first time it opens, and nothing is saved unless the
    /// user picks Add to Library.
    public init(remote: RemotePlaylist) {
        // Unsaved: SwiftData models work as plain values until they are inserted.
        self.playlist = Models.Playlist(
            playlistID: "remote:\(remote.source.rawValue):\(remote.sourceID)",
            title: remote.title,
            normalizedTitle: remote.title.lowercased(),
            ownerName: remote.owner,
            artworkURLString: remote.artworkURL?.absoluteString,
            sourceProvider: remote.source,
            sourcePlaylistID: remote.sourceID
        )
        self.remote = remote
        self.showAllImages = true
    }

    public var body: some View {
        #if os(iOS)
        let screenWidth = UIScreen.main.bounds.width
        #elseif os(macOS)
        let screenWidth = NSScreen.main?.frame.width ?? 0
        #endif
        let scale = ResponsiveLayout.scaleFactor(forScreenWidth: screenWidth)

        VStack {
            CardOpenTransition(backgroundColor: viewModel.backgroundColor) { isCardExpanded, _ in
                VStack {
                    PlaylistCover(isCardExpanded: isCardExpanded, viewModel: viewModel, playlist: playlist, showAllImages: $showAllImages)
                }
            } content: { _, _ in
                PlaylistTrackListView(playlist: playlist, remote: remote)
            }
            .frame(width: 175 * scale, height: 175 * scale)
            .legibilityBackground(viewModel.backgroundColor)

            Spacer()
        }
        .padding(.horizontal, 24 * scale)
        .padding(.vertical)
    }
}

/// A playlist that is not in the library, and where its tracks come from.
public struct RemotePlaylist {
    public let title: String
    public let owner: String?
    public let artworkURL: URL?
    public let source: PlaylistSource
    public let sourceID: String
    /// Fetches the tracks; called the first time the card opens.
    public let loadTracks: @MainActor () async -> [IncomingTrack]
    /// Imports it; `nil` leaves Add to Library out of the menu.
    public let onAddToLibrary: (@MainActor () async -> Void)?

    public init(
        title: String,
        owner: String?,
        artworkURL: URL?,
        source: PlaylistSource,
        sourceID: String,
        loadTracks: @escaping @MainActor () async -> [IncomingTrack],
        onAddToLibrary: (@MainActor () async -> Void)? = nil
    ) {
        self.title = title
        self.owner = owner
        self.artworkURL = artworkURL
        self.source = source
        self.sourceID = sourceID
        self.loadTracks = loadTracks
        self.onAddToLibrary = onAddToLibrary
    }
}

struct PlaylistTrackListView: View {
    let playlist: Models.Playlist
    var remote: RemotePlaylist?
    /// When true, renders as a full-screen scrolling detail (cover + tracks) instead of the card's
    /// expanded fullScreenCover content.
    var isDetail: Bool = false

    @Environment(PlayerPresentationController.self) private var playerPresentationController
    @Environment(\.preferredSourceIDs) private var preferredSourceIDs
    @Environment(\.playbackCommands) private var playbackCommands
    @Environment(\.modelContext) private var modelContext
    @Environment(\.playlistLibraryStore) private var playlistLibraryStore
    @Environment(\.savedLibrary) private var savedLibrary
    @Environment(\.router) private var router

    @State private var trackToAdd: SavableTrack?
    @State private var isRenaming = false
    @State private var renameText = ""
    @State private var shareURL: IdentifiableURL?
    @State private var coverViewModel = PlaylistViewModel()
    @State private var mixBook = MixBook()
    @State private var editingMix: MixPair?
    @State private var smartNote: String?
    @State private var orderBeforeSmart: [String]?
    /// The Mac's "Search Playlist" field.
    @State private var filterText = ""

    @Query private var savedTracks: [PlaylistItem]
    @State private var remoteTracks: [PlaylistItem]?

    /// The saved tracks, or for a remote playlist the ones fetched when it opened. While a past
    /// day from the calendar is open, that day's saved copy.
    private var tracks: [PlaylistItem] {
        pastTracks ?? (remote == nil ? savedTracks : remoteTracks ?? [])
    }

    /// Saved versions of a Spotify-made playlist (Daylist, Discover Weekly...), for its calendar.
    @State private var history: [PlaylistHistoryStore.Entry] = []
    @State private var pastDay: String?
    @State private var pastTracks: [PlaylistItem]?
    @State private var showCalendar = false
    /// Spotify's stories for a Blend playlist; empty for every other playlist.
    @State private var blendStories: [BlendStory] = []
    @State private var showStories = false
    @Environment(\.blendStories) private var loadBlendStories
    @State private var calendarDate = Date()

    private var isSpotifyMade: Bool {
        remote == nil && playlist.sourceProvider == .spotify && playlist.sourcePlaylistID?.hasPrefix("37i9dQZ") == true
    }

    init(playlist: Models.Playlist, remote: RemotePlaylist? = nil, isDetail: Bool = false) {
        self.playlist = playlist
        self.remote = remote
        self.isDetail = isDetail
        let playlistID = playlist.playlistID
        _savedTracks = Query(
            filter: #Predicate<PlaylistItem> { $0.playlistID == playlistID },
            sort: \.sortIndex
        )
    }

    var body: some View {
        Group {
            if isDetail {
                #if os(macOS)
                macDetail
                #else
                GeometryReader { geo in
                    PaletteScrollView(palette: coverViewModel.palette, heroHeight: geo.size.width) {
                        PlaylistCover(isCardExpanded: true, viewModel: coverViewModel, playlist: playlist, showAllImages: .constant(false))
                    } content: {
                        trackList
                            .padding()
                    }
                }
                // A playlist with no artwork of its own ("Saved", most local ones) takes its
                // colours from its first track, so the cover and the page share one palette.
                .task(id: tracks.first?.artworkURLString) {
                    guard playlist.artworkURLString == nil,
                          let artwork = tracks.first?.artworkURLString,
                          let url = URL(string: artwork)
                    else { return }
                    await coverViewModel.fetchPaletteIfNeeded(from: ImageColorExtractor.paletteURL(from: url))
                }
                #endif
            } else {
                ZStack {
                    Color.clear
                        .frame(height: 1900)
                        .contentShape(.rect)

                    trackList
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .padding()
                }
            }
        }
        .task(id: savedTracks.count) {
            guard isSpotifyMade else { return }
            let id = playlist.playlistID
            // Today's version goes in the history on first open, so it starts from the day it was saved.
            if !savedTracks.isEmpty {
                await PlaylistHistoryStore.shared.record(playlistID: id, tracks: PlaylistHistoryStore.tracks(from: savedTracks))
            }
            history = await PlaylistHistoryStore.shared.entries(for: id)
        }
        .task {
            guard remote == nil, playlist.sourceProvider == .spotify,
                  let sourceID = playlist.sourcePlaylistID, let load = loadBlendStories
            else { return }
            blendStories = await load(sourceID)
        }
        .sheet(isPresented: $showStories) { BlendStoriesView(stories: blendStories) }
        .task {
            guard let remote, remoteTracks == nil else { return }
            let id = playlist.playlistID
            let loaded = await remote.loadTracks().enumerated().map { index, track in
                PlaylistItem(remote: track, playlistID: id, sortIndex: index)
            }
            // Crossfades the skeleton into the rows rather than swapping them.
            withAnimation(.easeOut(duration: 0.3)) { remoteTracks = loaded }
        }
        .sheet(item: $trackToAdd) { track in
            AddToPlaylistSheet(track: track)
        }
        #if os(iOS)
        // The Mac's share picker is a popover from `MacShare`, not a sheet.
        .sheet(item: $shareURL) { item in
            ShareSheet(url: item.url)
        }
        #endif
        .alert("Rename Playlist", isPresented: $isRenaming) {
            TextField("Name", text: $renameText)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                let id = playlist.playlistID
                Task { await playlistLibraryStore?.renamePlaylist(playlistID: id, title: name) }
            }
        }
    }

    private var trackList: some View {
        LazyVStack(alignment: .leading, spacing: 4) {
            if remote != nil, remoteTracks == nil {
                TrackListSkeleton(count: 8)
                    .transition(.opacity)
            } else if tracks.isEmpty {
                Text("No tracks found")
                    .legibleForeground(.secondary)
                    .padding()
            } else {
                playlistHeader
                    .padding(.horizontal)
                    .padding(.bottom, 8)

                ForEach(tracks, id: \.itemKey) { track in
                    ZStack(alignment: .trailing) {
                        Button {
                            Task {
                                let index = tracks.firstIndex(where: { $0.itemKey == track.itemKey }) ?? 0
                                await playPlaylist(startingAt: index)
                            }
                        } label: {
                            TrackListItem(
                                trackName: track.title,
                                artistName: track.artistName ?? "",
                                duration: formatDuration(track.durationSeconds),
                                artworkURL: track.artworkURLString.flatMap { URL(string: $0) },
                                reservesMenuSpace: true
                            )
                        }
                        .buttonStyle(.cisumPlain)
                        .contextMenu { trackMenu(for: track) }

                        // The row's padding (8) plus the "…" slot's own (10).
                        TrackRowMenu { trackMenu(for: track) }
                            .padding(.trailing, 18)
                    }

                    Divider()
                        .padding(.horizontal)

                    if let pair = mixPair(after: track) {
                        mixRow(pair)
                    }
                }
            }
        }
        .task(id: playlist.isMixed) { await refreshMixBook() }
        .sheet(item: $editingMix) { pair in
            MixEditorView(
                pair: pair,
                recipe: mixBook.recipe(from: PlaybackQueue.songKey(pair.from), to: PlaybackQueue.songKey(pair.to)),
                onPreview: { recipe in
                    var book = MixBook()
                    book.set(recipe)
                    playbackCommands?.previewMix(from: pair.from, to: pair.to, recipes: book.data)
                },
                onSave: { recipe in saveMixRecipe(recipe, for: pair) },
                onReset: { saveMixRecipe(nil, for: pair) }
            )
            .presentationDetents([.large])
        }
    }

    @ViewBuilder
    func trackMenu(for track: PlaylistItem) -> some View {
        Button {
            Task { _ = await savedLibrary?.toggleSaved(savableTrack(for: track)) }
        } label: {
            Label("Save", systemImage: "star")
        }

        Button {
            trackToAdd = savableTrack(for: track)
        } label: {
            Label("Add to Playlist", systemImage: "text.badge.plus")
        }

        if let sharedSong = SharedSong(savable: savableTrack(for: track)),
           let shareURL = CisumLink.song(sharedSong).webURL()
        {
            ShareLink(item: shareURL) {
                Label("Share Song", systemImage: "square.and.arrow.up")
            }
        }
    }

    /// The transition between `track` and the one after it, in a mixed playlist.
    private func mixPair(after track: PlaylistItem) -> MixPair? {
        guard remote == nil, playlist.isMixed == true,
              let index = tracks.firstIndex(where: { $0.itemKey == track.itemKey }), tracks.indices.contains(index + 1),
              let from = track.playableRef(preferring: preferredSourceIDs),
              let to = tracks[index + 1].playableRef(preferring: preferredSourceIDs)
        else { return nil }
        return MixPair(from: from, to: to)
    }

    private func mixRow(_ pair: MixPair) -> some View {
        let recipe = mixBook.recipe(from: PlaybackQueue.songKey(pair.from), to: PlaybackQueue.songKey(pair.to))
        return Button { editingMix = pair } label: {
            HStack(spacing: 6) {
                Image(systemName: "waveform.path")
                Text(Self.summary(of: recipe))
                Spacer()
                Image(systemName: "chevron.right").font(.caption2)
            }
            .font(.caption.weight(.medium))
            .legibleForeground(.secondary)
            .padding(.horizontal)
            .padding(.vertical, 6)
        }
        .buttonStyle(.cisumPlain)
    }

    private static func summary(of recipe: MixRecipe?) -> String {
        guard let recipe else { return "Mix · decided when it plays" }
        let style = switch recipe.style {
        case .beatBlend: "Beat match"
        case .filterSweep: "Rise"
        case .equalPower: "Fade"
        case .gapless: "Gapless"
        }
        return "Mix · \(style) \(String(format: "%.0f", recipe.overlap)) s\(recipe.origin == .edited ? " · edited" : "")"
    }

    private func refreshMixBook() async {
        guard remote == nil, let store = playlistLibraryStore else { return }
        // Asking once starts the library reading stored analyses, so Smart Reorder has them by the time it is tapped.
        if let ref = tracks.first?.playableRef(preferring: preferredSourceIDs) { _ = TrackAnalysisLibrary.shared.analysis(for: ref) }
        mixBook = MixBook(data: await store.mixState(playlistID: playlist.playlistID).recipes)
    }

    private func saveMixRecipe(_ recipe: MixRecipe?, for pair: MixPair) {
        guard let store = playlistLibraryStore else { return }
        let id = playlist.playlistID
        let from = PlaybackQueue.songKey(pair.from), to = PlaybackQueue.songKey(pair.to)
        Task {
            await store.setMixRecipe(recipe, from: from, to: to, playlistID: id)
            await refreshMixBook()
        }
    }

    /// The shareable representation of the whole playlist: `.imported` for provider-sourced
    /// playlists, `.embedded` (tracklist) for local/Saved/Shared playlists. Turned into a short
    /// Universal Link by `PlaylistShareLink` at share time.
    private var sharedPlaylistValue: SharedPlaylist? {
        if let source = playlist.sourceProvider,
           let provider = mediaProvider(from: source),
           let sourceID = playlist.sourcePlaylistID
        {
            return .imported(provider: provider, sourceID: sourceID, name: playlist.title)
        }
        let songs = tracks.compactMap(sharedSong(for:))
        guard !songs.isEmpty else { return nil }
        return .embedded(name: playlist.title, author: playlist.ownerName, sharedBy: nil, tracks: songs)
    }

    private func mediaProvider(from source: PlaylistSource) -> MediaProvider? {
        switch source {
        case .spotify: .spotify
        case .youtube: .youtube
        case .youtubeMusic: .youtubeMusic
        case .appleMusic: .appleMusic
        case .tidal: .tidal
        case .qobuz: .qobuz
        case .local, .shared, .unknown: nil
        }
    }

    private func sharedSong(for item: PlaylistItem) -> SharedSong? {
        let provider: MediaProvider
        let id: String
        if let ytMusic = item.youtubeMusicID {
            provider = .youtubeMusic; id = ytMusic
        } else if let yt = item.youtubeID {
            provider = .youtube; id = yt
        } else if let spotify = item.spotifyID {
            provider = .spotify; id = spotify
        } else {
            return nil
        }
        return SharedSong(
            provider: provider,
            id: id,
            title: item.title,
            artist: item.artistName ?? "",
            album: item.albumName,
            artworkURL: item.artworkURLString.flatMap { URL(string: $0) },
            durationSeconds: item.durationSeconds
        )
    }

    private func savableTrack(for track: PlaylistItem) -> SavableTrack {
        SavableTrack(
            title: track.title,
            artist: track.artistName ?? "",
            album: track.albumName,
            artworkURL: track.artworkURLString.flatMap { URL(string: $0) },
            durationSeconds: track.durationSeconds,
            sourceTrackID: track.sourceTrackID,
            youtubeID: track.youtubeID,
            youtubeMusicID: track.youtubeMusicID,
            spotifyID: track.spotifyID
        )
    }

    private var playlistHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(tracks.count) \(tracks.count == 1 ? "song" : "songs")")
                    .font(.subheadline.weight(.medium))
                    .legibleForeground(.secondary)

                Spacer()

                storiesButton
                historyButton
                moreMenu
            }

            pastDayBanner

            DetailPlayShuffleRow {
                Task { await playPlaylist(startingAt: 0) }
            } shuffle: {
                Task { await playShuffled() }
            }

            if remote == nil {
                mixToggle
                if playlist.isMixed == true { smartReorder }
            }
        }
    }

    @ViewBuilder
    private var storiesButton: some View {
        if !blendStories.isEmpty {
            Button { showStories = true } label: {
                Image(systemName: "sparkles.rectangle.stack")
                    .font(.body.weight(.semibold))
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .legibleForeground(.primary)
            .accessibilityLabel("Blend stories")
        }
    }

    @ViewBuilder
    private var historyButton: some View {
        if isSpotifyMade, !history.isEmpty {
            Button { showCalendar = true } label: {
                Image(systemName: "calendar")
                    .font(.body.weight(.semibold))
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .legibleForeground(.primary)
            .accessibilityLabel("Past versions")
            .popover(isPresented: $showCalendar) { calendarPicker }
        }
    }

    private var calendarPicker: some View {
        let days = history.compactMap { PlaylistHistoryStore.date(fromDay: $0.day) }
        let first = days.min() ?? Date(), last = max(days.max() ?? Date(), Date())
        return VStack(spacing: 8) {
            DatePicker("Day", selection: $calendarDate, in: first...last, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
            Text("Days between saved versions show the latest earlier one.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Done") { showCalendar = false }
        }
        .padding()
        .frame(minWidth: 300)
        .presentationDetents([.medium])
        .onChange(of: calendarDate) { _, date in
            showPast(on: date)
            showCalendar = false
        }
    }

    /// The newest saved version on or before the day; the current one when it is today or later.
    private func showPast(on date: Date) {
        let day = PlaylistHistoryStore.dayString(date)
        guard day < PlaylistHistoryStore.dayString(.now),
              let entry = history.last(where: { $0.day <= day }) ?? history.first
        else { return backToToday() }
        let id = playlist.playlistID
        pastDay = entry.day
        pastTracks = entry.tracks.enumerated().map { index, t in
            PlaylistItem(
                playlistID: id, sortIndex: index, sourceTrackID: t.sourceTrackID,
                sourceTrackFingerprint: t.fingerprint, title: t.title, artistName: t.artistName,
                albumName: t.albumName, isrc: t.isrc, durationSeconds: t.durationSeconds,
                artworkURLString: t.artworkURLString, spotifyID: t.spotifyID, isExplicit: t.isExplicit
            )
        }
    }

    private func backToToday() {
        pastDay = nil
        pastTracks = nil
        calendarDate = .now
    }

    @ViewBuilder
    private var pastDayBanner: some View {
        if let pastDay, let date = PlaylistHistoryStore.date(fromDay: pastDay) {
            HStack {
                Text("As it was on \(date.formatted(date: .long, time: .omitted))")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Button("Back to today") { backToToday() }
                    .font(.subheadline)
            }
            .legibleForeground(.primary)
        }
    }

    /// Orders the songs that have been analysed by tempo and key; the rest keep their relative place.
    private var smartReorder: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button { smartReorderTracks() } label: {
                    Label("Smart Reorder", systemImage: "wand.and.stars")
                        .font(.subheadline.weight(.semibold))
                }
                Spacer()
                if orderBeforeSmart != nil {
                    Button("Undo") { undoSmartReorder() }.font(.subheadline)
                }
            }
            if let smartNote {
                Text(smartNote).font(.caption).legibleForeground(.secondary)
            }
        }
        .legibleForeground(.primary)
    }

    private func smartReorderTracks() {
        guard let store = playlistLibraryStore else { return }
        let library = TrackAnalysisLibrary.shared
        let analyses = tracks.map { track in track.playableRef(preferring: preferredSourceIDs).flatMap { library.analysis(for: $0) } }
        let known = analyses.compactMap { $0 }.count
        guard known >= 2 else {
            smartNote = "Play the playlist once so the songs get analysed, then try again."
            return
        }
        let order = SmartOrder.order(analyses)
        guard order != Array(tracks.indices) else {
            smartNote = "Already in the best order I can find (\(known) of \(tracks.count) songs analysed)."
            return
        }
        let before = tracks.map(\.sourceTrackFingerprint), after = order.map { tracks[$0].sourceTrackFingerprint }
        let id = playlist.playlistID
        orderBeforeSmart = before
        smartNote = "Reordered by tempo and key. \(known) of \(tracks.count) songs analysed\(known < tracks.count ? "; play the playlist to include the rest." : ".")"
        Task { await store.reorder(playlistID: id, fingerprints: after) }
    }

    private func undoSmartReorder() {
        guard let store = playlistLibraryStore, let before = orderBeforeSmart else { return }
        let id = playlist.playlistID
        orderBeforeSmart = nil
        smartNote = nil
        Task { await store.reorder(playlistID: id, fingerprints: before) }
    }

    /// Mix mode applies from the next play: the stored transitions are read when the queue is set.
    private var mixToggle: some View {
        Toggle(isOn: Binding(
            get: { playlist.isMixed ?? false },
            set: { newValue in
                let id = playlist.playlistID
                Task { await playlistLibraryStore?.setMixed(playlistID: id, isMixed: newValue) }
            }
        )) {
            Label("Mix", systemImage: "waveform.path")
                .font(.subheadline.weight(.semibold))
        }
        .legibleForeground(.primary)
    }

    private var moreMenu: some View {
        Menu {
            if let shared = sharedPlaylistValue {
                Button {
                    Task {
                        guard let url = await PlaylistShareLink.makeShareURL(for: shared) else { return }
                        #if os(iOS)
                        shareURL = IdentifiableURL(url: url)
                        #else
                        MacShare.present(url)
                        #endif
                    }
                } label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }

            if let onAdd = remote?.onAddToLibrary {
                Button {
                    Task { await onAdd() }
                } label: {
                    Label("Add to Library", systemImage: "plus")
                }
            }

            // Opt-in merge: prepend the cisum "Saved" collection on top of an imported playlist.
            if remote == nil, playlist.sourceProvider != .local {
                Button {
                    let id = playlist.playlistID
                    Task { await playlistLibraryStore?.mergeSaved(into: id) }
                } label: {
                    Label("Merge Saved into this", systemImage: "square.stack.3d.down.forward")
                }
            }

            // Organize actions for user-made local playlists.
            if playlist.sourceProvider == .local {
                Button {
                    renameText = playlist.title
                    isRenaming = true
                } label: {
                    Label("Rename", systemImage: "pencil")
                }

                Button(role: .destructive) {
                    let id = playlist.playlistID
                    Task {
                        await playlistLibraryStore?.deletePlaylist(playlistID: id)
                        router.pop()
                    }
                } label: {
                    Label("Delete Playlist", systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .legibleForeground(.secondary)
                #if os(iOS)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
                #endif
        }
    }

    private func formatDuration(_ seconds: Double?) -> String {
        guard let seconds else { return "" }
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return "\(mins):\(String(format: "%02d", secs))"
    }

    private func playPlaylist(startingAt index: Int) async {
        guard tracks.indices.contains(index) else { return }

        // Items with no resolved provider id are dropped, so the tapped row's position has to be
        // recomputed against the filtered list rather than reused.
        let refs = tracks.compactMap { $0.playableRef(preferring: preferredSourceIDs) }
        guard !refs.isEmpty else { return }

        let selected = tracks[index].playableRef(preferring: preferredSourceIDs)
        let startIndex = selected.flatMap { refs.firstIndex(of: $0) } ?? 0

        playbackCommands?.setQueue(refs, startIndex: startIndex, shuffled: false)
        await applyMix()
        markPlayed()
        playerPresentationController.expand()
    }

    private func playShuffled() async {
        let refs = tracks.compactMap { $0.playableRef(preferring: preferredSourceIDs) }
        guard !refs.isEmpty else { return }

        // The queue shuffles itself; shuffling here as well would defeat restoring the original
        // order when the user turns shuffle back off.
        playbackCommands?.setQueue(refs, startIndex: 0, shuffled: true)
        markPlayed()
        playerPresentationController.expand()
    }

    /// A mixed playlist plays its stored transitions and saves the ones planned along the way. Reads
    /// the store rather than the view's model, which can lag a toggle that was just flipped.
    private func applyMix() async {
        guard remote == nil, let store = playlistLibraryStore else { return }
        let id = playlist.playlistID
        let state = await store.mixState(playlistID: id)
        guard state.isMixed else { return }
        playbackCommands?.setMixContext(recipes: state.recipes) { data in
            Task { await store.saveMixRecipes(playlistID: id, data: data) }
        }
    }

    private func markPlayed() {
        guard remote == nil else { return }
        let id = playlist.playlistID
        Task { await playlistLibraryStore?.markPlaylistPlayed(playlistID: id) }
    }

    private func playbackMediaID(for track: PlaylistItem) -> String {
        let validID = { (id: String?) -> String? in
            guard let unwrapped = id?.trimmingCharacters(in: .whitespacesAndNewlines), !unwrapped.isEmpty else { return nil }
            return unwrapped
        }
        return validID(track.tidalID) ??
            validID(track.qobuzID) ??
            validID(track.appleMusicID) ??
            validID(track.youtubeMusicID) ??
            validID(track.youtubeID) ??
            validID(track.spotifyID) ??
            validID(track.soundcloudID) ??
            validID(track.deezerID) ??
            track.itemKey
    }

    private func makeSearchItem(for track: PlaylistItem, artworkURL: URL?) -> FederatedSearchItem {
        let artistName = track.artistName ?? ""
        let duration = track.durationSeconds

        let validID = { (id: String?) -> String? in
            guard let unwrapped = id?.trimmingCharacters(in: .whitespacesAndNewlines), !unwrapped.isEmpty else { return nil }
            return unwrapped
        }

        let payload: FederatedSearchPayload
        let mediaID: String

        func providerPayload(_ providerID: String, _ id: String) -> FederatedSearchPayload {
            let rep = MediaRepresentation(providerID: providerID, providerTrackID: id, title: track.title, artist: artistName, durationSeconds: duration, isrc: track.isrc, artworkURL: artworkURL)
            return .providerSDK(ProviderMediaRef(canonicalID: id, title: track.title, artist: artistName, album: track.albumName, artworkURL: artworkURL, durationSeconds: duration, representations: [rep]))
        }

        if let tidalID = validID(track.tidalID) {
            mediaID = tidalID
            payload = providerPayload("tidal", tidalID)
        } else if let qobuzID = validID(track.qobuzID) {
            mediaID = qobuzID
            payload = providerPayload("qobuz", qobuzID)
        } else if let appleID = validID(track.appleMusicID) {
            mediaID = appleID
            payload = providerPayload("appleMusic", appleID)
        } else if let ytMusicID = validID(track.youtubeMusicID) {
            mediaID = ytMusicID
            payload = .youtube(YouTubeMediaRef(videoID: ytMusicID, title: track.title, artist: artistName, album: track.albumName, artworkURL: artworkURL, durationSeconds: duration, isExplicit: track.isExplicit ?? false, isMusic: true))
        } else if let ytID = validID(track.youtubeID) {
            mediaID = ytID
            payload = .youtube(YouTubeMediaRef(videoID: ytID, title: track.title, artist: artistName, artworkURL: artworkURL, durationSeconds: duration, isExplicit: track.isExplicit ?? false, isMusic: false))
        } else if let spotifyID = validID(track.spotifyID) {
            mediaID = spotifyID
            let spotifyTrack = SpotifySearchTrack(id: spotifyID, title: track.title, artistName: artistName, albumName: track.albumName, artworkURL: artworkURL, durationSeconds: duration ?? 0, previewURL: nil, isrc: track.isrc)
            payload = .spotify(spotifyTrack)
        } else if playlist.sourceProvider == .spotify {
            let spotifyID = track.sourceTrackID ?? track.itemKey
            mediaID = spotifyID
            let spotifyTrack = SpotifySearchTrack(id: spotifyID, title: track.title, artistName: artistName, albumName: track.albumName, artworkURL: artworkURL, durationSeconds: duration ?? 0, previewURL: nil, isrc: track.isrc)
            payload = .spotify(spotifyTrack)
        } else {
            let youtubeID = track.sourceTrackID ?? track.itemKey
            mediaID = youtubeID
            payload = .youtube(YouTubeMediaRef(videoID: youtubeID, title: track.title, artist: artistName, artworkURL: artworkURL, durationSeconds: duration, isExplicit: track.isExplicit ?? false, isMusic: false))
        }

        return FederatedSearchItem(
            id: mediaID,
            title: track.title,
            subtitle: artistName.isEmpty ? (track.albumName ?? "YouTube") : artistName,
            artworkURL: artworkURL,
            durationSeconds: duration,
            isPlayable: true,
            isExplicit: track.isExplicit ?? false,
            audioQualityLabel: nil,
            audioCodecLabel: nil,
            payload: payload
        )
    }
}

#Preview {
    PlaylistCard(playlist: Models.Playlist(title: "tera sharmana", normalizedTitle: "tera sharmana"))
}

#if os(macOS)
// MARK: - macOS detail

/// The Mac's playlist page, after the desktop design: the cover beside the name and a summary, a
/// row of pills, then the songs as a table with a column each for time, artist and album.
extension PlaylistTrackListView {
    private var visibleTracks: [PlaylistItem] {
        let query = filterText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return tracks }
        return tracks.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || ($0.artistName ?? "").localizedCaseInsensitiveContains(query)
                || ($0.albumName ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    private var coverURL: URL? {
        (playlist.artworkURLString ?? tracks.first?.artworkURLString).flatMap(URL.init(string:))
    }

    private var summary: String {
        let count = tracks.count
        let minutes = Int(tracks.compactMap(\.durationSeconds).reduce(0, +) / 60)
        let songs = "\(count) \(count == 1 ? "Song" : "Songs")"
        return minutes > 0 ? "\(songs), \(minutes) minutes" : songs
    }

    var macDetail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if remote != nil, remoteTracks == nil {
                    TrackListSkeleton(count: 8)
                } else {
                    macHero
                    macActions
                    pastDayBanner
                    macTable
                }
            }
            .padding(.horizontal, 36)
            .padding(.bottom, 40)
        }
        .background(alignment: .top) {
            // The cover's own colour washes down from the top, as the design's header does.
            LinearGradient(
                colors: [(coverViewModel.palette?.background ?? .clear).opacity(0.55), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 420)
            .allowsHitTesting(false)
        }
        .task(id: coverURL) {
            guard let coverURL else { return }
            await coverViewModel.fetchPaletteIfNeeded(from: ImageColorExtractor.paletteURL(from: coverURL))
        }
    }

    private var macHero: some View {
        HStack(alignment: .bottom, spacing: 24) {
            Group {
                if let coverURL {
                    ArtworkImage(url: coverURL, size: 400)
                } else {
                    Color.white.opacity(0.08)
                }
            }
            .frame(width: 200, height: 200)
            .clipShape(.rect(cornerRadius: 8))
            .shadow(color: .black.opacity(0.35), radius: 12, y: 4)

            VStack(alignment: .leading, spacing: 8) {
                Text(playlist.title)
                    .font(.system(size: 28, weight: .bold))
                    .lineLimit(2)
                Text([playlist.ownerName, summary].compactMap { $0 }.joined(separator: " • "))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .legibleForeground(.primary)
            Spacer(minLength: 0)
        }
        .padding(.top, 20)
        .padding(.bottom, 24)
    }

    private var macActions: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                macPill("play.fill", label: "Play") { Task { await playPlaylist(startingAt: 0) } }
                Divider().frame(height: 14).overlay(Color.white.opacity(0.25))
                macPill("shuffle", label: nil) { Task { await playShuffled() } }
            }
            .background(.black.opacity(0.32), in: .capsule)
            .overlay { Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1) }

            storiesButton
                .buttonStyle(.cisumPlain)
                .frame(width: blendStories.isEmpty ? 0 : 36, height: 32)
                .background(.black.opacity(0.32), in: .capsule)
                .overlay { Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1) }

            historyButton
                .buttonStyle(.cisumPlain)
                .frame(width: 36, height: 32)
                .background(.black.opacity(0.32), in: .capsule)
                .overlay { Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1) }
                .opacity(isSpotifyMade && !history.isEmpty ? 1 : 0)
                .frame(width: isSpotifyMade && !history.isEmpty ? 36 : 0)

            moreMenu
                .menuStyle(.button)
                .buttonStyle(.cisumPlain)
                .menuIndicator(.hidden)
                .frame(width: 36, height: 32)
                .background(.black.opacity(0.32), in: .capsule)
                .overlay { Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1) }

            if remote == nil {
                mixToggle
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .fixedSize()
                if playlist.isMixed == true { smartReorder.fixedSize() }
            }

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 12))
                TextField("Search Playlist", text: $filterText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .frame(width: 190, height: 32)
            .background(.black.opacity(0.32), in: .capsule)
            .overlay { Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1) }
        }
        .padding(.bottom, 20)
    }

    private func macPill(_ symbol: String, label: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                if let label { Text(label).font(.system(size: 12, weight: .semibold)) }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, label == nil ? 12 : 16)
            .frame(height: 32)
            .contentShape(.capsule)
        }
        .buttonStyle(.cisumPlain)
        .help(label ?? "Shuffle")
    }

    // MARK: Table

    private static let timeWidth: CGFloat = 56
    private static let artistWidth: CGFloat = 170
    private static let albumWidth: CGFloat = 190

    private var macTable: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Text("Song Name").frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 46)
                Text("Time").frame(width: Self.timeWidth, alignment: .leading)
                Text("Artist").frame(width: Self.artistWidth, alignment: .leading)
                Text("Album").frame(width: Self.albumWidth, alignment: .leading)
                Color.clear.frame(width: 64)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
            Divider()

            if visibleTracks.isEmpty {
                Text(tracks.isEmpty ? "No tracks found" : "No matches")
                    .foregroundStyle(.secondary)
                    .padding(.top, 24)
            }
            LazyVStack(spacing: 0) {
                ForEach(Array(visibleTracks.enumerated()), id: \.element.itemKey) { index, track in
                    MacTrackRow(
                        track: track,
                        isStriped: index.isMultiple(of: 2),
                        duration: formatDuration(track.durationSeconds),
                        onPlay: {
                            Task {
                                let position = tracks.firstIndex(where: { $0.itemKey == track.itemKey }) ?? 0
                                await playPlaylist(startingAt: position)
                            }
                        },
                        onSave: { Task { _ = await savedLibrary?.toggleSaved(savableTrack(for: track)) } }
                    ) {
                        trackMenu(for: track)
                    }
                }
            }
        }
    }
}

/// One song in the table: highlighted on hover, played by clicking anywhere on it.
private struct MacTrackRow<Menu: View>: View {
    let track: PlaylistItem
    let isStriped: Bool
    let duration: String
    let onPlay: () -> Void
    let onSave: () -> Void
    @ViewBuilder let menu: () -> Menu
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 16) {
            HStack(spacing: 12) {
                Group {
                    if let url = track.artworkURLString.flatMap(URL.init(string:)) {
                        ArtworkImage(url: url, size: 80)
                    } else {
                        Color.white.opacity(0.08)
                    }
                }
                .frame(width: 34, height: 34)
                .clipShape(.rect(cornerRadius: 4))
                Text(track.title).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(duration).frame(width: 56, alignment: .leading)
            Text(track.artistName ?? "").lineLimit(1).frame(width: 170, alignment: .leading)
            Text(track.albumName ?? "").lineLimit(1).frame(width: 190, alignment: .leading)

            HStack(spacing: 14) {
                Button(action: onSave) { Image(systemName: "star").frame(width: 24, height: 24).contentShape(.rect) }
                    .buttonStyle(.cisumPlain)
                    .help("Save")
                SwiftUI.Menu {
                    menu()
                } label: {
                    Image(systemName: "ellipsis").frame(width: 24, height: 24).contentShape(.rect)
                }
                .menuStyle(.button)
                .buttonStyle(.cisumPlain)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .frame(width: 64)
            .opacity(isHovering ? 1 : 0.55)
        }
        .font(.system(size: 13))
        .foregroundStyle(.white.opacity(0.92))
        .padding(.horizontal, 10)
        .frame(height: 52)
        .background(
            isHovering ? Color.white.opacity(0.12) : (isStriped ? Color.white.opacity(0.05) : .clear),
            in: .rect(cornerRadius: 8)
        )
        .contentShape(.rect)
        .onHover { isHovering = $0 }
        .onTapGesture(perform: onPlay)
    }
}
#endif
