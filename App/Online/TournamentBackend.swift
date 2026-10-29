import Foundation
import Supabase

/// 관전 반응 하나(`tournament:<id>` 채널의 `cheer`). 보낸 좌석은 보낸 쪽의 주장이다(판 반응과 같다).
struct TournamentCheer: Codable, Equatable, Sendable {
    let emoji: String
    let seat: Int
}

/// 토너먼트 참가자끼리의 응원 채널. 저장하지 않으며 놓쳐도 대진에 영향이 없다.
protocol TournamentCheerChannel: AnyObject, Sendable {
    var cheers: AsyncStream<TournamentCheer> { get }
    func send(_ cheer: TournamentCheer) async
    func close() async
}

/// 토너먼트 세션이 서버에서 읽는 것.
@MainActor
protocol TournamentBackend: AnyObject {
    func tournamentState(_ id: UUID) async throws -> TournamentState
    func match(_ id: UUID) async throws -> MatchRow
    func cheerChannel(_ id: UUID) -> any TournamentCheerChannel
}

/// 비공개 채널 `tournament:<id 소문자>`의 `cheer` 브로드캐스트. 사람 참가자만 정책이 받아 준다.
/// 보낸 반응은 내게 돌아오지 않으므로(브로드캐스트 기본값) 내 배지는 보내는 쪽이 직접 둔다.
final class SupabaseCheerChannel: TournamentCheerChannel, @unchecked Sendable {
    static let event = "cheer"
    let cheers: AsyncStream<TournamentCheer>
    private let continuation: AsyncStream<TournamentCheer>.Continuation
    private let client: SupabaseClient
    private let topic: String
    private let lock = NSLock()
    private var channel: RealtimeChannelV2?
    private var listenTask: Task<Void, Never>?
    /// 구독하지 못한 이유. 진단용이며, 응원이 오가지 않을 뿐 대진은 그대로다.
    private(set) var subscribeError: String?
    /// 채널에 들어갔는가. 진단용(운영 E2E가 본다).
    var isSubscribed: Bool { lock.withLock { channel }?.status == .subscribed }

    init(client: SupabaseClient, tournamentID: UUID) {
        self.client = client
        topic = "tournament:\(tournamentID.uuidString.lowercased())"
        var continuation: AsyncStream<TournamentCheer>.Continuation!
        // 퍼부어도 최근 몇 개만 남긴다.
        cheers = AsyncStream(bufferingPolicy: .bufferingNewest(8)) { continuation = $0 }
        self.continuation = continuation
        listenTask = Task { [weak self] in await self?.listen() }
    }

    deinit {
        listenTask?.cancel()
        continuation.finish()
    }

    private func listen() async {
        guard let session = try? await client.auth.session else { subscribeError = "로그인되지 않았다"; return }
        await client.realtimeV2.setAuth(session.accessToken)
        let channel = client.channel(topic) { $0.isPrivate = true }
        let messages = channel.broadcastStream(event: Self.event)
        lock.withLock { self.channel = channel }
        do {
            try await channel.subscribeWithError()
        } catch {
            subscribeError = "\(error)"
            return
        }
        for await json in messages {
            if Task.isCancelled { break }
            // 이모지 한 글자인지는 받는 세션이 본다(주 액터).
            if let payload = json["payload"], let cheer = try? payload.decode(as: TournamentCheer.self, decoder: JSONDecoder()),
               (0..<4).contains(cheer.seat) {
                continuation.yield(cheer)
            }
        }
    }

    func send(_ cheer: TournamentCheer) async {
        guard let channel = lock.withLock({ self.channel }), channel.status == .subscribed else { return }
        try? await channel.broadcast(event: Self.event, message: cheer)
    }

    func close() async {
        listenTask?.cancel(); listenTask = nil
        continuation.finish()
        let channel = lock.withLock { () -> RealtimeChannelV2? in
            defer { self.channel = nil }
            return self.channel
        }
        await channel?.unsubscribe()
    }
}

extension SupabaseService: TournamentBackend {
    func tournamentState(_ id: UUID) async throws -> TournamentState {
        do { return try await client.rpc("tournament_state", params: ["p_tournament": AnyJSON.string(id.uuidString)]).execute().value }
        catch { throw Self.mappedError(error) }
    }

    func match(_ id: UUID) async throws -> MatchRow { try await fetchMatch(id: id) }

    func cheerChannel(_ id: UUID) -> any TournamentCheerChannel { SupabaseCheerChannel(client: client, tournamentID: id) }
}
