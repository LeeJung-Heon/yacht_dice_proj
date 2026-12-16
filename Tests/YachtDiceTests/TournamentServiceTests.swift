import Foundation
import Testing
import Supabase
import GameCore
import YachtCore
@testable import YachtDice

private final class TournamentHTTP: URLProtocol, @unchecked Sendable {
    final class State: @unchecked Sendable {
        let lock = NSLock()
        var requests: [(URLRequest, Data?)] = []
        var response = Data()
        func reset(_ data: Data) { lock.withLock { requests = []; response = data } }
        var all: [(URLRequest, Data?)] { lock.withLock { requests } }
    }
    static let state = State()
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "tournament.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let body = Self.body(of: request)
        let data = Self.state.lock.withLock { Self.state.requests.append((request, body)); return Self.state.response }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                                                              headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}

    static func body(of request: URLRequest) -> Data? {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open(); defer { stream.close() }
        var data = Data(); var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

@Suite("토너먼트 서버 호출", .serialized) @MainActor
struct TournamentServiceTests {
    private func service() -> SupabaseService {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [TournamentHTTP.self]
        let client = SupabaseClient(supabaseURL: URL(string: "https://tournament.test")!, supabaseKey: "test",
                                    options: .init(auth: .init(storage: EphemeralAuthStorage(), autoRefreshToken: false),
                                                   global: .init(session: URLSession(configuration: config))))
        return SupabaseService(client: client)
    }

    private func body(_ path: String) throws -> [String: Any] {
        let request = try #require(TournamentHTTP.state.all.last { $0.0.url?.path == path })
        let data = try #require(request.1)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func 입장과_초대_수락은_토너먼트를_안다고_알린다() async throws {
        TournamentHTTP.state.reset(Data(TournamentDecodingTests.roomPlaying.utf8))
        let service = service()
        let room = UUID(), invite = UUID()
        _ = try await service.joinRoom(room, password: nil)
        let join = try body("/rest/v1/rpc/join_room")
        #expect(join["p_tournaments"] as? Bool == true && join["p_room"] as? String == room.uuidString)
        _ = try await service.respond(invite, accept: true)
        let respond = try body("/rest/v1/rpc/respond_invite")
        #expect(respond["p_tournaments"] as? Bool == true && respond["p_accept"] as? Bool == true)
        #expect(respond["p_invite"] as? String == invite.uuidString)
    }

    /// 대진 판은 방장 앱의 첫 로그로 열리므로, 서버가 사람 좌석의 규칙 버전을 견주도록 앉을 때마다 게임별 버전을 알린다.
    @Test func 방을_만들고_앉을_때_게임별_규칙_버전을_알린다() async throws {
        let expected: [String: Int] = ["yacht": MatchLog.rulesVersion, Omok.id: Omok.rulesVersion, CupPong.id: CupPong.rulesVersion,
                                       Alkkagi.id: Alkkagi.rulesVersion, Archery.id: Archery.rulesVersion, Matgo.id: Matgo.rulesVersion,
                                       Seotda.id: Seotda.rulesVersion, Snakes.id: Snakes.rulesVersion, AppleGame.id: AppleGame.rulesVersion]
        let service = service()
        TournamentHTTP.state.reset(Data("\"\(UUID().uuidString)\"".utf8))
        _ = try await service.createRoom(game: Archery.id, title: "넷이서", stake: 10_000, capacity: 4, password: nil, snakesMap: nil)
        #expect(try body("/rest/v1/rpc/create_room")["p_rules_versions"] as? [String: Int] == expected)
        TournamentHTTP.state.reset(Data(TournamentDecodingTests.roomPlaying.utf8))
        _ = try await service.joinRoom(UUID(), password: "1234")
        #expect(try body("/rest/v1/rpc/join_room")["p_rules_versions"] as? [String: Int] == expected)
        _ = try await service.respond(UUID(), accept: true)
        #expect(try body("/rest/v1/rpc/respond_invite")["p_rules_versions"] as? [String: Int] == expected)
    }

    @Test func 토너먼트_상태는_토너먼트_id로_읽는다() async throws {
        TournamentHTTP.state.reset(Data(TournamentDecodingTests.finishedChampion.utf8))
        let service = service()
        let state = try await service.tournamentState(TournamentDecodingTests.tournamentID)
        #expect(state.champion == 0 && state.money.amount == 20000)
        #expect(try body("/rest/v1/rpc/tournament_state")["p_tournament"] as? String == TournamentDecodingTests.tournamentID.uuidString)
    }
}
