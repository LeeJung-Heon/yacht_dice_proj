import Foundation
import Supabase
import Testing
@testable import YachtDice

/// Apple 로그인과 기록 옮기기의 요청 순서를 네트워크 없이 본다.
private final class AccountHTTP: URLProtocol, @unchecked Sendable {
    static let anon = UUID(uuidString: "00000000-0000-0000-0000-0000000000aa")!
    static let account = UUID(uuidString: "00000000-0000-0000-0000-0000000000bb")!
    static let token = UUID(uuidString: "00000000-0000-0000-0000-0000000000cc")!
    final class State: @unchecked Sendable {
        let lock = NSLock()
        var requests: [(path: String, query: String?, body: Data?)] = []
        func reset() { lock.withLock { requests = [] } }
        var paths: [String] { lock.withLock { requests.map { $0.path + ($0.query.map { "?" + $0 } ?? "") } } }
        var all: [(path: String, query: String?, body: Data?)] { lock.withLock { requests } }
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
    private static func session(uid: UUID, anonymous: Bool) -> String {
        """
        {"access_token":"test","token_type":"bearer","expires_in":3600,"expires_at":\(Int(Date().timeIntervalSince1970) + 3600),"refresh_token":"test",
         "user":{"id":"\(uid.uuidString)","aud":"authenticated","created_at":"2026-10-27T00:00:00Z","updated_at":"2026-10-27T00:00:00Z","is_anonymous":\(anonymous)}}
        """
    }
    override func startLoading() {
        let url = request.url!
        Self.state.lock.withLock { Self.state.requests.append((url.path, url.query, Self.body(of: request))) }
        let json: String
        switch url.path {
        case "/auth/v1/signup": json = Self.session(uid: Self.anon, anonymous: true)
        case "/auth/v1/token": json = Self.session(uid: Self.account, anonymous: false)
        case "/rest/v1/rpc/begin_account_transfer": json = "\"\(Self.token.uuidString)\""
        case "/rest/v1/rpc/ensure_account": json = #"{"uid":"\#(Self.account.uuidString)","nickname":null,"tag":null,"avatar_style":3}"#
        case "/rest/v1/rpc/complete_account_transfer": json = #"{"matches":2,"profiles":1,"designs":0,"tokens":1}"#
        default: json = "[]"
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                                              headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8)); client?.urlProtocolDidFinishLoading(self)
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
    private func service() -> SupabaseService {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [AccountHTTP.self]
        let client = SupabaseClient(supabaseURL: URL(string: "https://account.test")!, supabaseKey: "test",
                                    options: .init(auth: .init(storage: AccountAuthStorage()),
                                                   global: .init(session: URLSession(configuration: config))))
        UserDefaults.standard.removeObject(forKey: SupabaseService.pendingTransferKey)
        return SupabaseService(client: client)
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
        let begin = try #require(paths.firstIndex { $0.contains("begin_account_transfer") })
        let token = try #require(paths.firstIndex { $0.hasPrefix("/auth/v1/token") })
        let ensure = try #require(paths.firstIndex { $0.contains("ensure_account") })
        let complete = try #require(paths.firstIndex { $0.contains("complete_account_transfer") })
        #expect(begin < token && token < ensure && ensure < complete)
        let sent = try #require(AccountHTTP.state.all[complete].body)
        #expect(String(decoding: sent, as: UTF8.self).contains(AccountHTTP.token.uuidString.lowercased())
                || String(decoding: sent, as: UTF8.self).contains(AccountHTTP.token.uuidString))
        #expect(UserDefaults.standard.string(forKey: SupabaseService.pendingTransferKey) == nil)
    }
}
