//
//  LibraryCollections.swift
//  Library
//
//  The pages behind the Library's rows: Playlists, Songs, Albums and Artists.
//

import Aesthetics
import Kingfisher
import Models
import Playlists
import SwiftData
import SwiftUI
import Tracks
import Utilities

// MARK: - Entry point

/// One Library page on its own, for places outside the Library tab — the macOS sidebar links
/// straight to these. Reads its own data, so callers pass only which page.
public struct LibraryPage: View {
    public enum Kind: Hashable, Sendable {
        case songs, albums, artists, playlists
        case album(String), artist(String)
    }

    let kind: Kind

    @Query private var items: [PlaylistItem]
    @Query(sort: \Playlist.updatedAt, order: .reverse) private var allPlaylists: [Playlist]
    @Environment(\.playlistLibraryStore) private var store
    @Environment(\.importDownloadManager) private var importer
    /// Built when the library changes, not on every body pass: rebuilding it inline sat inside a
    /// measured ~290 ms stall pushing a Library page (Animation Hitches, device).
    @State private var index = LibraryIndex(items: [])

    public init(_ kind: Kind) {
        self.kind = kind
    }

    public var body: some View {
        page
            // ponytail: same key as LibraryView — a metadata edit shows on the next add or delete.
            .task(id: items.count) { index = LibraryIndex(items: items) }
    }

    @ViewBuilder
    private var page: some View {
        switch kind {
        case .songs:
            LibrarySongsView(songs: index.songs)
        case .albums:
            LibraryAlbumsView(albums: index.albums)
        case .artists:
            LibraryArtistsView()
        case .playlists:
            LibraryPlaylistsView(
                playlists: allPlaylists.filter { $0.playlistID != PlaylistLibraryStore.savedPlaylistID },
                likedSongs: nil,
                onDelete: { LibraryActions.delete($0, store: store) },
                onReimport: { LibraryActions.reimport($0, importer: importer) }
            )
        case let .album(id):
            if let album = index.albums.first(where: { $0.id == id }) {
                LibraryAlbumView(album: album)
            }
        case let .artist(id):
            if let artist = index.artists.first(where: { $0.id == id }) {
                LibraryArtistView(artist: artist)
            }
        }
    }
}

@MainActor
enum LibraryActions {
    static func delete(_ playlist: Playlist, store: PlaylistLibraryStore?) {
        let id = playlist.playlistID
        Task { await store?.deletePlaylist(playlistID: id) }
    }

    /// Fetches a service playlist again, in the background, into the same Library playlist.
    static func reimport(_ playlist: Playlist, importer: ImportDownloadManager?) {
        guard let provider = playlist.sourceProvider?.importProvider,
              let sourceID = playlist.sourcePlaylistID,
              let importer
        else { return }
        let ref = ImportablePlaylistRef(id: sourceID, title: playlist.title)
        Task { _ = await importer.enqueue(provider: provider, playlistRef: ref) }
    }
}

// MARK: - Playlists

struct LibraryPlaylistsView: View {
    /// The Spotify Liked Songs entry, while they are not imported yet.
    struct LikedSongs {
        let isSyncing: Bool
        let open: () -> Void
    }

    enum Sort: String, CaseIterable {
        case recent = "Recently Added"
        case title = "Title"

        var label: String {
            switch self {
            case .recent: String(localized: "Recently Added")
            case .title: String(localized: "Title")
            }
        }
    }

    let playlists: [Playlist]
    let likedSongs: LikedSongs?
    let onDelete: (Playlist) -> Void
    let onReimport: (Playlist) -> Void

    @Environment(\.router) private var router
    @State private var source: PlaylistSource?
    @State private var sort = Sort.recent

