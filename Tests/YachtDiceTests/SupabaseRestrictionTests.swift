import Foundation
import Testing
import Supabase
@testable import YachtDice

private final class RestrictionHTTP: URLProtocol, @unchecked Sendable {
    static let uid = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    final class State: @unchecked Sendable {
        let lock = NSLock()
        var requests: [URLRequest] = []
        var rows = Data("[]".utf8)
        func reset(rows: Data = Data("[]".utf8)) { lock.withLock { requests = []; self.rows = rows } }
        var all: [URLRequest] { lock.withLock { requests } }
    }
    static let state = State()
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "restriction.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        let rows = Self.state.lock.withLock { Self.state.requests.append(request); return Self.state.rows }
        let status: Int, data: Data
        if url.path.hasPrefix("/auth/") {
            status = 200
            data = Data("""
            {"access_token":"test","token_type":"bearer","expires_in":3600,"expires_at":\(Int(Date().timeIntervalSince1970)+3600),"refresh_token":"test", "user":{"id":"\(Self.uid.uuidString)","aud":"authenticated","created_at":"2026-10-27T00:00:00Z","updated_at":"2026-10-27T00:00:00Z","is_anonymous":true}}
            """.utf8)
        } else if request.httpMethod == "GET" {
            status = 200; data = rows
        } else if request.httpMethod == "DELETE", url.query?.contains("status=eq.waiting") == true {
            status = 200; data = Data("[]".utf8)
        } else {
            status = 400
            let message = request.httpMethod == "DELETE" ? "match cannot be deleted" : "match in progress"
            data = Data("{\"code\":\"P0001\",\"message\":\"\(message)\",\"details\":null,\"hint\":null}".utf8)
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                                              headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private final class RestrictionAuthStorage: AuthLocalStorage, @unchecked Sendable {
    let lock = NSLock(); private var values: [String: Data] = [:]
    func store(key: String, value: Data) throws { lock.withLock { values[key] = value } }
    func retrieve(key: String) throws -> Data? { lock.withLock { values[key] } }
    func remove(key: String) throws { _ = lock.withLock { values.removeValue(forKey: key) } }
}

@Suite("서버 경기 제한 오류", .serialized) @MainActor
struct SupabaseRestrictionTests {
    private func service() async -> SupabaseService {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [RestrictionHTTP.self]
        let client = SupabaseClient(supabaseURL: URL(string: "https://restriction.test")!, supabaseKey: "test",
                                   options: .init(auth: .init(storage: RestrictionAuthStorage()),
                                                  global: .init(session: URLSession(configuration: config))))
        let service = SupabaseService(client: client)
        await service.signIn(); #expect(service.uid == RestrictionHTTP.uid)
        return service
    }
    @Test func 진행_중_방_만들기는_한국어_오류로_한번만_거부한다() async throws {
        RestrictionHTTP.state.reset(); let service = await service()
        do { _ = try await service.createRoom(name: "나"); Issue.record("새 방을 만들었다") }
        catch SupabaseService.ServiceError.matchInProgress { }
        catch { Issue.record("제한 오류를 번역하지 않았다: \(error)") }
        #expect(RestrictionHTTP.state.all.filter { $0.httpMethod == "POST" && $0.url?.path == "/rest/v1/matches" }.count == 1)
        #expect(SupabaseService.ServiceError.matchInProgress.localizedDescription == "진행 중인 경기가 있습니다. 그 경기를 먼저 끝내 주세요.")
    }
    @Test func 진행_중_참가도_같은_제한_오류로_거부한다() async throws {
        RestrictionHTTP.state.reset(); let service = await service()
        do { _ = try await service.joinRoom(code: "123456", name: "나"); Issue.record("다른 방에 들어갔다") }
        catch SupabaseService.ServiceError.matchInProgress { }
        catch { Issue.record("제한 오류를 번역하지 않았다: \(error)") }
    }
    @Test func 지우기_거부는_목록을_유지하고_명확한_오류를_낸다() async throws {
        let row = MatchRow(id: UUID(), code: "123456", hostUid: RestrictionHTTP.uid, guestUid: UUID(), hostName: "나", guestName: "상대",
                           log: Data("{}".utf8), eventCount: 0, status: "playing", totals: nil, clock: MatchClock())
        RestrictionHTTP.state.reset(rows: try JSONEncoder().encode([row])); let service = await service()
        #expect(service.myMatches == [row])
        do { try await service.deleteMatch(id: row.id); Issue.record("진행 중인 경기를 지웠다") }
        catch SupabaseService.ServiceError.cannotDelete { }
        catch { Issue.record("삭제 오류를 번역하지 않았다: \(error)") }
        #expect(service.myMatches == [row])
        #expect(SupabaseService.ServiceError.cannotDelete.localizedDescription.contains("지울 수 없습니다"))
    }
}
