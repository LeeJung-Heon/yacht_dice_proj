import Testing
import Foundation
@testable import YachtCore

/// 3–4인 온라인 판: 서버가 정한 차례 방향과 빠진 좌석을 따른다.
@Suite("여럿이 두는 판")
struct GroupPlayTests {
    /// 한 사람의 한 차례: 굴리고 첫 빈 칸에 기록하고 넘긴다.
    private func turn(_ state: GameState) -> [Event] {
        let roll = Array(repeating: 1, count: state.rollableIndices.count)
        var next = state.applying(.rolled(roll))
        let category = ScoreCategory.allCases.first { !next.scorecards[next.currentPlayer].isFilled($0) }!
        let points = category.score(next.dice)
        next = next.applying(.committed(category, points))
        return [.rolled(roll), .committed(category, points), .turnAdvanced]
    }

    private func log(players: Int, first: Int, direction: Int?, drops: [MatchLog.Drop] = [], events: [Event] = []) throws -> MatchLog {
        var json: [String: Any] = ["formatVersion": 1, "rulesVersion": 2, "playerCount": players, "events": []]
        var opening: [String: Any] = ["firstSeat": first, "seed": 5]
        if let direction { opening["direction"] = direction }
        json["opening"] = opening
        var base = try JSONDecoder().decode(MatchLog.self, from: JSONSerialization.data(withJSONObject: json))
        for event in events { base.append(event) }
        guard !drops.isEmpty else { return base }
        // 빠짐은 서버가 쓰는 키라 사건을 넣은 뒤의 JSON에 더해 다시 읽는다.
        var full = try #require(JSONSerialization.jsonObject(with: base.encoded()) as? [String: Any])
        full["drops"] = drops.map { ["seat": $0.seat, "at": $0.at] }
        return try MatchLog.decoded(from: JSONSerialization.data(withJSONObject: full))
    }

    @Test func 반시계_방향이면_좌석이_거꾸로_돈다() throws {
        var state = try log(players: 4, first: 1, direction: -1).state
        var order: [Int] = []
        for _ in 0..<4 {
            order.append(state.currentPlayer)
            for event in turn(state) { state = state.applying(event) }
        }
        #expect(order == [1, 0, 3, 2])
        #expect(state.currentPlayer == 1 && state.turnIndex == 2)
    }

    @Test func 빠진_좌석은_그_사건부터_건너뛴다() throws {
        // 좌석 0부터 시계 방향, 첫 바퀴의 0·1이 둔 뒤(사건 6개) 좌석 2가 빠진다.
        var events: [Event] = []
        var state = try log(players: 4, first: 0, direction: 1).state
        for _ in 0..<2 { let t = turn(state); events += t; for e in t { state = state.applying(e) } }
        let dropped = try log(players: 4, first: 0, direction: 1, drops: [.init(seat: 2, at: events.count)], events: events)
        #expect(dropped.state.currentPlayer == 3, "빠진 좌석 2의 차례가 넘어가지 않았다")
        var s = dropped.state
        var order: [Int] = []
        for _ in 0..<3 { order.append(s.currentPlayer); for e in turn(s) { s = s.applying(e) } }
        #expect(order == [3, 0, 1])
        #expect(s.currentPlayer == 3 && s.turnIndex == 2, "빠진 2를 건너뛰고 한 바퀴가 0에서 오른다")
    }

    @Test func 빠진_사람이_있어도_남은_점수판이_차면_끝난다() throws {
        var state = try log(players: 3, first: 0, direction: 1, drops: [.init(seat: 1, at: 0)]).state
        outer: while true {
            for event in turn(state) {
                if event == .turnAdvanced, state.isAllScored { break outer }
                state = state.applying(event)
            }
        }
        #expect(!state.scorecards[1].isComplete, "빠진 좌석은 점수판이 비어 있어도 끝을 막지 않는다")
        #expect(state.canApply(.gameEnded))
        #expect(state.applying(.gameEnded).phase == .finished)
        #expect(state.standings[1] == 3, "빠진 사람은 꼴찌다: \(state.standings)")
    }

    @Test func 마지막_바퀴의_마지막_좌석이_빠지면_판이_끝난다() throws {
        // 좌석 0부터 시계 방향으로 열두 바퀴를 두고, 마지막 바퀴에서 0·1이 둔 뒤 마지막 차례인 2가 빠진다.
        var events: [Event] = []
        var state = try log(players: 3, first: 0, direction: 1).state
        while !(state.currentPlayer == 2 && state.scorecards[2].openCategories.count == 1) {
            let t = turn(state); events += t; for e in t { state = state.applying(e) }
        }
        #expect(state.scorecards[0].isComplete && state.scorecards[1].isComplete && !state.scorecards[2].isComplete)
        let dropped = try log(players: 3, first: 0, direction: 1, drops: [.init(seat: 2, at: events.count)], events: events)
        #expect(dropped.state.phase == .finished, "남은 사람의 점수판이 다 찼는데 판이 끝나지 않았다")
        #expect(dropped.isFinished)
        #expect(dropped.state.standings[2] == 3, "빠진 사람은 꼴찌다: \(dropped.state.standings)")
        #expect(!dropped.state.canApply(.rolled([1, 1, 1, 1, 1])), "끝난 판에 더 둘 수 없다")
        // 같은 일을 보이는 상태에서 차례대로 빼도 끝난다(앱이 재생 중에 받는 길).
        #expect(state.dropping(2).phase == .finished)
        let roundTrip = try MatchLog.decoded(from: dropped.encoded())
        #expect(roundTrip.isFinished)
    }

