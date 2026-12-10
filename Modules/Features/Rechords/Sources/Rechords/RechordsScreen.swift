import AirbudsKit
import Models
import SpotifySDK
import SwiftData
import SwiftUI

/// The Rechords recap: the animated title with the stats for the chosen period underneath.
public struct RechordsScreen: View {
    // ponytail: loads every play; fine for tens of thousands of rows, add a fetch per period when it is not.
    @Query(sort: \ListeningHistoryEntry.startedAt, order: .reverse) private var entries: [ListeningHistoryEntry]
    @State private var period: RechordsPeriod = .month
    @State private var tunesimo: TunesimoSource.Result?
    @State private var flashbacks: [Flashback] = []
    @Environment(\.modelContext) private var modelContext
    @AppStorage(HistoryBackfill.youtubeMusicOptInKey) private var importYouTube = false
    @AppStorage(HistoryBackfill.spotifyOptInKey) private var importSpotify = false
    @AppStorage(HistoryBackfill.wrappedOptInKey) private var showWrapped = false
    @AppStorage(HistoryBackfill.wrappedCacheKey) private var wrappedCache = Data()
    @AppStorage(HistoryBackfill.wrappedStatusKey) private var wrappedStatus = ""
    #if DEBUG
    @State private var showDevToken = false
    @State private var devToken = ""
    @State private var tunesimoStatus = "Tunesimo: not checked"
    #endif

    private func refreshTunesimo() async {
        do {
            tunesimo = try await TunesimoSource().fetchWeek()
            #if DEBUG
            tunesimoStatus = tunesimo == nil ? "Tunesimo: no token stored"
                : tunesimo?.recap == nil ? "Tunesimo: connected, no weekly recap returned"
                : "Tunesimo: connected"
            #endif
        } catch {
            #if DEBUG
            tunesimoStatus = "Tunesimo: \(error)"
            #endif
        }
    }

    private var recap: RechordsRecap {
        // Tunesimo only serves weeks; every other period (and no connection) falls back to cisum's own data.
        if period == .week, let remote = tunesimo?.recap { return remote }
        if period == .year, showWrapped, let wrapped = try? JSONDecoder().decode(SpotifyWrapped.self, from: wrappedCache), !wrapped.isEmpty {
            return RechordsRecap(wrapped: wrapped)
        }
        return RechordsRecap.make(from: entries, period: period)
    }

