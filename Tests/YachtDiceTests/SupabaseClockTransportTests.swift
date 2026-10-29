import Foundation
import Testing
import Supabase
import GameCore
@testable import YachtDice

private final class ClockHTTP: URLProtocol, @unchecked Sendable {
    final class State: @unchecked Sendable {
        let lock = NSLock()
        var requests: [URLRequest] = []
        var response = Data()
        func reset(_ data: Data) { lock.withLock { requests = []; response = data } }
        var all: [URLRequest] { lock.withLock { requests } }
    }
    static let state = State()
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "clock.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let data = Self.state.lock.withLock { Self.state.requests.append(request); return Self.state.response }
        if request.httpMethod == "PATCH" {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
        } else {
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                                                                  headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}
}

@Suite("서버 시계 전송", .serialized) @MainActor
struct SupabaseClockTransportTests {
    private func transport() -> SupabaseTurnTransport {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [ClockHTTP.self]
        let client = SupabaseClient(supabaseURL: URL(string: "https://clock.test")!, supabaseKey: "test",
                                    options: .init(global: .init(session: URLSession(configuration: config))))
        return SupabaseTurnTransport(client: client, matchID: UUID(), realtimeEnabled: false)
    }
    private func row() throws -> MatchRow {
        MatchRow(id: UUID(), code: "123456", hostUid: UUID(), guestUid: UUID(), hostName: "A", guestName: "B",
                 log: try MoveLog<Omok>(opening: .init(firstSeat: 0, seed: 1)).encoded(), eventCount: 0,
                 status: "playing", totals: nil, game: "omok", updatedAt: Date(),
                 clock: try JSONDecoder().decode(MatchClock.self, from: MatchClockFixture.json))
    }
    private func wait(_ predicate: () -> Bool) async {
        let until = ContinuousClock.now + .seconds(2)
        while !predicate(), ContinuousClock.now < until { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(predicate())
    }

    @Test func 수가_늘지_않아도_시계를_전하고_옛_행과_중복은_거른다() async throws {
        ClockHTTP.state.reset(Data("{}".utf8))
        let t = transport()
        var received: [ClockUpdate] = []
        let task = Task { for await c in t.clock { received.append(c) } }; defer { task.cancel() }
        var r = try row(); t.receive(r)
        await wait { received.count == 1 }
        let old = r
        r.clock?.present[1] = false; r.updatedAt = r.updatedAt?.addingTimeInterval(1)
        t.receive(r); await wait { received.count == 2 }
        t.receive(r); t.receive(old)
        try await Task.sleep(for: .milliseconds(30))
        #expect(received.count == 2)
        r.status = "finished"; r.winnerSeat = 1; r.endReason = "timeout"
        r.clock?.end = .init(reason: .timeout, winner: 1); r.updatedAt = r.updatedAt?.addingTimeInterval(1)
        t.receive(r); await wait { received.count == 3 }
        t.receive(old)
        #expect(received.last?.serverEnd == .init(reason: .timeout, winnerSeat: 1))
        var restored = t.clock.makeAsyncIterator()
        #expect(await restored.next()?.serverEnd?.reason == .timeout)
    }

    @Test func 접속과_판정_RPC는_서버_시각과_왕복_표본을_전한다() async throws {
        let c = try MatchClockFixture.object()
        let body: [String: JSONValue] = ["clock": .object(c), "now": .string(ClockDate.string(Date())), "status": .string("playing"),
                                        "winnerSeat": .null, "eventCount": .number(0), "revision": .string(ClockDate.string(Date()))]
        ClockHTTP.state.reset(try JSONEncoder().encode(body))
        let t = transport()
        var received: [ClockUpdate] = []
        let task = Task { for await c in t.clock { received.append(c) } }; defer { task.cancel() }
        await t.reportPresence(false); await t.tick()
        await wait { !received.isEmpty }
        #expect(received.last?.serverNow != nil && received.last?.sentAt != nil && received.last?.receivedAt != nil)
        #expect(received.last?.sentInstant != nil && received.last?.receivedInstant != nil)
        #expect(ClockHTTP.state.all.map { $0.url!.lastPathComponent }.prefix(2) == ["match_presence", "match_tick"])
    }

    @Test func 서버_종료가_망_재시도_사이에_오면_더_보내지_않는다() async throws {
        ClockHTTP.state.reset(Data("{}".utf8))
        let t = transport()
        let sending = Task {
            do {
                try await t.publish(.init(log: Data("{}".utf8), eventCount: 1, hints: [], turnSeat: 1, winnerSeat: nil, finished: false))
                Issue.record("끝난 판의 전송이 성공했다")
            } catch { #expect((error as? URLError)?.code == .cancelled) }
        }
        await wait { ClockHTTP.state.all.contains { $0.httpMethod == "PATCH" } }
        var r = try row(); r.status = "finished"; r.winnerSeat = 1; r.endReason = "timeout"
        r.clock?.end = .init(reason: .timeout, winner: 1)
        t.receive(r)
        await sending.value
        try await Task.sleep(for: .milliseconds(50))
        #expect(ClockHTTP.state.all.filter { $0.httpMethod == "PATCH" }.count == 1)
    }

    @Test func 요트_총점은_수와_함께_올리고_없으면_열을_건드리지_않는다() async throws {
        for totals in [[12, 7], nil] as [[Int]?] {
            ClockHTTP.state.reset(Data("{}".utf8))
            let t = transport()
            let sending = Task {
                try? await t.publish(.init(log: Data("{}".utf8), eventCount: 1, hints: [], turnSeat: 1, winnerSeat: nil,
                                           finished: false, totals: totals))
            }
            await wait { ClockHTTP.state.all.contains { $0.httpMethod == "PATCH" } }
            let patch = try #require(ClockHTTP.state.all.first { $0.httpMethod == "PATCH" })
            let data = try #require(Self.body(of: patch))
            let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(body["totals"] as? [Int] == totals)
            #expect(body.keys.contains("totals") == (totals != nil))
            var r = try row(); r.status = "finished"; r.winnerSeat = 1; r.endReason = "timeout"
            r.clock?.end = .init(reason: .timeout, winner: 1)
            t.receive(r)
            await sending.value
        }
    }

    @Test func 관전_전송은_접속_소식과_시계를_부르지_않는다() async throws {
        ClockHTTP.state.reset(Data("{}".utf8))
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [ClockHTTP.self]
        let client = SupabaseClient(supabaseURL: URL(string: "https://clock.test")!, supabaseKey: "test",
                                    options: .init(global: .init(session: URLSession(configuration: config))))
        let t = SupabaseTurnTransport(client: client, matchID: UUID(), realtimeEnabled: false, spectating: true)
        await t.reportPresence(true)
        await t.tick()
        try await t.publish(TurnPayload(log: try MoveLog<Omok>(opening: .init(firstSeat: 0, seed: 1)).encoded(), eventCount: 1,
                                        hints: [], turnSeat: 1, winnerSeat: nil, finished: false))
        await t.sendLive(LiveFrame(eventCount: 1, state: nil))
        await t.sendReaction(Reaction(emoji: "👏", eventCount: 1))
        #expect(ClockHTTP.state.all.isEmpty, "\(ClockHTTP.state.all.map { $0.url?.path ?? "" })")
    }

    private static func body(of request: URLRequest) -> Data? {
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
