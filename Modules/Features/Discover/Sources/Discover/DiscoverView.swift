//
//  DiscoverView.swift
//  cisum
//
//  Created by Aarav Gupta on 15/03/26.
//

import Aesthetics
import Kingfisher
import Models
import Player
import SwiftUI
import Tracks
import Utilities
import YouTubeSDK

public struct DiscoverView: View {
    private let youtube = YouTube.shared

    public init() {}

    @State private var sections: [DiscoverSection] = []
    @State private var isLoading: Bool = false
    @State private var didLoadInitialSections: Bool = false
    @State private var errorMessage: String?
    @State private var scrollOffset: CGFloat = 0
    @State private var showRegionPicker = false
    @AppStorage(musicRegionOverrideKey) private var regionOverride = ""

    public var body: some View {
        #if os(iOS)
        NavigationBarView(
            title: String(localized: "Discover"),
            scrollOffset: $scrollOffset,
            customActions: [
                ProfileMenuCustomAction(title: String(localized: "Change Region")) {
                    showRegionPicker = true
                },
            ]
        ) {
            content
        }
        #elseif os(macOS)
        // `NavigationBarView` supplies the ScrollView on iOS. There is no nav bar on macOS,
        // so `content` needs its own or the section grid overflows the window and is clipped.
        ScrollView {
            content
                // `content` reserves 140pt for the iOS nav bar; the shell already clears
                // the search field, so only a small inset is wanted here.
                .contentMargins(.top, 8)
        }
        #endif
    }

    var content: some View {
        LazyVStack(alignment: .leading, spacing: 24) {
            if isLoading, sections.isEmpty {
                ProgressView("Loading Charts...")
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            if let errorMessage, sections.isEmpty {
                ContentUnavailableView(
                    "Unable to Load Discover",
                    systemImage: "chart.line.uptrend.xyaxis",
                    description: Text(errorMessage)
                )

                Button("Retry") {
                    Task {
                        await loadDiscoverSections(force: true)
                    }
                }
                .buttonStyle(.cisumProminent)
            }

            ForEach(sections) { section in
                DiscoverSectionView(section: section)
            }
        }
        .padding(.horizontal, ResponsiveLayout.pageMargin())
        #if os(iOS)
        // Clears the floating mini player, which sits over the content on iOS. The macOS
        // transport lives in the band above the content, so nothing floats here.
        .padding(.bottom, 120)
        // Reserves the translucent nav bar, which is drawn over the scroll content.
        .contentMargins(.top, 140)
        #endif
        .sheet(isPresented: $showRegionPicker) {
            RegionPicker(selection: $regionOverride)
        }
        .onChange(of: regionOverride) {
            sections = []
            Task { await loadDiscoverSections(force: true) }
        }
        .task {
            if let cached = await DiscoverCache.load() {
                sections = cached.sections
                didLoadInitialSections = true
                // Show the cached charts at once, then refresh them if they are old. macOS has
                // no pull to refresh, so without this a cached page never updated.
                if Date().timeIntervalSince(cached.timestamp) > DiscoverCache.maxAge {
                    await loadDiscoverSections(force: true)
                }
            } else {
                await loadDiscoverSections()
            }
        }
        .refreshable {
            await loadDiscoverSections(force: true)
        }
    }

    @MainActor
    private func loadDiscoverSections(force: Bool = false) async {
        if isLoading {
            return
        }
        if didLoadInitialSections, !force {
            return
        }

        isLoading = true
        errorMessage = nil
        defer {
            isLoading = false
            didLoadInitialSections = true
        }

        let countryCode = Utilities.resolvedMusicRegionCode()

        async let songsTask = youtube.charts.getTopSongs(country: countryCode)
        async let videosTask = youtube.charts.getTopVideos(country: countryCode)
        async let artistsTask = youtube.charts.getTopArtists(country: countryCode)
        async let trendingTask = youtube.charts.getTrending(country: countryCode)

        var loadedSections: [DiscoverSection] = []
        var lastError: Error?

        do {
            let songs = try await songsTask
            if !songs.isEmpty {
                loadedSections.append(
                    .init(
                        id: "songs", title: String(localized: "Top Songs"), subtitle: "YouTube Music",
                        items: Array(songs.prefix(10))
                    )
                )
            }
        } catch {
            PerfLog.error("Discover: chart section load failed: \(error.localizedDescription)")
            lastError = error
        }

        do {
            let videos = try await videosTask
            if !videos.isEmpty {
                loadedSections.append(
                    .init(
                        id: "videos", title: String(localized: "Top Videos"), subtitle: "YouTube",
                        items: Array(videos.prefix(10))
                    )
                )
            }
        } catch {
            PerfLog.error("Discover: chart section load failed: \(error.localizedDescription)")
            lastError = error
        }

        do {
            let artists = try await artistsTask
            if !artists.isEmpty {
                loadedSections.append(
                    .init(
                        id: "artists", title: String(localized: "Top Artists"), subtitle: "YouTube Music",
                        items: Array(artists.prefix(10))
                    )
                )
            }
        } catch {
            PerfLog.error("Discover: chart section load failed: \(error.localizedDescription)")
            lastError = error
        }

        do {
            let trending = try await trendingTask
            if !trending.isEmpty {
                loadedSections.append(
                    .init(
                        id: "trending", title: String(localized: "Trending"), subtitle: "YouTube",
                        items: Array(trending.prefix(10))
                    )
                )
            }
        } catch {
            PerfLog.error("Discover: chart section load failed: \(error.localizedDescription)")
            lastError = error
        }

        if loadedSections.isEmpty, !sections.isEmpty {
            return // a failed refresh keeps the charts already on screen
        }
        sections = loadedSections
        if loadedSections.isEmpty {
            errorMessage = lastError?.localizedDescription ?? String(localized: "No chart data was returned.")
        } else {
            DiscoverCache(sections: loadedSections, timestamp: Date()).save()
        }
    }
}

private struct DiscoverCache: Codable {
    let sections: [DiscoverSection]
    let timestamp: Date
    /// Bumped when what is cached stops being trustworthy (a file written before the SDK parsed
    /// charts correctly held rows titled "Unknown"), so such a file is dropped, not shown.
    var version = Self.currentVersion