    private func removeImported(service: String) {
        try? modelContext.delete(model: ListeningHistoryEntry.self, where: #Predicate { $0.origin == "imported" && $0.streamingService == service })
    }

    public init() {}

    public var body: some View {
        ZStack(alignment: .top) {
            RechordsView()
            ScrollView {
                VStack(spacing: 20) {
                    if let tenure = Tenure(entries: entries) { TenureBadge(tenure: tenure) }
                    Picker("Period", selection: $period) {
                        ForEach(RechordsPeriod.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text(recap.source.title).font(.caption).foregroundStyle(RechordsPalette.textSecondary)
                    if recap.importedPlays > 0 {
                        Text("Includes \(recap.importedPlays) plays imported from your other services")
                            .font(.caption).foregroundStyle(RechordsPalette.textSecondary)
                    }
                    RecapContent(recap: recap)
                    FlashbackPager(flashbacks: flashbacks)
                    Toggle("Include my YouTube Music history", isOn: $importYouTube)
                        .font(.subheadline).foregroundStyle(RechordsPalette.textSecondary)
                    Toggle("Include my Spotify listening", isOn: $importSpotify)
                        .font(.subheadline).foregroundStyle(RechordsPalette.textSecondary)
                    Toggle("Show my Spotify Wrapped (Year)", isOn: $showWrapped)
                        .font(.subheadline).foregroundStyle(RechordsPalette.textSecondary)
                    if showWrapped, !wrappedStatus.isEmpty {
                        Text(wrappedStatus).font(.caption2).foregroundStyle(RechordsPalette.textSecondary)
                    }
                    Text("Read from your signed-in accounts when cisum opens. Spotify only keeps your last 50 plays, so open cisum often. Turning a switch off removes what it imported.")
                        .font(.caption2).foregroundStyle(RechordsPalette.textSecondary)
                    #if DEBUG
                    Button("Connect Tunesimo (dev token)") { showDevToken = true }
                        .font(.caption).foregroundStyle(RechordsPalette.textSecondary)
                    Text(tunesimoStatus).font(.caption2).foregroundStyle(RechordsPalette.textSecondary)
                    #endif
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
            .contentMargins(.top, 210, for: .scrollContent)
            .scrollIndicators(.hidden)
        }
        .onChange(of: importYouTube) { _, on in if !on { removeImported(service: "youtube_music") } }
        .onChange(of: importSpotify) { _, on in if !on { removeImported(service: "spotify") } }
        .onChange(of: showWrapped) { _, on in
            if !on { wrappedCache = Data(); wrappedStatus = "" }
        }
        // Not preferredColorScheme: inside a sheet it flips the whole window dark.
        .environment(\.colorScheme, .dark)
        .task { await refreshTunesimo() }
        .task(id: entries.count) { flashbacks = Flashback.detect(from: entries) }
        #if DEBUG
        .alert("Tunesimo token", isPresented: $showDevToken) {
            SecureField("Bearer token", text: $devToken)
            Button("Save") {
                let token = OAuth2Token(accessToken: devToken, refreshToken: "", expiry: "")
                devToken = ""
                Task {
                    do { try await KeychainTunesimoTokenStorage().save(token) } catch { tunesimoStatus = "Tunesimo: save failed (\(error))" }
                    await refreshTunesimo()
                }
            }
            Button("Cancel", role: .cancel) { devToken = "" }
        } message: {
            Text("Stored in the Keychain on this device only.")
        }
        #endif
    }
}

private struct TenureBadge: View {
    let tenure: Tenure

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "record.circle.fill")
                .foregroundStyle(RechordsPalette.tint(tenure.tier))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(tenure.tier.title) listener").font(.subheadline.weight(.semibold))
                Text(tenure.line).font(.caption).foregroundStyle(RechordsPalette.textSecondary)
                if let next = tenure.tier.next(afterDays: tenure.days) {
                    Text("\(next.daysAway) days to \(next.tier.title)").font(.caption2).foregroundStyle(RechordsPalette.textSecondary)
                }
            }
            Spacer()
        }
        .foregroundStyle(RechordsPalette.text)
        .padding(14)
        .background(RechordsPalette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct RecapContent: View {
    let recap: RechordsRecap

    var body: some View {
        if recap.totalPlays == 0, recap.totalMinutes == 0, recap.topTracks.isEmpty {
            Text("Start listening to see your Rechords")
                .foregroundStyle(RechordsPalette.textSecondary)
                .padding(.top, 40)
        } else {
            VStack(spacing: 20) {
                HStack(spacing: 10) {
                    Stat(value: minutes(recap.totalMinutes), label: "listened")
                    if recap.totalPlays > 0 { Stat(value: "\(recap.totalPlays)", label: "plays") }
                    if recap.distinctArtists > 0 { Stat(value: "\(recap.distinctArtists)", label: "artists") }
                }
                if let day = recap.busiestDay {
                    Text("Busiest day: \(day.date.formatted(.dateTime.month().day())) (\(day.plays) plays) · Longest streak: \(recap.longestStreakDays) days")
                        .font(.caption)
                        .foregroundStyle(RechordsPalette.textSecondary)
                }
                RankedList(title: "Top genres", rows: recap.topGenres) { "\($0.plays) plays" }
                RankedList(title: "Top artists", rows: recap.topArtists) { "\(minutes($0.minutes))" }
                RankedList(title: "Top tracks", rows: recap.topTracks) { "\($0.plays) plays" }
                RankedList(title: "Top albums", rows: recap.topAlbums) { "\(minutes($0.minutes))" }
            }
        }
    }

    private func minutes(_ m: Int) -> String { m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m) min" }
}

private struct Stat: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.weight(.semibold)).foregroundStyle(RechordsPalette.gold)
            Text(label).font(.caption).foregroundStyle(RechordsPalette.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(RechordsPalette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct RankedList: View {
    let title: String
    let rows: [RechordsRecap.Ranked]
    let trailing: (RechordsRecap.Ranked) -> String

    var body: some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.headline).foregroundStyle(RechordsPalette.gold)
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    HStack(spacing: 12) {
                        Text("\(index + 1)").font(.callout.monospacedDigit()).foregroundStyle(RechordsPalette.textSecondary).frame(width: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.name).lineLimit(1)
                            if let subtitle = row.subtitle { Text(subtitle).font(.caption).foregroundStyle(RechordsPalette.textSecondary).lineLimit(1) }
                        }
                        Spacer()
                        // Wrapped rows carry rank only, no counts.
                        if row.plays > 0 || row.minutes > 0 {
                            Text(trailing(row)).font(.caption).foregroundStyle(RechordsPalette.textSecondary)
                        }
                    }
                    .foregroundStyle(RechordsPalette.text)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RechordsPalette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}