    @Test func 선공이_빠지면_한_바퀴의_끝이_다음_남은_좌석으로_옮겨진다() throws {
        let log = try log(players: 3, first: 0, direction: 1, drops: [.init(seat: 0, at: 0)])
        var state = log.state
        #expect(state.currentPlayer == 1)
        for _ in 0..<2 { for e in turn(state) { state = state.applying(e) } }
        #expect(state.currentPlayer == 1 && state.turnIndex == 2)
    }

    @Test func 순위는_점수_순이고_동점은_같으며_빠진_사람은_늦게_빠질수록_위다() throws {
        let log = try log(players: 4, first: 0, direction: 1, drops: [.init(seat: 3, at: 0), .init(seat: 2, at: 0)])
        let state = log.state
        // 아직 아무도 점수가 없어 남은 둘은 동점 1등, 늦게 빠진 2가 3등, 먼저 빠진 3이 4등이다.
        #expect(state.standings == [1, 1, 3, 4])
    }

    @Test func 두_좌석_로그는_예전과_같은_바이트로_인코드된다() throws {
        var old = MatchLog.awaitingOpening(playerCount: 2)
        let opened = old.open(.init(firstSeat: 1, seed: 7))
        #expect(opened)
        old.append(.rolled([1, 2, 3, 4, 5]))
        let text = try #require(String(data: old.encoded(), encoding: .utf8))
        #expect(!text.contains("direction") && !text.contains("drops"), "\(text)")
        #expect(text == #"{"events":[{"rolled":{"_0":[1,2,3,4,5]}}],"formatVersion":1,"opening":{"firstSeat":1,"seed":7},"playerCount":2,"rulesVersion":2}"#)
    }

    @Test func 서버가_쓴_방향과_빠짐은_받은_그대로_다시_쓴다() throws {
        let data = Data(#"{"drops":[{"at":0,"seat":2}],"events":[],"formatVersion":1,"opening":{"direction":1,"firstSeat":0,"seed":5},"playerCount":3,"rulesVersion":2}"#.utf8)
        let log = try MatchLog.decoded(from: data)
        #expect(try log.encoded() == data)
        #expect(log.opening?.turnDirection == 1 && log.drops == [.init(seat: 2, at: 0)])
    }

    @Test func 앱은_서버가_쓴_빠짐을_뒤에_이어서만_받는다() throws {
        var events: [Event] = []
        var state = try log(players: 3, first: 0, direction: 1).state
        let t = turn(state); events += t; for e in t { state = state.applying(e) }
        var mine = try log(players: 3, first: 0, direction: 1, events: events)
        let before = try mine.encoded()
        let empty = mine.adoptDrops([])
        let after = try mine.encoded()
        #expect(empty && after == before, "빠짐이 없으면 키가 생기지 않는다")
        let first = mine.adoptDrops([.init(seat: 1, at: 3)])
        #expect(first && mine.drops == [.init(seat: 1, at: 3)] && mine.state.currentPlayer == 2)
        let changed = mine.adoptDrops([.init(seat: 2, at: 3)])
        #expect(!changed, "아는 빠짐을 바꾸는 목록은 받지 않는다")
        let future = mine.adoptDrops([.init(seat: 1, at: 3), .init(seat: 2, at: 9)])
        #expect(!future, "아직 없는 사건의 빠짐은 받지 않는다")
        let second = mine.adoptDrops([.init(seat: 1, at: 3), .init(seat: 0, at: 3)])
        #expect(second)
        let roundTrip = try MatchLog.decoded(from: mine.encoded())
        #expect(roundTrip == mine)
    }

    @Test func 잘못된_빠짐과_방향은_거부한다() throws {
        for bad in [#"{"seat":5,"at":0}"#, #"{"seat":1,"at":9}"#] {
            let data = Data(#"{"drops":[\#(bad)],"events":[],"formatVersion":1,"opening":{"firstSeat":0,"seed":5},"playerCount":3,"rulesVersion":2}"#.utf8)
            #expect(throws: (any Error).self) { try MatchLog.decoded(from: data) }
        }
        let wrongDirection = Data(#"{"events":[],"formatVersion":1,"opening":{"direction":2,"firstSeat":0,"seed":5},"playerCount":3,"rulesVersion":2}"#.utf8)
        #expect(throws: (any Error).self) { try MatchLog.decoded(from: wrongDirection) }
    }
}
