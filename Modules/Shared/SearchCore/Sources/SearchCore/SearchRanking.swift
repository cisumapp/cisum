//
//  SearchRanking.swift
//  SearchCore
//
//  Search's ranking: one "Top Results" list and a "You Might Like" row merged from every
//  service's results. Moved out of SearchViewModel unchanged so Android ranks the same way.
//

import Foundation
import Models
import Utilities

public enum SearchRanking {
    public enum UnifiedTopResultsPolicy {
        public static let limit: Int = 25
        // Spotify, YouTube Music, YouTube and Apple Music (the `.providerSDK` slot)
        public static let services: [FederatedService] = [.spotify, .youtubeMusic, .youtube, .providerSDK]
        public static let maxPerService: [FederatedService: Int] = [
            .spotify: 10,
            .youtubeMusic: 8,
            .youtube: 4,
            .providerSDK: 8,
        ]
    }

    enum YouMightLikePolicy {
        public static let limit: Int = 8
        public static let services: [FederatedService] = [.spotify, .providerSDK, .youtubeMusic, .youtube]
    }

    struct UnifiedRankingContext {
        let normalizedQuery: String
        let youtubeArtistSignals: [String: Double]
        let dominantArtist: String?
        let queryHasArtistHint: Bool
        /// Credited artists whose whole name is in the query ("anti-hero taylor swift").
        let namedArtists: [Set<String>]
    }

    public static func buildUnifiedTopResults(for query: String, in sections: [FederatedSearchSection]) -> [FederatedSearchItem] {
        let candidates = UnifiedTopResultsPolicy.services.flatMap { service in
            sections.first(where: { $0.service == service })?.items ?? []
        }
        guard !candidates.isEmpty else { return [] }

        let context = makeUnifiedRankingContext(for: query, candidates: candidates)
        var groupedCandidates: [String: [(item: FederatedSearchItem, score: Double)]] = [:]
        let queryTokens = tokenSet(from: query)

        // A result that shares no word with the query is a source padding its list, not an answer.
        for item in candidates where share(of: queryTokens, foundIn: tokenSet(from: "\(item.title) \(item.subtitle)")) > 0 {
            let key = unifiedResultDedupKey(for: item)
            let score = unifiedResultScore(for: item, context: context)
            PerfLog.info("SearchRanking: [\(item.service.rawValue)] '\(item.title) - \(primaryArtistName(from: item.subtitle))' -> Total Score: \(String(format: "%.3f", score))")
            groupedCandidates[key, default: []].append((item: item, score: score))
        }

        let rankedGroups: [(item: FederatedSearchItem, score: Double)] = groupedCandidates.values.compactMap { group in
            guard let representative = group.max(by: { $0.score < $1.score }) else {
                return nil
            }

            let distinctServiceCount = Set(group.map(\.item.service)).count
            let consensusBoost = consensusConfidenceBoost(forDistinctServiceCount: distinctServiceCount)
            return (item: representative.item, score: representative.score + consensusBoost)
        }
        .sorted { lhs, rhs in
            if lhs.score == rhs.score {
                return providerPriority(for: lhs.item.service) < providerPriority(for: rhs.item.service)
            }
            return lhs.score > rhs.score
        }

        let finalResults = enforceServiceDiversity(
            on: rankedGroups.map(\.item),
            limit: UnifiedTopResultsPolicy.limit,
            queryHasArtistHint: context.queryHasArtistHint
        )

        PerfLog.info("SearchViewModel: Unified ranking order for '\(query)':")
        for (index, item) in finalResults.enumerated() {
            PerfLog.info("  [\(index)] \(item.title) - \(item.subtitle) (Source: \(item.service))")
        }

        return finalResults
    }