    var body: some View {
        List {
            #if os(macOS)
            LibraryControls { sortPicker }
                .libraryRow()
            #endif

            if sources.count > 1 {
                sourceFilter
                    .libraryRow()
            }

            if let likedSongs, source == nil || source == .spotify {
                Button(action: likedSongs.open) {
                    LibraryListRow(
                        artwork: LibraryArtwork(url: nil, symbol: "heart.fill"),
                        title: String(localized: "Liked Songs"),
                        subtitle: likedSongs.isSyncing ? String(localized: "Importing from Spotify…") : String(localized: "Import from Spotify")
                    )
                }
                .disabled(likedSongs.isSyncing)
                .libraryRow()
            }

            ForEach(shown, id: \.playlistID) { playlist in
                Button {
                    router.navigate(to: .playlist(id: playlist.playlistID))
                } label: {
                    LibraryListRow(
                        artwork: LibraryArtwork(url: playlist.artworkURLString.flatMap(URL.init(string:)), symbol: "music.note.list"),
                        title: playlist.title,
                        subtitle: subtitle(for: playlist)
                    )
                }
                .libraryRow()
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) { onDelete(playlist) }
                }
                .contextMenu {
                    if playlist.sourceProvider?.importProvider != nil, playlist.sourcePlaylistID != nil {
                        Button("Import Again", systemImage: "arrow.clockwise") { onReimport(playlist) }
                    }
                    Button("Delete", systemImage: "trash", role: .destructive) { onDelete(playlist) }
                }
            }
        }
        .libraryPage(title: String(localized: "Playlists"))
        #if os(iOS)
        .toolbar {
            Menu("Sort", systemImage: "arrow.up.arrow.down") { sortPicker }
        }
        #endif
    }

    private var sortPicker: some View {
        Picker("Sort", selection: $sort) {
            ForEach(Sort.allCases, id: \.self) { Text($0.label) }
        }
    }

    private var sources: [PlaylistSource] {
        PlaylistSource.allCases.filter { candidate in playlists.contains { $0.sourceProvider == candidate } }
    }

    private var shown: [Playlist] {
        let filtered = source.map { wanted in playlists.filter { $0.sourceProvider == wanted } } ?? playlists
        switch sort {
        case .recent:
            return filtered.sorted { ($0.importedAt ?? $0.createdAt) > ($1.importedAt ?? $1.createdAt) }
        case .title:
            return filtered.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
    }

    private func subtitle(for playlist: Playlist) -> String {
        // `itemCount`, not `items.count`: items are linked to their playlist by id, so the
        // relationship is not filled in.
        let count = playlist.itemCount
        return [playlist.sourceProvider?.libraryName, count == 1 ? String(localized: "1 song") : String(localized: "\(count) songs")]
            .compactMap(\.self)
            .joined(separator: " · ")
    }

    private var sourceFilter: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(String(localized: "All"), selected: source == nil) { source = nil }
                ForEach(sources, id: \.self) { candidate in
                    chip(candidate.libraryName, selected: source == candidate) { source = candidate }
                }
            }
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .foregroundStyle(selected ? Color.surfaceBackground : Color.textPrimary)
                .background(selected ? Color.textPrimary : Color.surfaceRaised, in: Capsule())
        }
        .buttonStyle(.cisumPlain)
    }
}

// MARK: - Songs

struct LibrarySongsView: View {
    enum Sort: String, CaseIterable {
        case title = "Title"
        case artist = "Artist"
        case recent = "Recently Added"

        var label: String {
            switch self {
            case .title: String(localized: "Title")
            case .artist: String(localized: "Artist")
            case .recent: String(localized: "Recently Added")
            }
        }
    }

    let songs: [LibraryIndex.Song]

    @State private var query = ""
    @State private var sort = Sort.title

    var body: some View {
        #if os(macOS)
        LibrarySongList(songs: shown, showsArtwork: true) {
            LibraryControls(query: $query, prompt: String(localized: "Search your songs")) { sortPicker }
        }
        .libraryPage(title: String(localized: "Songs"))
        #else
        LibrarySongList(songs: shown, showsArtwork: true)
            .libraryPage(title: String(localized: "Songs"))
            .searchable(text: $query, prompt: String(localized: "Search your songs"))
            .toolbar {
                Menu("Sort", systemImage: "arrow.up.arrow.down") { sortPicker }
            }
        #endif
    }

    private var sortPicker: some View {
        Picker("Sort", selection: $sort) {
            ForEach(Sort.allCases, id: \.self) { Text($0.label) }
        }
    }

    private var shown: [LibraryIndex.Song] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        let filtered = needle.isEmpty ? songs : songs.filter {
            $0.title.localizedCaseInsensitiveContains(needle)
                || $0.artist.localizedCaseInsensitiveContains(needle)
                || ($0.album?.localizedCaseInsensitiveContains(needle) ?? false)
        }
        switch sort {
        case .title:
            return filtered
        case .artist:
            return filtered.sorted { $0.artist.localizedStandardCompare($1.artist) == .orderedAscending }
        case .recent:
            return filtered.sorted { $0.addedAt > $1.addedAt }
        }
    }
}

// MARK: - Albums

struct LibraryAlbumsView: View {
    let albums: [LibraryIndex.Album]

