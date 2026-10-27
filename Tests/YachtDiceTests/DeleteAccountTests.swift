import Foundation
import Supabase
import Testing
@testable import YachtDice

/// 계정 삭제 함수 호출을 네트워크 없이 본다.
private final class DeleteHTTP: URLProtocol, @unchecked Sendable {
    static let account = UUID(uuidString: "00000000-0000-0000-0000-0000000000dd")!
    final class State: @unchecked Sendable {
        let lock = NSLock()
        var status = 200
        var calls: [(path: String, auth: String?, body: Data?)] = []
        func reset(status: Int) { lock.withLock { self.status = status; calls = [] } }
    }
    static let state = State()
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "delete.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    private static func body(of request: URLRequest) -> Data? {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open(); defer { stream.close() }
        var data = Data(); var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable { let n = stream.read(&buffer, maxLength: buffer.count); if n <= 0 { break }; data.append(buffer, count: n) }
        return data
    }
    override func startLoading() {
        let url = request.url!
        let status = Self.state.lock.withLock { () -> Int in
            Self.state.calls.append((url.path, request.value(forHTTPHeaderField: "Authorization"), Self.body(of: request)))
            return Self.state.status
        }
        var code = 200, json = "[]"
        switch url.path {
        case "/auth/v1/token":
            json = """
            {"access_token":"account-token","token_type":"bearer","expires_in":3600,"expires_at":\(Int(Date().timeIntervalSince1970) + 3600),"refresh_token":"r",
             "user":{"id":"\(Self.account.uuidString)","aud":"authenticated","created_at":"2026-10-27T00:00:00Z","updated_at":"2026-10-27T00:00:00Z","is_anonymous":false}}
            """
        case "/rest/v1/rpc/ensure_account": json = #"{"uid":"\#(Self.account.uuidString)","nickname":"지움","tag":1,"avatar_style":0}"#
        case "/rest/v1/rpc/am_i_admin": json = "false"
        case "/functions/v1/delete-account":
            code = status; json = status == 200 ? #"{"deleted":true}"# : #"{"error":"apple"}"#
        default: break
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: code, httpVersion: nil,
                                                              headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private final class DeleteAuthStorage: AuthLocalStorage, @unchecked Sendable {
    let lock = NSLock(); private var values: [String: Data] = [:]
    func store(key: String, value: Data) throws { lock.withLock { values[key] = value } }
    func retrieve(key: String) throws -> Data? { lock.withLock { values[key] } }
    func remove(key: String) throws { _ = lock.withLock { values.removeValue(forKey: key) } }
}

@Suite("계정 삭제", .serialized) @MainActor
struct DeleteAccountTests {
    private func signedIn() async throws -> SupabaseService {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [DeleteHTTP.self]
        let client = SupabaseClient(supabaseURL: URL(string: "https://delete.test")!, supabaseKey: "test",
                                    options: .init(auth: .init(storage: DeleteAuthStorage()),
                                                   global: .init(session: URLSession(configuration: config))))
        let service = SupabaseService(client: client)
        _ = try await service.signInWithApple(idToken: "id", rawNonce: "n")
        return service
    }

    @Test func 삭제는_계정_토큰과_인증_코드를_보내고_성공하면_로그아웃한다() async throws {
        DeleteHTTP.state.reset(status: 200)
        let service = try await signedIn()
        try await service.deleteAccount(authorizationCode: "apple-code")
        let call = try #require(DeleteHTTP.state.calls.first { $0.path == "/functions/v1/delete-account" })
        #expect(call.auth == "Bearer account-token")
        let body = try #require(call.body)
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: String])
        #expect(json == ["authorizationCode": "apple-code"])
        #expect(service.authState == .signedOut && service.account == nil && !service.isAccount)
    }

    @Test func 삭제가_실패하면_세션을_남기고_오류를_낸다() async throws {
        DeleteHTTP.state.reset(status: 502)
        let service = try await signedIn()
        await #expect(throws: (any Error).self) { try await service.deleteAccount(authorizationCode: "apple-code") }
        #expect(service.isAccount && service.uid == DeleteHTTP.account)
    }
}