    public static func buildYouMightLikeResults(
        for query: String,
        in sections: [FederatedSearchSection],
        anchorResults: [FederatedSearchItem],
        excludingIDs: Set<String>
    ) -> [FederatedSearchItem] {
        let candidates = YouMightLikePolicy.services
            .flatMap { service in
                sections.first(where: { $0.service == service })?.items ?? []
            }
            .filter { !excludingIDs.contains($0.id) }
        guard !candidates.isEmpty else { return [] }

        let normalizedQuery = normalizedRankingText(query)
        let anchorTitle = normalizedRankingText(anchorResults.first?.title ?? "")
        let anchorArtist = normalizedRankingText(primaryArtistName(from: anchorResults.first?.subtitle ?? ""))

        let ranked = candidates.enumerated().map { index, item in
            let itemTitle = normalizedRankingText(item.title)
            let itemArtist = normalizedRankingText(primaryArtistName(from: item.subtitle))

            let querySimilarity = tokenOverlapScore(itemTitle, normalizedQuery)
            let anchorSimilarity = max(
                tokenOverlapScore(itemTitle, anchorTitle),
                tokenOverlapScore(itemArtist, anchorArtist)
            )
            let serviceBoost = item.service == .youtube ? 0.08 : 0.05
            let positionBoost = max(0.0, 0.12 - (Double(index) * 0.02))
            let score = (0.58 * querySimilarity) + (0.30 * anchorSimilarity) + serviceBoost + positionBoost

            return (item: item, score: score)
        }
        .sorted { lhs, rhs in
            if lhs.score == rhs.score {
                return providerPriority(for: lhs.item.service) < providerPriority(for: rhs.item.service)
            }
            return lhs.score > rhs.score
        }
        .map(\.item)

        let deduplicated = dedupeByMetadataPreservingOrder(ranked)
        return Array(deduplicated.prefix(YouMightLikePolicy.limit))
    }

    static func dedupeByMetadataPreservingOrder(_ items: [FederatedSearchItem]) -> [FederatedSearchItem] {
        var seen = Set<String>()
        var deduped: [FederatedSearchItem] = []

        for item in items {
            let key = unifiedResultDedupKey(for: item)
            if seen.insert(key).inserted {
                deduped.append(item)
            }
        }

        return deduped
    }

    static func makeUnifiedRankingContext(for query: String, candidates: [FederatedSearchItem]) -> UnifiedRankingContext {
        let normalizedQuery = normalizedRankingText(query)
        let youtubeArtistSignals = buildYouTubeArtistSignals(from: candidates)
        let dominantArtist = youtubeArtistSignals
            .max(by: { lhs, rhs in lhs.value < rhs.value })?
            .key
        let queryHasArtistHint = queryContainsArtistHint(
            normalizedQuery,
            candidateArtists: Array(youtubeArtistSignals.keys)
        )

        return UnifiedRankingContext(
            normalizedQuery: normalizedQuery,
            youtubeArtistSignals: youtubeArtistSignals,
            dominantArtist: dominantArtist,
            queryHasArtistHint: queryHasArtistHint,
            namedArtists: namedArtists(in: normalizedQuery, candidates: candidates)
        )
    }

    static func namedArtists(in normalizedQuery: String, candidates: [FederatedSearchItem]) -> [Set<String>] {
        let query = tokenSet(from: normalizedQuery)
        let artists = Set(candidates.map { tokenSet(from: primaryArtistName(from: $0.subtitle)) })
        return artists.filter { !$0.isEmpty && $0.isSubset(of: query) }
    }

    static func buildYouTubeArtistSignals(from candidates: [FederatedSearchItem]) -> [String: Double] {
        var signals: [String: Double] = [:]

        let youtubeItems = candidates.filter { $0.service == .youtube }
        for (index, item) in youtubeItems.enumerated() {
            guard case let .youtube(ref) = item.payload, !ref.isMusic else { continue }

            let artist = normalizedRankingText(normalizedMusicDisplayArtist(ref.artist, title: ref.title))
            guard !artist.isEmpty else { continue }

            let viewCount = parseYouTubeViewCount(ref.viewCount ?? "")
            let positionWeight = max(0.30, 1.0 - (Double(index) * 0.16))
            let viewWeight = log10(max(10.0, viewCount + 10.0))
            let totalWeight = positionWeight + (viewWeight * 0.22)

            signals[artist, default: 0] += totalWeight
        }

        let youtubeMusicItems = candidates.filter { $0.service == .youtubeMusic }
        for (index, item) in youtubeMusicItems.enumerated() {
            let artist = normalizedRankingText(primaryArtistName(from: item.subtitle))
            guard !artist.isEmpty else { continue }
            let weight = max(0.20, 0.55 - (Double(index) * 0.10))
            signals[artist, default: 0] += weight
        }

        return signals
    }

