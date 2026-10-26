import Foundation
import Testing
@testable import GameCore

@Suite("활쏘기 규칙")
struct ArcheryRulesTests {
    private let shot = Archery.Shot(yaw: 0, pitch: 500, power: 600, holdMillis: 1000)

    @Test("시작은 첫 수에 한 번이고 시작 전과 끝난 뒤에는 쏠 수 없다")
    func start() {
        let empty = Archery.initial()
        #expect(!Archery.canApply(.shoot(shot), to: empty))
        #expect(!Archery.canApply(.start(seed: 7, firstSeat: 2), to: empty))
        let state = Archery.apply(.start(seed: 7, firstSeat: 0), to: empty)
        #expect(!Archery.canApply(.start(seed: 9, firstSeat: 0), to: state))
        #expect(Archery.canApply(.shoot(shot), to: state))
        #expect(!Archery.canApply(.shoot(.init(yaw: Int.max, pitch: 0, power: 500, holdMillis: 0)), to: state))
        #expect(Archery.id == "archery")
        #expect(Archery.rulesVersion == 1)
    }

    @Test("한 발마다 교대하고 라운드마다 선공을 바꾸며 9발 합계로 승부한다", arguments: [0, 1])
    func regulation(firstSeat: Int) {
        var state = Archery.apply(.start(seed: 7, firstSeat: firstSeat), to: Archery.initial())
        var turns: [Int] = []
        for _ in 0..<18 {
            let seat = state.nextSeat
            turns.append(seat)
            state = Archery.record(impact: .init(x: seat == 0 ? 0 : 61, y: 0), shot: shot, in: state)
        }
        let expected = firstSeat == 0
            ? [0,1,0,1,0,1, 1,0,1,0,1,0, 0,1,0,1,0,1]
            : [1,0,1,0,1,0, 0,1,0,1,0,1, 1,0,1,0,1,0]
        #expect(turns == expected)
        #expect(state.totals == [90, 81])
        #expect(state.outcome == .win(seat: 0))
        #expect(state.turnIndex == 18)
        #expect(Archery.currentSeat(state) == nil)
        #expect(!Archery.canApply(.shoot(shot), to: state))
    }

    @Test("과녁 고리는 61mm 간격이며 테두리 610mm까지 득점한다")
    func rings() {
        for (radius, points) in [(0,10), (60,10), (61,9), (609,1), (610,1), (611,0)] {
            #expect(Archery.score(impact: .init(x: radius, y: 0)).points == points)
        }
        #expect(Archery.score(impact: nil).points == 0)
        #expect(Archery.score(impact: .init(x: 610, y: 1)).points == 0)
        #expect(Archery.score(impact: .init(x: Int.min, y: Int.max)).points == 0)
        #expect(Archery.distance(round: 1) == 20_000)
        #expect(Archery.distance(round: 2) == 40_000)
        #expect(Archery.distance(round: 3) == 60_000)
        #expect(Archery.distance(round: 40) == 60_000)
    }

    @Test("바람은 씨앗으로 재현되고 2R은 고정이며 3R은 턴마다 달라진다")
    func winds() {
        var strong: Set<String> = []
        var seeds: Set<String> = []
        for turn in 0..<30 {
            #expect(Archery.wind(seed: 7, round: 1, turn: turn) == .init(x: 0, z: 0))
            let weak = Archery.wind(seed: 7, round: 2, turn: turn)
            #expect(weak == Archery.wind(seed: 7, round: 2, turn: 0))
            #expect(weak.x * weak.x + weak.z * weak.z >= 1_199 * 1_199)
            #expect(weak.x * weak.x + weak.z * weak.z <= 2_000 * 2_000)
            let wind = Archery.wind(seed: 7, round: 3, turn: turn)
            #expect(wind == Archery.wind(seed: 7, round: 3, turn: turn))
            #expect(wind.x * wind.x + wind.z * wind.z <= 3_800 * 3_800)
            #expect(wind.x * wind.x + wind.z * wind.z >= 1_999 * 1_999)
            strong.insert("\(wind.x),\(wind.z)")
            let other = Archery.wind(seed: UInt32(turn), round: 2, turn: 0)
            seeds.insert("\(other.x),\(other.z)")
        }
        #expect(strong.count > 25)
        #expect(seeds.count > 25)
    }

    private func tied(firstSeat: Int = 0) -> Archery.State {
        var state = Archery.apply(.start(seed: 7, firstSeat: firstSeat), to: Archery.initial())
        for _ in 0..<18 { state = Archery.record(impact: .init(x: 0, y: 0), shot: shot, in: state) }
        return state
    }

    @Test("연장 첫 쌍은 3R 후공부터 쏘고 더 높은 점수가 이긴다", arguments: [0, 1])
    func overtimePoints(firstSeat: Int) {
        var state = tied(firstSeat: firstSeat)
        #expect(state.outcome == nil)
        #expect(state.round == 4)
        #expect(state.nextSeat == 1 - firstSeat)
        state = Archery.record(impact: .init(x: 61, y: 0), shot: shot, in: state)
        #expect(state.outcome == nil)
        state = Archery.record(impact: .init(x: 0, y: 0), shot: shot, in: state)
        #expect(state.outcome == .win(seat: firstSeat))
        #expect(state.overtime.count == 1)
    }

    @Test("동점이면 중심 거리로 가르고 둘 다 0점이거나 같은 거리는 선공을 바꿔 되풀이한다")
    func overtimeDistanceAndRepeats() {
        var state = tied()
        for pair in 0..<6 {
            #expect(state.round == 4 + pair)
            #expect(state.nextSeat == (pair.isMultiple(of: 2) ? 1 : 0))
            let a: Archery.Impact? = pair.isMultiple(of: 2) ? nil : .init(x: 30, y: 0)
            let b: Archery.Impact? = pair.isMultiple(of: 2) ? .init(x: 900, y: 0) : .init(x: 0, y: 30)
            state = Archery.record(impact: a, shot: shot, in: state)
            state = Archery.record(impact: b, shot: shot, in: state)
            #expect(state.outcome == nil)
        }
        state = Archery.record(impact: .init(x: 30, y: 1), shot: shot, in: state)
        state = Archery.record(impact: .init(x: 30, y: 0), shot: shot, in: state)
        #expect(state.outcome == .win(seat: 0))
    }

    @Test("로그를 다시 읽으면 씨앗과 점수와 차례가 같다")
    func replay() throws {
        var log = MoveLog<Archery>()
        let started = log.append(.start(seed: 19, firstSeat: 1))
        let fired = log.append(.shoot(shot))
        #expect(started && fired)
        let restored = try JSONDecoder().decode(MoveLog<Archery>.self, from: JSONEncoder().encode(log))
        #expect(restored.state == log.state)
        #expect(restored.state.turnIndex == 1)
        #expect(restored.state.nextSeat == 0)
    }
}