    private static let currentVersion = 2
    /// How long cached charts are shown without a refresh behind them.
    static let maxAge: TimeInterval = 30 * 60

    static var cacheFileURL: URL {
        let paths = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
        return paths[0].appendingPathComponent("cisum_discover_cache_v2.json") // v2: v1 held artist rows named "Unknown" and was never refreshed
    }

    static func load() async -> DiscoverCache? {
        await Task.detached {
            guard let data = try? Data(contentsOf: cacheFileURL) else { return nil }
            guard let cache = try? JSONDecoder().decode(DiscoverCache.self, from: data),
                  cache.version == currentVersion
            else { return nil }
            return cache
        }.value
    }

    func save() {
        Task.detached { [self] in
            if let data = try? JSONEncoder().encode(self) {
                try? data.write(to: Self.cacheFileURL)
            }
        }
    }
}

/// Charts country list. "" means follow the device region; the rest are the codes YouTube Music offers.
private struct RegionPicker: View {
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss

    private let countries: [(code: String, name: String)] = YouTubeChartsClient.supportedCountryCodes
        .map { ($0, $0 == "ZZ" ? String(localized: "Global") : (Locale.current.localizedString(forRegionCode: $0) ?? $0)) }
        .sorted { $0.code == "ZZ" || ($1.code != "ZZ" && $0.name < $1.name) }

    var body: some View {
        NavigationStack {
            List {
                row(code: "", name: String(localized: "Automatic"), detail: Locale.current.localizedString(forRegionCode: resolvedMusicRegionCode()))
                ForEach(countries, id: \.code) { row(code: $0.code, name: $0.name, detail: nil) }
            }
            .navigationTitle("Region")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
                .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func row(code: String, name: String, detail: String?) -> some View {
        Button {
            selection = code
            dismiss()
        } label: {
            HStack {
                Text("\(Self.flag(code)) \(name)")
                Spacer()
                if let detail { Text(detail).foregroundStyle(.secondary) }
                if selection == code { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
        }
        .buttonStyle(.plain)
    }

    private static func flag(_ code: String) -> String {
        guard code.count == 2, code != "ZZ" else { return "🌐" }
        return String(code.uppercased().unicodeScalars.compactMap { Unicode.Scalar(127_397 + $0.value) }.map(Character.init))
    }
}

private struct DiscoverSection: Identifiable, Codable {
    let id: String
    let title: String
    let subtitle: String
    let items: [YouTubeChartItem]
}

private struct DiscoverSectionView: View {
    let section: DiscoverSection

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(section.title)
                    .font(.title3.weight(.semibold))
                Text(section.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            LazyVStack(spacing: 0) {
                let itemsWithRank = Array(zip(section.items.indices, section.items))
                ForEach(itemsWithRank, id: \.1.id) { index, item in
                    DiscoverChartRow(rank: index + 1, item: item)
                }
            }
        }
    }
}

private struct DiscoverChartRow: View {
    let rank: Int
    let item: YouTubeChartItem

    @Environment(\.playbackCommands) private var playbackCommands
    @Environment(PlayerPresentationController.self) private var playerPresentationController
    @Environment(\.router) private var router

    var body: some View {
        Button {
            playItem(item)
        } label: {
            HStack(spacing: 0) {
                Text("#\(rank)")
                    .font(.caption.weight(.bold))
                    .frame(width: 34, alignment: .leading)
                    .foregroundStyle(.secondary)
                    .padding(.leading)

                TrackListItem(
                    trackName: item.title,
                    artistName: item.subtitle,
                    artworkURL: item.thumbnailURL,
                    reservesMenuSpace: ref != nil
                )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.cisumPlain)
        .trackRowMenu(ref: ref)
    }

    private var ref: PlayableRef? {
        guard item.type == .song || item.type == .video else { return nil }
        return .youtubeMusic(videoID: item.id, title: item.title, artist: item.subtitle, artworkURL: item.thumbnailURL)
    }

    private func playItem(_ item: YouTubeChartItem) {
        if let ref {
            playbackCommands?.load(ref, preserveQueue: false)
            playerPresentationController.expand()
        } else if item.type == .artist {
            router.navigate(to: .artist(id: item.id))
        }
    }
}

#Preview {
    DiscoverView()
}