    static func queryContainsArtistHint(_ normalizedQuery: String, candidateArtists: [String]) -> Bool {
        if normalizedQuery.contains(" by ") {
            return true
        }

        let queryTokens = tokenSet(from: normalizedQuery)
        guard queryTokens.count >= 3 else { return false }

        for artist in candidateArtists {
            let artistTokenSet = Set(tokenSet(from: artist).filter { $0.count > 2 })
            guard !artistTokenSet.isEmpty else { continue }

            let overlap = Double(queryTokens.intersection(artistTokenSet).count) / Double(artistTokenSet.count)
            if overlap >= 0.67 {
                return true
            }
        }

        return false
    }

    static func unifiedResultScore(for item: FederatedSearchItem, context: UnifiedRankingContext) -> Double {
        let searchableText = normalizedRankingText("\(item.title) \(primaryArtistName(from: item.subtitle))")
        let queryTokens = tokenSet(from: context.normalizedQuery)
        let itemTokens = tokenSet(from: searchableText)

        let overlap: Double = if queryTokens.isEmpty {
            0
        } else {
            Double(queryTokens.intersection(itemTokens).count) / Double(queryTokens.count)
        }

        let containsBoost = (!context.normalizedQuery.isEmpty && searchableText.contains(context.normalizedQuery)) ? 0.16 : 0
        let prefixBoost = (!context.normalizedQuery.isEmpty && searchableText.hasPrefix(context.normalizedQuery)) ? 0.06 : 0
        let providerBoost = providerConfidenceBoost(for: item.service, queryHasArtistHint: context.queryHasArtistHint)
        let qualityBoost = qualityConfidenceBoost(for: item)
        let playabilityBoost = item.isPlayable ? 0.03 : -0.12

        let artistAlignment = itemArtistAlignmentScore(for: item, dominantArtist: context.dominantArtist)
        let artistBoost = inferredArtistBoost(
            for: item.service,
            alignment: artistAlignment,
            hasDominantArtist: context.dominantArtist != nil,
            queryHasArtistHint: context.queryHasArtistHint
        )

        // The query names an artist and this result is credited to someone else: a cover or a
        // fan upload that only mentions them in its title.
        let itemArtist = tokenSet(from: primaryArtistName(from: item.subtitle))
        let otherArtistPenalty = !context.namedArtists.isEmpty && !context.namedArtists.contains { $0.isSubset(of: itemArtist) } ? -0.35 : 0

        let totalScore = (0.68 * overlap)
            + otherArtistPenalty
            + containsBoost
            + prefixBoost
            + providerBoost
            + qualityBoost
            + playabilityBoost
            + artistBoost

        PerfLog.info("SearchRankingBreakdown: '\(item.title)' -> overlap:\(String(format: "%.2f", 0.68 * overlap)) contains:\(containsBoost) prefix:\(prefixBoost) provider:\(providerBoost) quality:\(qualityBoost) playability:\(playabilityBoost) artist:\(String(format: "%.2f", artistBoost))")

        return totalScore
    }

    static func itemArtistAlignmentScore(for item: FederatedSearchItem, dominantArtist: String?) -> Double {
        guard let dominantArtist, !dominantArtist.isEmpty else { return 0 }
        let itemArtist = normalizedRankingText(primaryArtistName(from: item.subtitle))
        guard !itemArtist.isEmpty else { return 0 }
        return tokenOverlapScore(itemArtist, dominantArtist)
    }

    static func inferredArtistBoost(
        for service: FederatedService,
        alignment: Double,
        hasDominantArtist: Bool,
        queryHasArtistHint _: Bool
    ) -> Double {
        guard hasDominantArtist else { return 0 }

        switch service {
        case .youtubeMusic:
            if alignment >= 0.75 {
                return 0.08
            }
            if alignment >= 0.45 {
                return 0.04
            }
            return 0
        case .youtube:
            if alignment >= 0.75 {
                return 0.06
            }
            if alignment >= 0.45 {
                return 0.03
            }
            return 0
        case .spotify:
            return 0
        case .providerSDK:
            // ProviderSDK has exact metadata from the native provider; trust it highly.
            if alignment >= 0.75 {
                return 0.09
            }
            if alignment >= 0.45 {
                return 0.05
            }
            return 0
        }
    }

    static func consensusConfidenceBoost(forDistinctServiceCount count: Int) -> Double {
        switch count {
        case 3...:
            0.10
        case 2:
            0.06
        default:
            0
        }
    }

