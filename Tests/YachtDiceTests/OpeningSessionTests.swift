import Foundation
import GameCore
import Testing
@testable import YachtDice

@Suite("가위바위보 진행")
@MainActor
struct OpeningSessionTests {
    private var timing: OpeningTiming {
        OpeningTiming(pick: .milliseconds(40), choose: .milliseconds(40), reveal: .milliseconds(15),
                      tie: .milliseconds(15), computerThinking: 0...0, timeoutsEnabled: false)
    }
    private func wait(_ predicate: () -> Bool) async {
        let end = ContinuousClock.now + .seconds(2)
        while !predicate(), ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(2)) }
        #expect(predicate())
    }

    @Test func 넘겨주기와_나중에_선택은_한번만_정한다() async {
        let s = OpeningSession(seatNames: ["민준", "서연"], mode: .passAndPlay, timing: timing)
        var decided: [Opening] = []
        s.onDecided = { decided.append($0) }
        s.start(); s.pick(.rock)
        #expect(s.phase == .handoff(nextSeat: 1) && s.pickingSeat == nil && s.countdown == nil)
        s.pick(.paper)
        #expect(s.thrown == [true, false])
        s.acknowledgeHandoff(); s.pick(.scissors)
        #expect(s.phase == .revealed(round: 1, hands: [.rock, .scissors], winner: 0))
        await wait { s.phase == .choosing(winner: 0) }
        #expect(s.choosingHere)
        s.choose(first: false); s.choose(first: true); s.start()
        #expect(decided.count == 1 && decided.first?.firstSeat == 1)
        s.stop()
    }

    @Test func 비기면_모든_손을_지우고_다음_판을_연다() async {
        let s = OpeningSession(seatNames: ["A", "B"], mode: .passAndPlay, timing: timing)
        s.start(); s.pick(.paper); s.acknowledgeHandoff(); s.pick(.paper)
        await wait { s.phase == .picking(round: 2) }
        #expect(s.thrown == [false, false] && s.pickingSeat == 0)
        s.stop()
    }

    @Test func 손_시간은_넘겨준_뒤에만_돌고_자동으로_낸다() async {
        var t = timing; t.timeoutsEnabled = true
        let s = OpeningSession(seatNames: ["A", "B"], mode: .passAndPlay, timing: t)
        s.start()
        #expect(s.countdown?.total == t.pick)
        await wait { s.phase == .handoff(nextSeat: 1) }
        try? await Task.sleep(for: .milliseconds(60))
        #expect(s.thrown == [true, false] && s.countdown == nil)
        s.acknowledgeHandoff()
        await wait { if case .revealed = s.phase { true } else { false } }
        #expect(s.thrown == [true, true])
        s.stop()
    }

    @Test func 고르기_시간이_지나면_이긴_사람이_먼저다() async {
        var t = timing; t.timeoutsEnabled = true
        let s = OpeningSession(seatNames: ["A", "B"], mode: .passAndPlay, timing: t)
        s.start(); s.pick(.rock); s.acknowledgeHandoff(); s.pick(.scissors)
        await wait { if case .decided = s.phase { true } else { false } }
        if case .decided(let opening) = s.phase { #expect(opening.firstSeat == 0) }
        s.stop()
    }

    @Test func 컴퓨터가_지면_사람이_고른다() async {
        let s = OpeningSession(seatNames: ["나", "컴퓨터"], mode: .computer(seat: 1, forcedHand: .scissors, forcedChoice: nil), timing: timing)
        s.start(); s.pick(.rock)
        #expect(s.pickingSeat == nil)
        await wait { s.phase == .choosing(winner: 0) }
        #expect(s.choosingHere)
        s.stop()
    }

    @Test func 컴퓨터가_이기고_나중을_고르면_사람이_먼저다() async {
        let s = OpeningSession(seatNames: ["나", "컴퓨터"], mode: .computer(seat: 1, forcedHand: .paper, forcedChoice: false), timing: timing)
        s.start(); s.pick(.rock)
        await wait { if case .decided = s.phase { true } else { false } }
        if case .decided(let opening) = s.phase { #expect(opening.firstSeat == 0) }
        s.stop()
    }

    @Test func 중단하면_컴퓨터와_시계가_멈춘다() async {
        var t = timing; t.timeoutsEnabled = true; t.computerThinking = 0.04...0.04
        let s = OpeningSession(seatNames: ["나", "컴퓨터"], mode: .computer(seat: 1, forcedHand: .paper, forcedChoice: true), timing: t)
        s.start(); s.pick(.rock); s.stop()
        let phase = s.phase
        try? await Task.sleep(for: .milliseconds(100))
        #expect(s.phase == phase && s.thrown == [true, false] && s.countdown == nil)
        let local = OpeningSession(seatNames: ["A", "B"], mode: .passAndPlay, timing: t)
        local.start(); local.stop()
        try? await Task.sleep(for: .milliseconds(60))
        #expect(local.thrown == [false, false])
    }

    @Test func 실행_인자로_시험용_시간을_정한다() {
        let t = OpeningTiming.fromLaunchArguments(["-instantComputer", "-openingNoTimeout"])
        #expect(t.computerThinking == 0...0 && !t.timeoutsEnabled)
        #expect(OpeningTiming.standard.pick == .seconds(5) && OpeningTiming.standard.choose == .seconds(5))
    }
}
