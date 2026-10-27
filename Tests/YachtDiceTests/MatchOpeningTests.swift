import Foundation
import GameCore
import YachtCore
import DiceTrajectory
import Testing
@testable import YachtDice

@Suite("판의 여는 수")
@MainActor
struct MatchOpeningTests {
    private var timing: OpeningTiming {
        OpeningTiming(reveal: .milliseconds(10), tie: .milliseconds(10), computerThinking: 0...0, timeoutsEnabled: false)
    }
    private func wait(_ predicate: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(2)
        while !predicate(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(predicate())
    }
    private func omok(_ log: MoveLog<Omok> = .awaitingOpening(), first: Bool = false) -> OnlineMatch<Omok> {
        OnlineMatch(game: Omok.self, mode: .versusBot(.easy), participants: [.human(name: "나"), .bot(.easy)],
                    log: log, transport: nil, computer: .init(seat: 1, thinking: 0...0, choose: { _ in .init(x: 9, y: 9) }),
                    openingTiming: timing, forcedHand: .paper, forcedChoice: first)
    }

    @Test func 선공_전에는_사람도_컴퓨터도_두지_않는다() async {
        let m = omok(); defer { m.stop() }
        m.startComputer()
        #expect(!m.isLocalTurn && m.currentSeat == nil && m.opening != nil)
        let accepted = await m.play(.init(x: 0, y: 0))
        try? await Task.sleep(for: .seconds(2))
        #expect(!accepted && m.log.moves.isEmpty && !m.isComputerThinking)
    }

    @Test(arguments: [false, true]) func 컴퓨터가_고른_선공이_실제로_둔다(first: Bool) async throws {
        let m = omok(first: first); defer { m.stop() }
        m.startComputer()
        var saved = 0
        m.onLogChanged = { _ in saved += 1 }
        let opening = try #require(m.opening)
        opening.pick(.rock)
        await wait { m.opening == nil && (!first || m.log.moves.count == 1) }
        #expect(m.log.opening?.firstSeat == (first ? 1 : 0))
        #expect(m.currentSeat == 0 && m.isLocalTurn && saved >= 1)
        #expect(m.log.moves.count == (first ? 1 : 0))
    }

    @Test func 알까기_좌석_1이_먼저_배치한다() async throws {
        let m = OnlineMatch(game: Alkkagi.self, mode: .passAndPlay(names: ["A", "B"]),
                            participants: [.human(name: "A"), .human(name: "B")], log: .awaitingOpening(),
                            transport: nil, openingTiming: timing)
        defer { m.stop() }
        m.startComputer()
        let s = try #require(m.opening)
        s.pick(.rock); s.acknowledgeHandoff(); s.pick(.scissors)
        await wait { s.choosingHere }; s.choose(first: false)
        #expect(m.currentSeat == 1 && m.state.startingSeat == 1)
        #expect(await m.play(.setup(Alkkagi.defaultPlacement(seat: 1))))
        #expect(m.state.placed == [false, true])
    }

    @Test func 결정_전_복원은_다시_내고_결정_후_복원은_건너뛴다() async throws {
        let a = omok(); a.startComputer(); a.opening?.pick(.rock)
        let waiting = try MoveLog<Omok>.decoded(from: a.log.encoded())
        a.stop()
        let b = omok(waiting); b.startComputer()
        #expect(b.opening?.thrown == [false, false]); b.stop()
        let c = omok(.init(opening: .init(firstSeat: 1, seed: 7)))
        #expect(c.opening == nil && c.currentSeat == 1); c.stop()
        let old = try MoveLog<Omok>.decoded(from: Data(#"{"rulesVersion":2,"moves":[]}"#.utf8))
        let legacy = omok(old)
        #expect(legacy.opening == nil && legacy.currentSeat == 0); legacy.stop()
    }

    @Test func 요트_새_2인_기록은_여는_수를_기다리고_이전_3인은_바로_연다() throws {
        let record = MatchRecord(mode: .passAndPlay(names: ["A", "B"]))
        #expect(record.log.needsOpening)
        let stage = DiceStage(library: try TrajectoryLibrary.bundled())
        let s = GameSession(driver: LocalDriver(), stage: stage, record: record, openingTiming: timing)
        #expect(s.opening != nil && s.currentSeat == nil && !s.isLocalTurn); s.stop()
        let old = try MatchLog.decoded(from: Data(#"{"formatVersion":1,"playerCount":3,"events":[]}"#.utf8))
        let mode = GameMode.passAndPlay(names: ["A", "B", "C"])
        let legacy = GameSession(driver: LocalDriver(), stage: stage,
                                record: MatchRecord(mode: mode, participants: mode.participants, log: old))
        #expect(legacy.opening == nil && legacy.currentSeat == 0 && legacy.isLocalTurn); legacy.stop()
    }

    @Test func 요트_선공_저장과_새_게임() async throws {
        let mode = GameMode.passAndPlay(names: ["A", "B"])
        let s = GameSession(driver: LocalDriver(), stage: DiceStage(library: try TrajectoryLibrary.bundled()),
                            record: MatchRecord(mode: mode), openingTiming: timing)
        s.reduceMotion = true; s.resumeTurnOwner()
        defer { s.stop() }
        let opening = try #require(s.opening)
        opening.pick(.rock); opening.acknowledgeHandoff(); opening.pick(.scissors)
        await wait { opening.choosingHere }; opening.choose(first: false)
        #expect(s.currentSeat == 1 && s.record.log.firstPlayer == 1 && !s.pendingHandoff)
        for _ in 0..<24 {
            s.acknowledgeHandoff()
            await s.send(.roll)
            await s.send(.commit(s.visibleState.scorecards[s.visibleState.currentPlayer].openCategories[0]))
        }
        #expect(s.visibleState.phase == .finished)
        s.startNewGame()
        #expect(s.opening != nil && s.record.log.needsOpening && s.currentSeat == nil)
    }
}