    static func enforceServiceDiversity(
        on rankedItems: [FederatedSearchItem],
        limit: Int,
        queryHasArtistHint _: Bool
    ) -> [FederatedSearchItem] {
        guard limit > 0 else { return [] }

        var selected: [FederatedSearchItem] = []
        var selectedIDs = Set<String>()
        var serviceCounts: [FederatedService: Int] = [:]

        for item in rankedItems {
            let cap = UnifiedTopResultsPolicy.maxPerService[item.service] ?? limit

            if serviceCounts[item.service, default: 0] >= cap {
                continue
            }

            if selectedIDs.insert(item.id).inserted {
                selected.append(item)
                serviceCounts[item.service, default: 0] += 1
            }

            if selected.count == limit {
                return selected
            }
        }

        if selected.count < limit {
            for item in rankedItems {
                guard selectedIDs.insert(item.id).inserted else { continue }
                selected.append(item)
                if selected.count == limit {
                    break
                }
            }
        }

        // Log the final selected group for debugging
        PerfLog.info("SearchRanking: --- Final Top Results ---")
        for (i, finalItem) in selected.enumerated() {
            PerfLog.info("SearchRanking: #\(i + 1) [\(finalItem.service.rawValue)] '\(finalItem.title)'")
        }

        return selected
    }

    static func unifiedResultDedupKey(for item: FederatedSearchItem) -> String {
        let title = normalizedRankingText(item.title)
        let artist = normalizedRankingText(primaryArtistName(from: item.subtitle))
        return "\(title)|\(artist)"
    }

    public static func primaryArtistName(from subtitle: String) -> String {
        if let first = subtitle.split(separator: "•").first {
            let artist = String(first).trimmingCharacters(in: .whitespacesAndNewlines)
            if !artist.isEmpty {
                return artist
            }
        }

        return subtitle
    }

    static func parseYouTubeViewCount(_ value: String) -> Double {
        let lowercased = value
            .lowercased()
            .replacingOccurrences(of: ",", with: "")

        if let compactRange = lowercased.range(of: "([0-9]+(?:\\.[0-9]+)?)\\s*([kmb])", options: .regularExpression) {
            let compact = String(lowercased[compactRange])
            let numericPart = compact.replacingOccurrences(of: "[^0-9.]", with: "", options: .regularExpression)
            guard let number = Double(numericPart) else { return 0 }

            if compact.contains("b") {
                return number * 1_000_000_000
            }
            if compact.contains("m") {
                return number * 1_000_000
            }
            if compact.contains("k") {
                return number * 1000
            }
            return number
        }

        if let numberRange = lowercased.range(of: "[0-9]+(?:\\.[0-9]+)?", options: .regularExpression),
           let number = Double(lowercased[numberRange])
        {
            if lowercased.contains("billion") {
                return number * 1_000_000_000
            }
            if lowercased.contains("million") {
                return number * 1_000_000
            }
            if lowercased.contains("thousand") {
                return number * 1000
            }
            return number
        }

        return 0
    }

    public static func providerPriority(for service: FederatedService) -> Int {
        switch service {
        case .providerSDK:
            // ISRC-based providers (Qobuz, Tidal, etc.) rank highest — they carry
            // better audio quality and standardized metadata.
            1
        case .youtubeMusic:
            2
        case .youtube:
            3
        case .spotify:
            4
        }
    }

    static func providerConfidenceBoost(for service: FederatedService, queryHasArtistHint: Bool) -> Double {
        switch service {
        case .providerSDK:
            // ISRC-based providers get the highest confidence boost — they
            // provide better audio quality and standardized metadata.
            queryHasArtistHint ? 0.05 : 0.06
        case .youtube:
            queryHasArtistHint ? 0.03 : 0.04
        case .youtubeMusic:
            queryHasArtistHint ? 0.02 : 0.03
        case .spotify:
            0
        }
    }

    static func qualityConfidenceBoost(for item: FederatedSearchItem) -> Double {
        let quality = normalizedRankingText(item.audioQualityLabel ?? "")
        let codec = normalizedRankingText(item.audioCodecLabel ?? "")

        var boost: Double = 0

        if quality.contains("hi res") || quality.contains("hi-res") {
            boost += 0.15
        } else if quality.contains("lossless") || quality == "cd" {
            boost += 0.10
        } else if quality.contains("high") {
            boost += 0.05
        }

        if codec == "flac" {
            boost += 0.02
        } else if codec == "aac" {
            boost += 0.005
        }

        return boost
    }
}
