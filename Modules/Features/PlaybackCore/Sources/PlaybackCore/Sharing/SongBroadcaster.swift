//
//  SongBroadcaster.swift
//  PlaybackCore
//
//  Tells the listener's own endpoints what is playing, straight from the device.
//

#if !os(Android)
import Foundation
import Observation

@MainActor
@Observable
public final class SongBroadcaster {
    public enum Status: Equatable, Sendable {
        case sending, ok
        /// The address answered with this HTTP status.
        case refused(Int)
        case unreachable
    }

    /// Sends a request and returns the body and HTTP status.
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)

    public private(set) var endpoints: [SongEndpoint]
    public private(set) var status: [SongEndpoint.ID: Status] = [:]

    @ObservationIgnored private let save: ([SongEndpoint]) -> Void
    @ObservationIgnored private let transport: Transport
    @ObservationIgnored private let settle: Duration
    @ObservationIgnored private var latest = SongUpdate.stopped
    @ObservationIgnored private var latestAt = ContinuousClock.now
    @ObservationIgnored private var hasNews = false
    @ObservationIgnored private var worker: Task<Void, Never>?

    /// - Parameter settle: how long to wait for a burst of changes (skipping, a new track's details
    ///   arriving one by one) to finish, so only the last is sent.
    public init(
        endpoints: [SongEndpoint],
        settle: Duration = .milliseconds(800),
        transport: @escaping Transport = SongBroadcaster.send,
        save: @escaping ([SongEndpoint]) -> Void
    ) {
        self.endpoints = endpoints
        self.settle = settle
        self.transport = transport
        self.save = save
    }

    // MARK: - Songs

    public func update(_ song: SongUpdate) {
        let elapsed = (ContinuousClock.now - latestAt) / .seconds(1)
        guard !latest.covers(song, after: elapsed) else { return }
        latest = song
        latestAt = .now
        guard endpoints.contains(where: \.isOn) else { return }
        hasNews = true
        guard worker == nil else { return }
        worker = Task {
            while hasNews {
                try? await Task.sleep(for: settle)
                hasNews = false
                await deliver(current, to: endpoints.filter(\.isOn))
            }
            worker = nil
        }
    }

    /// The latest song, with its position moved on to now.
    private var current: SongUpdate {
        guard latest.event == .playing, let title = latest.title, let artist = latest.artist else { return latest }
        let elapsed = (ContinuousClock.now - latestAt) / .seconds(1)
        return SongUpdate(
            event: .playing, title: title, artist: artist, album: latest.album, artworkURL: latest.artworkURL,
            duration: latest.duration, position: (latest.position ?? 0) + elapsed
        )
    }

    // MARK: - Endpoints

    public func add(_ endpoint: SongEndpoint) {
        endpoints.append(endpoint)
        save(endpoints)
        retry(endpoint.id)
    }

    /// Sends the current state again, which also shows whether the address works.
    public func retry(_ id: SongEndpoint.ID) {
        status[id] = .sending
        Task {
            await worker?.value
            await deliver(current, to: endpoints.filter { $0.id == id && $0.isOn })
        }
    }

    public func setOn(_ isOn: Bool, for id: SongEndpoint.ID) {
        guard let index = endpoints.firstIndex(where: { $0.id == id }), endpoints[index].isOn != isOn else { return }
        endpoints[index].isOn = isOn
        save(endpoints)
        if isOn { retry(id) } else { sayGoodbye(to: endpoints[index]) }
    }

    public func remove(_ id: SongEndpoint.ID) {
        guard let index = endpoints.firstIndex(where: { $0.id == id }) else { return }
        let endpoint = endpoints.remove(at: index)
        save(endpoints)
        if endpoint.isOn { sayGoodbye(to: endpoint) }
        status[id] = nil
    }

    /// Without this, the last song would stay up at an address that no longer hears from cisum.
    private func sayGoodbye(to endpoint: SongEndpoint) {
        status[endpoint.id] = nil
        Task {
            await worker?.value
            // It may have been turned on again while the last delivery finished.
            guard !endpoints.contains(where: { $0.id == endpoint.id && $0.isOn }) else { return }
            _ = await Self.deliver(.stopped, to: endpoint, over: transport)
        }
    }

    // MARK: - Delivery

    private func deliver(_ song: SongUpdate, to targets: [SongEndpoint]) async {
        await withTaskGroup(of: (SongEndpoint, Status).self) { group in
            for endpoint in targets {
                group.addTask { [transport] in await Self.deliver(song, to: endpoint, over: transport) }
            }
            for await (sent, result) in group {
                guard let index = endpoints.firstIndex(where: { $0.id == sent.id }) else { continue }
                if endpoints[index].isOn { status[sent.id] = result }
                if endpoints[index].messageID != sent.messageID {
                    endpoints[index].messageID = sent.messageID
                    save(endpoints)
                }
            }
        }
    }

    private nonisolated static func deliver(
        _ song: SongUpdate, to endpoint: SongEndpoint, over transport: Transport
    ) async -> (SongEndpoint, Status) {
        var endpoint = endpoint
        do {
            var (data, code) = try await transport(endpoint.request(for: song))
            if code == 404, endpoint.messageID != nil {
                // Someone deleted the message: start a new one.
                endpoint.messageID = nil
                (data, code) = try await transport(endpoint.request(for: song))
            }
            guard (200 ..< 300).contains(code) else { return (endpoint, .refused(code)) }
            if endpoint.isDiscord, endpoint.messageID == nil {
                struct Message: Decodable { let id: String }
                endpoint.messageID = try? JSONDecoder().decode(Message.self, from: data).id
            }
            return (endpoint, .ok)
        } catch {
            return (endpoint, .unreachable)
        }
    }

    /// Keeps no cookies or cache, and does not follow redirects: the song and the key go to the
    /// address the listener typed and nowhere else.
    public nonisolated static let send: Transport = { request in
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    private nonisolated static let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse, newRequest _: URLRequest
        ) async -> URLRequest? { nil }
    }
}
#endif
