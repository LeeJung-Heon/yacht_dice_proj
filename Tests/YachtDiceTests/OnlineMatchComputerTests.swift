import Testing
import Foundation
import GameCore
@testable import YachtDice

@Suite("OnlineMatch - 컴퓨터 대전")
@MainActor
struct OnlineMatchComputerTests {
    /// 비어 있는 첫 교차점에 두는 컴퓨터. 판 위 (0,0)부터 오른쪽으로 채운다.
    private static let firstEmpty: @Sendable (Omok.State) -> Omok.Move = { state in
        let index = state.cells.firstIndex(of: 0)!
        return Omok.Move(x: index % Omok.size, y: index / Omok.size)
    }

    private func makeMatch(log: MoveLog<Omok> = MoveLog<Omok>(), thinking: ClosedRange<Double> = 0...0) -> OnlineMatch<Omok> {
        OnlineMatch(game: Omok.self, mode: .versusBot(.easy), participants: [.human(name: "나"), .bot(.easy)], log: log,
                    transport: nil, computer: .init(seat: 1, thinking: thinking, choose: Self.firstEmpty))
    }

    private func waitUntil(_ timeout: Duration = .seconds(2), _ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + timeout
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test("사람이 두면 컴퓨터가 응수하고 차례가 돌아온다")
    func 응수() async {
        let match = makeMatch()
        match.startComputer()
        #expect(match.localSeat == 0 && match.isLocalTurn)
        await match.play(Omok.Move(x: 9, y: 9))
        await waitUntil { match.log.moves.count == 2 }
        #expect(match.log.moves.count == 2 && match.isLocalTurn)
        #expect(match.lastRemoteMove?.seat == 1 && match.lastRemoteMove?.move == Omok.Move(x: 0, y: 0))
    }

    @Test("컴퓨터 차례에는 사람의 수를 받지 않는다")
    func 입력_잠금() async {
        let match = makeMatch(thinking: 0.3...0.3)
        await match.play(Omok.Move(x: 9, y: 9))
        #expect(match.isComputerThinking && !match.isLocalTurn)
        #expect(await match.play(Omok.Move(x: 0, y: 5)) == false)
        await waitUntil { match.log.moves.count == 2 }
        #expect(!match.isComputerThinking && match.state.stone(x: 0, y: 5) == 0)
    }

    @Test("컴퓨터 차례에서 시작한 판은 startComputer로 바로 둔다")
    func 복원() async {
        var log = MoveLog<Omok>()
        _ = log.append(Omok.Move(x: 9, y: 9))
        let match = makeMatch(log: log)
        #expect(!match.isLocalTurn)
        match.startComputer()
        await waitUntil { match.log.moves.count == 2 }
        #expect(match.log.moves.count == 2 && match.isLocalTurn)
    }

    @Test("연출을 알리는 화면이면 알림을 기다렸다가 생각한다")
    func 연출_기다림() async throws {
        let match = makeMatch()
        match.presentsLocalMoves = true
        await match.play(Omok.Move(x: 9, y: 9))
        try await Task.sleep(for: .milliseconds(200))
        #expect(match.log.moves.count == 1, "사람의 연출이 끝나기 전에 두었다")
        match.didFinishPresenting()
        await waitUntil { match.log.moves.count == 2 }
        #expect(match.log.moves.count == 2)
    }

    @Test("연출 알림이 오지 않아도 정해진 시간 뒤에는 생각한다")
    func 안전_시간() async {
        let match = makeMatch()
        match.presentsLocalMoves = true
        match.presentationTimeout = .milliseconds(300)
        await match.play(Omok.Move(x: 9, y: 9))
        await waitUntil(.seconds(1)) { match.log.moves.count == 2 }
        #expect(match.log.moves.count == 2, "연출 알림이 없자 컴퓨터가 멈췄다")
    }

    @Test("stop() 뒤에는 생각 중이던 컴퓨터가 두지 않는다")
    func 접기() async throws {
        let match = makeMatch(thinking: 0.3...0.3)
        await match.play(Omok.Move(x: 9, y: 9))
        match.stop()
        try await Task.sleep(for: .milliseconds(600))
        #expect(match.log.moves.count == 1 && !match.isComputerThinking)
    }

    @Test("컴퓨터의 수를 그리는 중에 접히면 그 수를 넣지도 저장하지도 않는다")
    func 그리는_중_접기() async throws {
        let match = makeMatch()
        var saves = 0
        match.onLogChanged = { _ in saves += 1 }
        var drawing = false
        match.onRemoteMove = { _, _ in
            drawing = true
            try? await Task.sleep(for: .seconds(1))
        }
        await match.play(Omok.Move(x: 9, y: 9))
        await waitUntil { drawing }
        let savesBefore = saves
        match.stop()
        try await Task.sleep(for: .milliseconds(300))
        #expect(match.log.moves.count == 1, "접힌 뒤에 컴퓨터의 수가 들어갔다")
        #expect(saves == savesBefore && !match.isLocalTurn)
    }

    @Test("연출을 기다리는 동안은 생각 중이라고 하지 않는다")
    func 연출_중_표시() async throws {
        let match = makeMatch(thinking: 0.3...0.3)
        match.presentsLocalMoves = true
        await match.play(Omok.Move(x: 9, y: 9))
        try await Task.sleep(for: .milliseconds(100))
        #expect(!match.isComputerThinking, "사람의 연출 중에 생각 중이 떴다")
        match.didFinishPresenting()
        await waitUntil { match.isComputerThinking }
        #expect(match.isComputerThinking)
    }

    @Test("판에 따라 더 쉬었다가 둔다")
    func 쉬기() async throws {
        let match = OnlineMatch(game: Omok.self, mode: .versusBot(.easy), participants: [.human(name: "나"), .bot(.easy)],
                                log: MoveLog<Omok>(), transport: nil,
                                computer: .init(seat: 1, thinking: 0...0, pause: { _ in 0.4 }, choose: Self.firstEmpty))
        await match.play(Omok.Move(x: 9, y: 9))
        try await Task.sleep(for: .milliseconds(200))
        #expect(match.log.moves.count == 1, "쉬지 않고 두었다")
        await waitUntil { match.log.moves.count == 2 }
        #expect(match.log.moves.count == 2)
    }

    @Test("컴퓨터의 수도 저장된다")
    func 저장() async throws {
        let match = makeMatch()
        var saved: Data?
        match.onLogChanged = { saved = $0 }
        await match.play(Omok.Move(x: 9, y: 9))
        await waitUntil { match.log.moves.count == 2 }
        #expect(try MoveLog<Omok>.decoded(from: try #require(saved)).moves.count == 2)
    }

    @Test("끝나면 컴퓨터가 더 두지 않는다")
    func 끝() async throws {
        let match = makeMatch()
        for x in 5...9 {
            await match.play(Omok.Move(x: x, y: 9))
            if x < 9 { await waitUntil { match.log.moves.count == (x - 4) * 2 } }
        }
        #expect(match.outcome == .win(seat: 0))
        try await Task.sleep(for: .milliseconds(300))
        #expect(match.log.moves.count == 9 && !match.isComputerThinking)
    }

    @Test("로컬 2인과 온라인은 컴퓨터가 없다")
    func 컴퓨터_없음() async {
        let local = OnlineMatch(game: Omok.self, mode: .passAndPlay(names: ["A", "B"]), participants: [.human(name: "A"), .human(name: "B")],
                                log: MoveLog<Omok>(), transport: nil)
        await local.play(Omok.Move(x: 9, y: 9))
        #expect(local.localSeat == 1 && !local.isComputerThinking)
    }
}
