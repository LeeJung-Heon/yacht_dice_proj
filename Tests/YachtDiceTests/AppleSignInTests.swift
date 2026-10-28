import Foundation
import Supabase
import Testing
@testable import YachtDice

/// Apple 로그인과 기록 옮기기의 요청 순서를 네트워크 없이 본다.
private final class AccountHTTP: URLProtocol, @unchecked Sendable {
    static let anon = UUID(uuidString: "00000000-0000-0000-0000-0000000000aa")!
    static let account = UUID(uuidString: "00000000-0000-0000-0000-0000000000bb")!
    static let token = UUID(uuidString: "00000000-0000-0000-0000-0000000000cc")!
    static let secondToken = UUID(uuidString: "00000000-0000-0000-0000-0000000000dd")!
    /// `complete_account_transfer`의 차례별 응답. 비면 성공이다.
    enum Reply { case ok, invalid, offline }
    final class State: @unchecked Sendable {
        let lock = NSLock()
        var requests: [(method: String, path: String, query: String?, body: Data?)] = []
        var beginFails = false
        var completeReplies: [Reply] = []
        var begins = 0
        func reset(beginFails: Bool = false, complete: [Reply] = []) {
            lock.withLock { requests = []; self.beginFails = beginFails; completeReplies = complete; begins = 0 }
        }
        var paths: [String] { lock.withLock { requests.map { $0.path + ($0.query.map { "?" + $0 } ?? "") } } }
        var all: [(method: String, path: String, query: String?, body: Data?)] { lock.withLock { requests } }
    }
    static let state = State()
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "account.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    private static func body(of request: URLRequest) -> Data? {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open(); defer { stream.close() }
        var data = Data(); var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable { let n = stream.read(&buffer, maxLength: buffer.count); if n <= 0 { break }; data.append(buffer, count: n) }
        return data
    }
    private static func session(uid: UUID, anonymous: Bool, refresh: String) -> String {
        """
        {"access_token":"\(anonymous ? "anon" : "account")-access","token_type":"bearer","expires_in":3600,"expires_at":\(Int(Date().timeIntervalSince1970) + 3600),"refresh_token":"\(refresh)",
         "user":{"id":"\(uid.uuidString)","aud":"authenticated","created_at":"2026-10-27T00:00:00Z","updated_at":"2026-10-27T00:00:00Z","is_anonymous":\(anonymous)}}
        """
    }
    override func startLoading() {
        let url = request.url!
        let method = request.httpMethod ?? "GET"
        let reply: (status: Int, json: String)?
        Self.state.lock.lock()
        Self.state.requests.append((method, url.path, url.query, Self.body(of: request)))
        switch url.path {
        case "/auth/v1/signup": reply = (200, Self.session(uid: Self.anon, anonymous: true, refresh: "anon-refresh"))
        case "/auth/v1/token" where url.query?.contains("grant_type=refresh_token") == true:
            reply = (200, Self.session(uid: Self.anon, anonymous: true, refresh: "anon-refresh-2"))
        case "/auth/v1/token": reply = (200, Self.session(uid: Self.account, anonymous: false, refresh: "account-refresh"))
        case "/rest/v1/rpc/begin_account_transfer":
            Self.state.begins += 1
            reply = Self.state.beginFails ? (500, #"{"code":"XX000","message":"boom","details":null,"hint":null}"#)
                : (200, "\"\((Self.state.begins == 1 ? Self.token : Self.secondToken).uuidString)\"")
        case "/rest/v1/rpc/ensure_account": reply = (200, #"{"uid":"\#(Self.account.uuidString)","nickname":null,"tag":null,"avatar_style":3}"#)
        case "/rest/v1/rpc/am_i_admin": reply = (200, "false")
        case "/rest/v1/rpc/complete_account_transfer":
            let next = Self.state.completeReplies.isEmpty ? .ok : Self.state.completeReplies.removeFirst()
            switch next {
            case .ok: reply = (200, #"{"matches":2,"profiles":1,"designs":0,"tokens":1}"#)
            case .invalid: reply = (400, #"{"code":"P0001","message":"transfer invalid","details":null,"hint":null}"#)
            case .offline: reply = nil
            }
        default: reply = (200, "[]")
        }
        Self.state.lock.unlock()
        guard let reply else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: nil,
                                                              headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.json.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private final class AccountAuthStorage: AuthLocalStorage, @unchecked Sendable {
    let lock = NSLock(); private var values: [String: Data] = [:]
    func store(key: String, value: Data) throws { lock.withLock { values[key] = value } }
    func retrieve(key: String) throws -> Data? { lock.withLock { values[key] } }
    func remove(key: String) throws { _ = lock.withLock { values.removeValue(forKey: key) } }
}

@Suite("Apple 로그인", .serialized) @MainActor
struct AppleSignInTests {
    private static func client() -> SupabaseClient {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [AccountHTTP.self]
        return SupabaseClient(supabaseURL: URL(string: "https://account.test")!, supabaseKey: "test",
                              options: .init(auth: .init(storage: AccountAuthStorage(), autoRefreshToken: false),
                                             global: .init(session: URLSession(configuration: config))))
    }
    private func service() -> SupabaseService {
        SupabaseService(client: Self.client(), sideClient: { Self.client() }, transferStore: AccountAuthStorage())
    }
    private func index(_ paths: [String], _ needle: String, after start: Int = 0) -> Int? {
        paths.indices.first { $0 >= start && paths[$0].contains(needle) }
    }

    @Test func 세션이_없으면_복원해도_익명_계정을_만들지_않는다() async {
        AccountHTTP.state.reset()
        let service = service()
        await service.restoreSession()
        #expect(service.authState == .signedOut && !service.isAccount)
        #expect(!AccountHTTP.state.paths.contains { $0.hasPrefix("/auth/v1/signup") })
    }

    @Test func 익명_세션이_없으면_옮기기_없이_로그인한다() async throws {
        AccountHTTP.state.reset()
        let service = service()
        let summary = try await service.signInWithApple(idToken: "apple-id-token", rawNonce: "raw-nonce")
        #expect(summary == nil)
        #expect(service.isAccount && service.uid == AccountHTTP.account && service.account?.avatarStyle == 3)
        let paths = AccountHTTP.state.paths
        #expect(!paths.contains { $0.contains("begin_account_transfer") || $0.contains("complete_account_transfer") })
        let token = try #require(AccountHTTP.state.all.first { $0.path == "/auth/v1/token" })
        #expect(token.query?.contains("grant_type=id_token") == true)
        let sentBody = try #require(token.body)
        let body = try #require(try JSONSerialization.jsonObject(with: sentBody) as? [String: Any])
        #expect(body["provider"] as? String == "apple" && body["id_token"] as? String == "apple-id-token" && body["nonce"] as? String == "raw-nonce")
    }

    @Test func 익명_세션이_있으면_표를_받고_로그인한_뒤_옮긴다() async throws {
        AccountHTTP.state.reset()
        let service = service()
        await service.signIn()
        #expect(service.uid == AccountHTTP.anon && !service.isAccount)
        let summary = try await service.signInWithApple(idToken: "apple-id-token", rawNonce: "raw-nonce")
        #expect(summary == TransferSummary(matches: 2, profiles: 1, designs: 0, tokens: 1))
        let paths = AccountHTTP.state.paths
        let begin = try #require(index(paths, "begin_account_transfer"))
        let token = try #require(index(paths, "grant_type=id_token"))
        let ensure = try #require(index(paths, "ensure_account"))
        let complete = try #require(index(paths, "complete_account_transfer"))
        #expect(begin < token && token < ensure && ensure < complete)
        let sent = String(decoding: try #require(AccountHTTP.state.all[complete].body), as: UTF8.self).lowercased()
        #expect(sent.contains(AccountHTTP.token.uuidString.lowercased()))
        #expect(!service.transferPending)
    }

    @Test func 표를_받지_못하면_로그인하지_않고_알린다() async throws {
        AccountHTTP.state.reset(beginFails: true)
        let service = service()
        await service.signIn()
        await #expect(throws: SupabaseService.ServiceError.transferUnavailable) {
            _ = try await service.signInWithApple(idToken: "apple-id-token", rawNonce: "raw-nonce")
        }
        #expect(!AccountHTTP.state.paths.contains { $0.contains("grant_type=id_token") }, "익명 세션을 버리고 로그인했다")
        #expect(service.uid == AccountHTTP.anon && !service.isAccount)
    }

    @Test func 표가_무효면_남긴_익명_세션으로_새_표를_받아_옮긴다() async throws {
        AccountHTTP.state.reset(complete: [.invalid, .ok])
        let service = service()
        await service.signIn()
        let summary = try await service.signInWithApple(idToken: "apple-id-token", rawNonce: "raw-nonce")
        #expect(summary == TransferSummary(matches: 2, profiles: 1, designs: 0, tokens: 1))
        let all = AccountHTTP.state.all, paths = AccountHTTP.state.paths
        let firstComplete = try #require(index(paths, "complete_account_transfer"))
        let refresh = try #require(index(paths, "grant_type=refresh_token", after: firstComplete))
        let secondBegin = try #require(index(paths, "begin_account_transfer", after: refresh))
        let secondComplete = try #require(index(paths, "complete_account_transfer", after: secondBegin))
        let refreshBody = String(decoding: try #require(all[refresh].body), as: UTF8.self)
        #expect(refreshBody.contains("anon-refresh"), "남겨 둔 익명 세션으로 새 표를 받지 않았다: \(refreshBody)")
        let sent = String(decoding: try #require(all[secondComplete].body), as: UTF8.self).lowercased()
        #expect(sent.contains(AccountHTTP.secondToken.uuidString.lowercased()))
        #expect(!service.transferPending)
    }

    @Test func 옮기기가_망_오류면_표를_남겨_다음_복원에서_낸다() async throws {
        AccountHTTP.state.reset(complete: [.offline, .ok])
        let service = service()
        await service.signIn()
        let summary = try await service.signInWithApple(idToken: "apple-id-token", rawNonce: "raw-nonce")
        #expect(summary == nil && service.transferPending && service.isAccount)
        await service.restoreSession()
        #expect(!service.transferPending)
        #expect(AccountHTTP.state.paths.filter { $0.contains("complete_account_transfer") }.count == 2)
    }

    @Test func 로그아웃은_이_기기_토큰을_먼저_지우고_등록은_RPC로_한다() async throws {
        AccountHTTP.state.reset()
        let service = service()
        _ = try await service.signInWithApple(idToken: "apple-id-token", rawNonce: "raw-nonce")
        try await service.registerDeviceToken("tok-1")
        let register = try #require(AccountHTTP.state.all.first { $0.path == "/rest/v1/rpc/register_device_token" })
        #expect(String(decoding: try #require(register.body), as: UTF8.self).contains("tok-1"))
        await service.signOut(releasingDeviceToken: "tok-1")
        let all = AccountHTTP.state.all
        let delete = try #require(all.firstIndex { $0.method == "DELETE" && $0.path == "/rest/v1/device_tokens" && ($0.query ?? "").contains("tok-1") })
        let logout = try #require(all.firstIndex { $0.path == "/auth/v1/logout" })
        #expect(delete < logout)
        #expect(service.authState == .signedOut)
    }
}
