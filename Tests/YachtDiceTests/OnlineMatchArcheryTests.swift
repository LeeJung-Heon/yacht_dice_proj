import Testing
import Foundation
import GameCore
import GameBots
@testable import YachtDice

@Suite("OnlineMatch - 활쏘기")
@MainActor
struct OnlineMatchArcheryTests {
    private func log() -> MoveLog<Archery> {
        var log = MoveLog<Archery>()
        log.append(.start(seed: 7, firstSeat: 0))
        return log
    }

    @Test("조준 여부만 상대에게 전하고 손을 놓거나 취소하면 거둔다")
    func liveAiming() async throws {
        let (ta, tb) = InMemoryTurnTransport.pair()
        let a = OnlineMatch(game: Archery.self, mode: .online(matchID: "live"),
            participants: [.human(name: "A"), .remote(playerID: "b", name: "B")], log: log(), transport: ta)
        let b = OnlineMatch(game: Archery.self, mode: .online(matchID: "live"),
            participants: [.remote(playerID: "a", name: "A"), .human(name: "B")], log: log(), transport: tb)
        a.startListening(); b.startListening()
        defer { a.stop(); b.stop() }
        for cancel in [false, true] {
            var aim = ArcheryAimSession(round: 2, markerShownThisShot: false)
            #expect(aim.live == nil)
            aim.begin(at: .zero, time: 0)
            aim.drag(to: .init(x: 0, y: 118), time: 0.2)
            a.publishLive(aim.live)
            let deadline = ContinuousClock.now + .seconds(2)
            while b.remoteLive == nil, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(5))
            }
            #expect(b.remoteLive(as: ArcheryAimSession.Live.self)?.aiming == true)
            let data = try #require(b.remoteLive)
            let payload = try #require(JSONSerialization.jsonObject(with: data) as? [String: Bool])
            #expect(payload == ["aiming": true], "예상점과 실제 조준 좌표는 전송하지 않는다")
            if cancel { aim.cancel() } else { _ = aim.end(time: 0.8) }
            #expect(aim.live == nil)
            a.publishLive(aim.live)
            let clearDeadline = ContinuousClock.now + .seconds(2)
            while b.remoteLive != nil, ContinuousClock.now < clearDeadline {
                try await Task.sleep(for: .milliseconds(5))
            }
            #expect(b.remoteLive == nil)
        }
    }

    @Test("두 온라인 세션이 같은 바람과 탄착을 재생해 한 판의 승자까지 일치한다")
    func replay() async throws {
        let (ta, tb) = InMemoryTurnTransport.pair()
        let a = OnlineMatch(game: Archery.self, mode: .online(matchID: "a"),
                            participants: [.human(name: "A"), .remote(playerID: "b", name: "B")], log: log(), transport: ta)
        let b = OnlineMatch(game: Archery.self, mode: .online(matchID: "a"),
                            participants: [.remote(playerID: "a", name: "A"), .human(name: "B")], log: log(), transport: tb)
        a.startListening(); b.startListening()
        defer { a.stop(); b.stop() }
        var random = SplitMix(seed: 99)
        var replayed = 0
        a.onRemoteMove = { _, _ in replayed += 1 }
        b.onRemoteMove = { _, _ in replayed += 1 }
        for _ in 0..<80 where a.outcome == nil {
            let current = a.isLocalTurn ? a : b
            let other = current === a ? b : a
            let move = ArcheryBot.move(for: current.state, level: current === a ? .hard : .easy, using: &random)
            let played = await current.play(move)
            #expect(played)
            await other.waitForIncoming()
            #expect(a.state == b.state)
            #expect(a.state.lastResult?.impact == b.state.lastResult?.impact)
        }
        #expect(a.outcome != nil && a.outcome == b.outcome)
        #expect(replayed >= 18)
        #expect(try MoveLog<Archery>.decoded(from: a.encodedLog()) == MoveLog<Archery>.decoded(from: b.encodedLog()))
        #expect(ta.lastPayload?.finished == true || tb.lastPayload?.finished == true)
    }

    @Test("사람의 연출을 마치면 컴퓨터가 응수하고 첫 발 안내 상태가 보존된다")
    func computer() async throws {
        let match = OnlineMatch(game: Archery.self, mode: .versusBot(.easy),
            participants: [.human(name: "나"), .bot(.easy)], log: log(), transport: nil,
            computer: .init(seat: 1, thinking: 0...0, choose: { state in
                var random = SplitMix(seed: 1)
                return ArcheryBot.move(for: state, level: .easy, using: &random)
            }))
        defer { match.stop() }
        match.presentsLocalMoves = true
        var saved: Data?
        match.onLogChanged = { saved = $0 }
        let played = await match.play(.shoot(.init(yaw: 0, pitch: 360, power: 600, holdMillis: 1000)))
        #expect(played)
        try await Task.sleep(for: .milliseconds(100))
        #expect(match.state.turnIndex == 1)
        match.didFinishPresenting()
        let deadline = ContinuousClock.now + .seconds(3)
        while match.state.turnIndex < 2, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(match.state.turnIndex == 2 && match.isLocalTurn)
        let restored = try MoveLog<Archery>.decoded(from: #require(saved))
        #expect(restored.state.round == 1)
        #expect(restored.state.totals == match.state.totals)
        #expect(restored.state.shotsTaken(by: 0) == 1)
        #expect(restored.state.shotsTaken(by: 1) == 1)
    }
}