    @Environment(\.router) private var router

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 26, alignment: .top)], spacing: 30) {
                ForEach(albums) { album in
                    MediaTile(url: album.artworkURL, title: album.title, subtitle: album.artist) {
                        router.navigate(to: .libraryAlbum(id: album.id))
                    }
                }
            }
            .padding(.horizontal, ResponsiveLayout.pageMargin())
        }
        .libraryPage(title: String(localized: "Albums"))
    }
}

struct LibraryAlbumView: View {
    let album: LibraryIndex.Album

    var body: some View {
        LibrarySongList(songs: album.songs, showsArtwork: false) {
            VStack(spacing: 6) {
                LibraryArtwork(url: album.artworkURL, symbol: "square.stack", cornerRadius: 12, size: 220)
                    .frame(width: 220, height: 220)
                    .shadow(color: .black.opacity(0.15), radius: 12, y: 6)
                    .padding(.bottom, 8)
                Text(album.title)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                Text(album.artist)
                    .font(.title3)
                    .foregroundStyle(.textLink)
            }
            .frame(maxWidth: .infinity)
        }
        .libraryPage(title: "")
    }
}

// MARK: - Artists

/// The artists the user follows, each opening their whole page. The songs saved by an artist are
/// one row on that page ("Saved Songs"), not what makes them a Library artist.
struct LibraryArtistsView: View {
    @Query(filter: #Predicate<Artist> { $0.followedAt != nil }, sort: \Artist.displayName)
    private var artists: [Artist]

    @Environment(\.router) private var router

    var body: some View {
        ScrollView {
            if artists.isEmpty {
                ContentUnavailableView(
                    "No artists yet",
                    systemImage: "music.mic",
                    description: Text("Follow an artist from their page and they'll be here.")
                )
                .padding(.top, 80)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 26, alignment: .top)], spacing: 30) {
                ForEach(artists) { artist in
                    MediaTile(
                        url: (artist.bannerURLString ?? artist.artworkURLString).flatMap(URL.init(string:)),
                        title: artist.displayName,
                        subtitle: String(localized: "Artist"),
                        shape: .round
                    ) {
                        router.navigate(to: .artist(id: artist.artistID))
                    }
                }
            }
            .padding(.horizontal, ResponsiveLayout.pageMargin())
        }
        .libraryPage(title: String(localized: "Artists"))
    }
}

struct LibraryArtistView: View {
    let artist: LibraryIndex.Artist

    @Environment(\.router) private var router

    var body: some View {
        LibrarySongList(songs: artist.songs, showsArtwork: true) {
            if !artist.albums.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    MediaSectionHeader(String(localized: "Albums"))
                    MediaShelf {
                        ForEach(artist.albums) { album in
                            MediaTile(url: album.artworkURL, title: album.title) {
                                router.navigate(to: .libraryAlbum(id: album.id))
                            }
                        }
                    }
                    MediaSectionHeader(String(localized: "Songs"))
                        .padding(.top, 16)
                }
            }
        }
        .libraryPage(title: artist.name)
    }
}

// MARK: - Shared pieces

/// A list of songs with Play and Shuffle, where tapping a song plays the list from it.
struct LibrarySongList<Header: View>: View {
    let songs: [LibraryIndex.Song]
    let showsArtwork: Bool
    @ViewBuilder var header: Header

    @Environment(\.playbackCommands) private var playbackCommands
    @Environment(\.preferredSourceIDs) private var preferredSourceIDs

    var body: some View {
        List {
            header
                .libraryRow()

            PlayShufflePill(
                onPlay: { play(from: 0, shuffled: false) },
                onShuffle: { play(from: 0, shuffled: true) }
            )
            .disabled(songs.isEmpty)
            .libraryRow()

            ForEach(Array(songs.enumerated()), id: \.element.id) { offset, song in
                // The app's song row, as on album, artist and playlist pages.
                Button { play(from: offset, shuffled: false) } label: {
                    TrackListItem(
                        trackName: song.title,
                        artistName: [showsArtwork ? song.artist : nil, song.album]
                            .compactMap { $0?.isEmpty == false ? $0 : nil }
                            .joined(separator: " • "),
                        duration: song.item.durationSeconds.map(Self.duration) ?? "",
                        artworkURL: song.artworkURL,
                        isExplicit: song.isExplicit,
                        reservesMenuSpace: true
                    )
                }
                .buttonStyle(.cisumPlain)
                .trackRowMenu(ref: song.item.playableRef(preferring: preferredSourceIDs))
                .libraryRow()
                #if os(iOS)
                .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8))
                #endif
            }
        }
    }

    static func duration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return "\(total / 60):\(String(format: "%02d", total % 60))"
    }

    /// Queues the songs that can play — a row whose import never found it on any service cannot —
    /// starting from the tapped one.
    private func play(from offset: Int, shuffled: Bool) {
        let refs = songs.compactMap { $0.item.playableRef(preferring: preferredSourceIDs) }
        guard !refs.isEmpty else { return }
        let tapped = songs[offset].item.playableRef(preferring: preferredSourceIDs)
        let start = tapped.flatMap { refs.firstIndex(of: $0) } ?? 0
        playbackCommands?.setQueue(refs, startIndex: start, shuffled: shuffled)
    }
}

extension LibrarySongList where Header == EmptyView {
    init(songs: [LibraryIndex.Song], showsArtwork: Bool) {
        self.init(songs: songs, showsArtwork: showsArtwork) { EmptyView() }
    }
}

struct LibraryArtwork: View {
    let url: URL?
    var symbol = "music.note"
    var cornerRadius: CGFloat = 8
    /// Points the artwork is drawn at; it is decoded at this size, not the source's.
    var size: CGFloat = 52

    var body: some View {
        Color.surfaceRaised
            .overlay {
                if let url {
                    KFImage(url)
                        // Full-size artwork decoded on the main thread for every row scrolled in
                        // was the bulk of the Library's scroll hitches (Animation Hitches, device).
                        .downsampling(size: CGSize(width: size * 3, height: size * 3))
                        .loadDiskFileSynchronously(false)
                        .placeholder { placeholder }
                        .resizable()
                        .scaledToFill()
                } else {
                    placeholder
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var placeholder: some View {
        Image(systemName: symbol)
            .font(.title2)
            .foregroundStyle(.secondary)
    }
}

struct LibraryListRow: View {
    let artwork: LibraryArtwork?
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 12) {
            if let artwork {
                artwork.frame(width: 52, height: 52)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

private extension View {
    /// The Library's list rows sit on the app background, not the system's grouped cards.
    func libraryRow() -> some View {
        #if os(macOS)
        // A Mac list's own row inset is about 10 pt, which sat the rows against the sidebar; they
        // take the page margin the grids use. The table adds about 8 pt of its own on top of an
        // explicit inset (measured against the chrome's left edge).
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .buttonStyle(.cisumPlain)
            .listRowInsets(EdgeInsets(top: 4, leading: ResponsiveLayout.pageMargin() - 8, bottom: 4, trailing: ResponsiveLayout.pageMargin() - 8))
        #else
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .buttonStyle(.cisumPlain)
        #endif
    }

    func libraryPage(title: String) -> some View {
        listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.surfaceBackground)
            .navigationTitle(title)
            #if os(iOS)
            // Clears the floating mini player.
            .contentMargins(.bottom, 140, for: .scrollContent)
            #endif
    }
}

extension PlaylistSource {
    var libraryName: String {
        switch self {
        case .youtube: "YouTube"
        case .youtubeMusic: "YouTube Music"
        case .spotify: "Spotify"
        case .appleMusic: "Apple Music"
        case .tidal: "TIDAL"
        case .qobuz: "Qobuz"
        case .local: String(localized: "Created")
        case .shared: String(localized: "Shared")
        case .unknown: String(localized: "Other")
        }
    }

    /// The importer that can fetch this playlist again, if any.
    var importProvider: ImportProvider? {
        switch self {
        case .spotify: .spotify
        case .youtube, .youtubeMusic: .youtube
        case .appleMusic: .appleMusic
        default: nil
        }
    }
}

#if os(macOS)
/// A page's search field and Sort menu. On iOS they sit in the navigation bar; the Mac window has
/// no toolbar for them, so they head the list.
private struct LibraryControls<SortItems: View>: View {
    var query: Binding<String>?
    var prompt = ""
    @ViewBuilder let sortItems: SortItems

    var body: some View {
        HStack(spacing: 12) {
            if let query {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Color.textSecondary)
                    TextField(prompt, text: query)
                        .textFieldStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .frame(maxWidth: 280)
                .background(Color.surfaceRaised, in: Capsule())
            }

            Spacer(minLength: 0)

            Menu("Sort", systemImage: "arrow.up.arrow.down") { sortItems }
                .menuStyle(.borderlessButton)
                .fixedSize()
        }
        .padding(.bottom, 4)
    }
}
#endif
