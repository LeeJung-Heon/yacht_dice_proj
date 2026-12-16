import Foundation
import Testing
@testable import GameCore

@Suite("미션 상대 단계")
struct MissionRivalTests {
    @Test("보통 이상은 보통·어려움 컴퓨터와 사람, 어려움 상대는 어려움 컴퓨터와 사람이다")
    func 단계() {
        #expect(!MissionRival.easyComputer.isNormalOrAbove && !MissionRival.easyComputer.isHard)
        #expect(MissionRival.normalComputer.isNormalOrAbove && !MissionRival.normalComputer.isHard)
        #expect(MissionRival.hardComputer.isNormalOrAbove && MissionRival.hardComputer.isHard)
        #expect(MissionRival.person.isNormalOrAbove && MissionRival.person.isHard)
    }

    @Test("컴퓨터 단계 이름으로 만든다")
    func 이름() {
        #expect(MissionRival(computerLevel: "easy") == .easyComputer)
        #expect(MissionRival(computerLevel: "normal") == .normalComputer)
        #expect(MissionRival(computerLevel: "hard") == .hardComputer)
        #expect(MissionRival(computerLevel: "3") == nil)
    }

    @Test("미션 id는 게임과 단계를 점으로 잇는다")
    func 아이디() {
        #expect(MissionRules.id("omok", .easy) == "omok.easy")
        #expect(MissionRules.id("snakes", .hard) == "snakes.hard")
    }
}

@Suite("오목 미션")
struct OmokMissionTests {
    /// 좌석 0이 (0…4, 0)에 다섯을 이어 이긴 판.
    private var won: Omok.State {
        var state = Omok.initial()
        for x in 0..<5 {
            state = Omok.apply(.init(x: x, y: 0), to: state)
            if x < 4 { state = Omok.apply(.init(x: x, y: 18), to: state) }
        }
        return state
    }

    @Test("이기면 상대 단계에 따라 쉬움·보통·어려움이 풀린다")
    func 이김() {
        #expect(Omok.outcome(won) == .win(seat: 0))
        #expect(MissionJudge.omok(won, seat: 0, rivals: [.easyComputer]) == ["omok.easy"])
        #expect(MissionJudge.omok(won, seat: 0, rivals: [.normalComputer]) == ["omok.easy", "omok.medium"])
        #expect(MissionJudge.omok(won, seat: 0, rivals: [.hardComputer]) == ["omok.easy", "omok.medium", "omok.hard"])
        #expect(MissionJudge.omok(won, seat: 0, rivals: [.person]) == ["omok.easy", "omok.medium", "omok.hard"])
    }

    @Test("지거나 끝나지 않은 판은 아무것도 없다")
    func 짐() {
        #expect(MissionJudge.omok(won, seat: 1, rivals: [.person]).isEmpty)
        #expect(MissionJudge.omok(Omok.initial(), seat: 0, rivals: [.person]).isEmpty)
    }

    @Test("상대가 여럿이면 모두가 조건을 채워야 단계 조건이 붙은 미션을 준다")
    func 여러_상대() {
        #expect(MissionJudge.omok(won, seat: 0, rivals: [.person, .easyComputer]) == ["omok.easy"])
        #expect(MissionJudge.omok(won, seat: 0, rivals: [.hardComputer, .normalComputer]) == ["omok.easy", "omok.medium"])
        #expect(MissionJudge.omok(won, seat: 0, rivals: []) == ["omok.easy"])
    }
}

@Suite("컵퐁 미션")
struct CupPongMissionTests {
    private let hits = CupPongTests.winningShots
    private let miss = CupPong.Shot(dx: 1000, power: 500)

    private func judge(_ moves: [CupPong.Shot], seat: Int = 0, rival: MissionRival = .normalComputer) -> Set<String> {
        MissionJudge.cupPong(from: CupPong.initial(), moves: moves, seat: seat, rivals: [rival])
    }

    @Test("한 차례의 연속 명중 둘이면 쉬움, 넷이면 보통이다")
    func 연속() {
        #expect(judge([hits[0], miss]).isEmpty)
        #expect(judge([hits[0], hits[1], miss]) == ["cuppong.easy"])
        #expect(judge([hits[0], hits[1], hits[2], miss]) == ["cuppong.easy"])
        #expect(judge([hits[0], hits[1], hits[2], hits[3], miss]) == ["cuppong.easy", "cuppong.medium"])
    }

    @Test("빗나가면 연속이 끊긴다")
    func 끊김() {
        // 내가 하나 넣고 빗나감 → 상대 빗나감 → 내가 하나 넣고 빗나감.
        #expect(judge([hits[0], miss, miss, hits[1], miss]).isEmpty)
    }

    @Test("상대의 연속 명중은 내 것이 아니다")
    func 상대_것() {
        #expect(judge([hits[0], hits[1], hits[2], hits[3], miss], seat: 1).isEmpty)
    }

    @Test("져도 연속 명중 미션은 받는다")
    func 져도() {
        // 좌석 0이 빗나간 뒤 좌석 1이 열 개를 모두 넣어 이긴다.
        let moves = [miss] + hits
        #expect(judge(moves, seat: 1, rival: .easyComputer) == ["cuppong.easy", "cuppong.medium"])
        #expect(judge([hits[0], hits[1], miss] + hits, seat: 0) == ["cuppong.easy"])
    }

    @Test("어려움은 보통 이상에게 내 컵 여섯 개 이상을 남기고 이겨야 한다")
    func 남은_컵() {
        // 좌석 0이 먼저 빗나가고, 좌석 1이 `lost`개를 넣고 빗나간 뒤, 좌석 0이 열 개를 모두 넣는다.
        func game(lost: Int) -> [CupPong.Shot] { [miss] + Array(hits.prefix(lost)) + [miss] + hits }
        #expect(judge(game(lost: 4)) == ["cuppong.easy", "cuppong.medium", "cuppong.hard"])
        #expect(judge(game(lost: 5)) == ["cuppong.easy", "cuppong.medium"])
        #expect(judge(game(lost: 4), rival: .easyComputer) == ["cuppong.easy", "cuppong.medium"])
        #expect(judge(game(lost: 4), rival: .person).contains("cuppong.hard"))
        // 진 쪽은 컵이 남아도 받지 못한다.
        #expect(!judge(game(lost: 4), seat: 1).contains("cuppong.hard"))
    }

    @Test("수 기록으로 판정하고, 선공을 정하지 않은 기록은 아무것도 없다")
    func 기록() {
        var log = MoveLog<CupPong>(opening: Opening(firstSeat: 1, seed: 3))
        for shot in hits { let ok = log.append(shot); #expect(ok) }
        #expect(MissionJudge.cupPong(log, seat: 1, rivals: [.hardComputer]) == ["cuppong.easy", "cuppong.medium", "cuppong.hard"])
        #expect(MissionJudge.cupPong(log, seat: 0, rivals: [.hardComputer]).isEmpty)
        #expect(MissionJudge.cupPong(MoveLog<CupPong>.awaitingOpening(), seat: 0, rivals: [.hardComputer]).isEmpty)
    }
}

@Suite("알까기 미션")
struct AlkkagiMissionTests {
    typealias P = Alkkagi.Point
    private let up = Alkkagi.Move.flick(.init(stone: 0, dx: 0, dy: 1000, power: 1000))

    /// 좌석 0의 돌 하나가 위로 튕겨, 위쪽 끝에 붙어 있는 좌석 1의 돌 둘을 함께 떨어뜨린다.
    private func twoAtEdge(mine: Int = 1, theirs extra: [P] = []) -> Alkkagi.State {
        var black: [P?] = [P(x: 8000, y: 14000)]
        black += (1..<mine).map { P(x: 1000 + $0 * 1000, y: 1000) }
        black += Array(repeating: nil, count: 5 - black.count)
        var white: [P?] = [P(x: 7550, y: 15900), P(x: 8450, y: 15900)]
        white += extra.map { Optional($0) }
        white += Array(repeating: nil, count: 5 - white.count)
        return Alkkagi.State(stones: [black, white], nextSeat: 0, outcome: nil)
    }

    private func judge(_ start: Alkkagi.State, _ moves: [Alkkagi.Move], seat: Int = 0, rival: MissionRival = .hardComputer) -> Set<String> {
        MissionJudge.alkkagi(from: start, moves: moves, seat: seat, rivals: [rival])
    }

    @Test("내가 한 번 튕겨 상대 돌 둘을 떨어뜨리면 쉬움이다")
    func 두_알() throws {
        let start = twoAtEdge(theirs: [P(x: 1000, y: 12000)])
        let next = Alkkagi.apply(up, to: start)
        try #require(start.remaining(seat: 1) - next.remaining(seat: 1) == 2, "시험 판이 두 알을 떨어뜨려야 한다")
        #expect(judge(start, [up], rival: .easyComputer) == ["alkkagi.easy"])
        // 상대가 본 같은 판: 남이 튕긴 것은 내 것이 아니다.
        #expect(judge(start, [up], seat: 1, rival: .easyComputer).isEmpty)
    }

    @Test("한 알만 떨어뜨리면 쉬움이 아니다")
    func 한_알() throws {
        let start = Alkkagi.State(stones: [[P(x: 8000, y: 14000), nil, nil, nil, nil],
                                          [P(x: 8000, y: 15900), P(x: 1000, y: 12000), nil, nil, nil]], nextSeat: 0, outcome: nil)
        let next = Alkkagi.apply(up, to: start)
        try #require(start.remaining(seat: 1) - next.remaining(seat: 1) == 1)
        #expect(judge(start, [up]).isEmpty)
    }

    @Test("보통은 보통 이상에게 내 돌 셋 이상을 남기고 라운드를 이긴 순간이다")
    func 라운드_승() throws {
        // 상대의 마지막 돌 하나를 내가 떨어뜨려 라운드를 이긴다. 내 돌은 `mine`개다.
        func start(mine: Int) -> Alkkagi.State {
            var black: [P?] = [P(x: 8000, y: 14000)]
            black += (1..<mine).map { P(x: 1000 + $0 * 1000, y: 1000) }
            black += Array(repeating: nil, count: 5 - black.count)
            return Alkkagi.State(stones: [black, [P(x: 8000, y: 15900), nil, nil, nil, nil]], nextSeat: 0, outcome: nil)
        }
        let three = Alkkagi.apply(up, to: start(mine: 3))
        try #require(three.roundOutcome == .win(seat: 0) && three.remaining(seat: 0) == 3 && three.outcome == nil)
        #expect(judge(start(mine: 3), [up], rival: .normalComputer) == ["alkkagi.medium"])
        #expect(judge(start(mine: 3), [up], rival: .person) == ["alkkagi.medium"])
        #expect(judge(start(mine: 3), [up], rival: .easyComputer).isEmpty)
        let two = Alkkagi.apply(up, to: start(mine: 2))
        try #require(two.roundOutcome == .win(seat: 0) && two.remaining(seat: 0) == 2)
        #expect(judge(start(mine: 2), [up], rival: .normalComputer).isEmpty)
        // 진 쪽은 받지 못한다.
        #expect(judge(start(mine: 3), [up], seat: 1, rival: .normalComputer).isEmpty)
    }

    @Test("상대가 제 돌을 떨어뜨려 내가 라운드를 이겨도 보통이다")
    func 상대_자멸() throws {
        let start = Alkkagi.State(stones: [[P(x: 2000, y: 1000), P(x: 3000, y: 1000), P(x: 4000, y: 1000), nil, nil],
                                          [P(x: 8000, y: 16000), nil, nil, nil, nil]], nextSeat: 1, outcome: nil)
        let next = Alkkagi.apply(up, to: start)
        try #require(next.roundOutcome == .win(seat: 0))
        #expect(judge(start, [up], rival: .normalComputer) == ["alkkagi.medium"])
    }

    @Test("어려움은 어려움 상대에게 한 라운드도 내주지 않고 이긴 판이다")
    func 완승() throws {
        func start(wins: [Int], round: Int) -> Alkkagi.State {
            Alkkagi.State(stones: [[P(x: 8000, y: 14000), nil, nil, nil, nil], [P(x: 8000, y: 15900), nil, nil, nil, nil]],
                          nextSeat: 0, outcome: nil, roundNumber: round, roundWins: wins)
        }
        let sweep = Alkkagi.apply(up, to: start(wins: [1, 0], round: 2))
        try #require(sweep.outcome == .win(seat: 0) && sweep.roundWins == [2, 0])
        #expect(judge(start(wins: [1, 0], round: 2), [up], rival: .hardComputer) == ["alkkagi.hard"])
        #expect(judge(start(wins: [1, 0], round: 2), [up], rival: .person) == ["alkkagi.hard"])
        #expect(judge(start(wins: [1, 0], round: 2), [up], rival: .normalComputer).isEmpty)
        // 2:1로 이기면 어려움이 아니다.
        #expect(judge(start(wins: [1, 1], round: 3), [up], rival: .hardComputer).isEmpty)
        // 진 쪽은 받지 못한다.
        #expect(judge(start(wins: [1, 0], round: 2), [up], seat: 1, rival: .hardComputer).isEmpty)
    }

    @Test("수 기록을 처음부터 다시 적용해 판정한다")
    func 기록() {
        var log = MoveLog<Alkkagi>(opening: .standard)
        let ok2 = log.append(.setup(Alkkagi.defaultPlacement(seat: 0)))
        #expect(ok2)
        let ok3 = log.append(.setup(Alkkagi.defaultPlacement(seat: 1)))
        #expect(ok3)
        #expect(MissionJudge.alkkagi(log, seat: 0, rivals: [.person]).isEmpty)
        #expect(MissionJudge.alkkagi(MoveLog<Alkkagi>.awaitingOpening(), seat: 0, rivals: [.person]).isEmpty)
    }
}

@Suite("활쏘기 미션")
struct ArcheryMissionTests {
    private let shot = Archery.Shot(yaw: 0, pitch: 500, power: 600, holdMillis: 1000)

    /// 좌석마다 정한 점수 아홉 발을 쏜 판.
    private func played(_ mine: [Int], _ theirs: [Int], extra: [(mine: Int, theirs: Int)] = []) -> Archery.State {
        var state = Archery.initial(Opening(firstSeat: 0, seed: 7))
        var taken = [0, 0]
        var points = [mine, theirs]
        for pair in extra { points[0].append(pair.mine); points[1].append(pair.theirs) }
        while Archery.outcome(state) == nil, taken[state.nextSeat] < points[state.nextSeat].count {
            let seat = state.nextSeat
            let wanted = points[seat][taken[seat]]
            taken[seat] += 1
            state = Archery.record(impact: .init(x: (10 - wanted) * 61, y: 0), shot: shot, in: state)
        }
        return state
    }

    @Test("정규 아홉 발에 10점이 있으면 쉬움이다")
    func 십점() {
        let state = played([10, 1, 1, 1, 1, 1, 1, 1, 1], Array(repeating: 9, count: 9))
        #expect(state.outcome == .win(seat: 1))
        #expect(MissionJudge.archery(state, seat: 0) == ["archery.easy"])
    }

    @Test("합계 70점부터 보통, 80점부터 어려움이다")
    func 합계() {
        let low = Array(repeating: 1, count: 9)
        func mine(_ points: [Int]) -> Set<String> { MissionJudge.archery(played(points, low), seat: 0) }
        #expect(mine([8, 8, 8, 8, 8, 8, 8, 7, 6]).isEmpty)                         // 69
        #expect(mine([8, 8, 8, 8, 8, 8, 8, 8, 6]) == ["archery.medium"])           // 70
        #expect(mine([9, 9, 9, 9, 9, 9, 9, 8, 8]) == ["archery.medium"])           // 79
        #expect(mine([9, 9, 9, 9, 9, 9, 9, 9, 8]) == ["archery.medium", "archery.hard"]) // 80
        #expect(mine(Array(repeating: 10, count: 9)) == ["archery.easy", "archery.medium", "archery.hard"])
    }

    @Test("연장의 10점은 세지 않는다")
    func 연장() {
        let nines = Array(repeating: 9, count: 9)
        let state = played(nines, nines, extra: [(mine: 10, theirs: 9)])
        #expect(state.outcome == .win(seat: 0) && state.overtime.count == 1)
        #expect(MissionJudge.archery(state, seat: 0) == ["archery.medium", "archery.hard"])
    }

    @Test("상대의 점수는 내 것이 아니다")
    func 상대_점수() {
        let state = played(Array(repeating: 1, count: 9), Array(repeating: 10, count: 9))
        #expect(MissionJudge.archery(state, seat: 0).isEmpty)
    }
}

@Suite("맞고 미션")
struct MatgoMissionTests {
    private let sevenPoints = MatgoResultTests.sevenPoints
    private let tenPi = MatgoResultTests.tenPi
    /// 광 한 장과 피 여덟 장: 광박·피박이 없다.
    private let safe: [HwatuCard] = [.m12Gwang, .m06Pi1, .m06Pi2, .m07Pi1, .m07Pi2, .m08Pi1, .m08Pi2, .m09Pi1, .m09Pi2]

    private func finished(_ mine: [HwatuCard], _ theirs: [HwatuCard], go: Int = 0, winner: Int = 0, gukjinAsPi: Bool = false) -> Matgo.State {
        var s = Matgo.State(dealer: 0, hands: [[], []], floor: [], deck: [], rng: 1)
        s.captured = [mine, theirs]
        s.goCount = [go, 0]
        s.gukjinAsPi = [gukjinAsPi, false]
        s.phase = .finished(winner: winner, chongtong: false)
        return s
    }

    @Test("끝난 판의 내 피가 열 장 이상이면 쉬움이다(져도 된다)")
    func 피() {
        let nine = Array(tenPi.dropLast())
        #expect(MissionJudge.matgo(finished(tenPi, sevenPoints, winner: 1), seat: 0, rivals: [.easyComputer]) == ["matgo.easy"])
        #expect(MissionJudge.matgo(finished(nine, sevenPoints, winner: 1), seat: 0, rivals: [.easyComputer]).isEmpty)
        // 쌍피는 두 장으로 센다.
        #expect(MissionJudge.matgo(finished(Array(nine.dropLast()) + [.m11Ssangpi], sevenPoints, winner: 1), seat: 0,
                                   rivals: [.easyComputer]) == ["matgo.easy"])
        // 쌍피로 쓴 국진도 두 장이다.
        let withGukjin = Array(nine.dropLast()) + [.m09Yeol]
        #expect(MissionJudge.matgo(finished(withGukjin, sevenPoints, winner: 1, gukjinAsPi: true), seat: 0,
                                   rivals: [.easyComputer]) == ["matgo.easy"])
        #expect(MissionJudge.matgo(finished(withGukjin, sevenPoints, winner: 1), seat: 0, rivals: [.easyComputer]).isEmpty)
    }

    @Test("보통은 보통 이상에게 고를 부르고 이긴 판이다")
    func 고() {
        #expect(MissionJudge.matgo(finished(sevenPoints, safe, go: 1), seat: 0, rivals: [.normalComputer]) == ["matgo.medium"])
        #expect(MissionJudge.matgo(finished(sevenPoints, safe, go: 0), seat: 0, rivals: [.normalComputer]).isEmpty)
        #expect(MissionJudge.matgo(finished(sevenPoints, safe, go: 1), seat: 0, rivals: [.easyComputer]).isEmpty)
        // 고를 불렀어도 지면 받지 못한다.
        #expect(MissionJudge.matgo(finished(sevenPoints, safe, go: 1, winner: 1), seat: 0, rivals: [.person]).isEmpty)
    }

    @Test("어려움은 보통 이상에게 최종 30점 이상으로 이긴 판이다")
    func 서른_점() throws {
        // 7점에 4고: (7 + 2) × 4 = 36점, 3고: (7 + 2) × 2 = 18점.
        let big = finished(sevenPoints, safe, go: 4)
        try #require(Matgo.result(big)?.points == 36)
        #expect(MissionJudge.matgo(big, seat: 0, rivals: [.normalComputer]) == ["matgo.medium", "matgo.hard"])
        #expect(MissionJudge.matgo(big, seat: 0, rivals: [.easyComputer]).isEmpty)
        #expect(MissionJudge.matgo(finished(sevenPoints, safe, go: 3), seat: 0, rivals: [.person]) == ["matgo.medium"])
        // 5광 15점에 광박(2배)이면 고 없이 30점이다.
        let fiveGwang: [HwatuCard] = [.m01Gwang, .m03Gwang, .m08Gwang, .m11Gwang, .m12Gwang]
        let thirty = finished(fiveGwang, Array(safe.dropFirst()))
        try #require(Matgo.result(thirty)?.points == 30)
        #expect(MissionJudge.matgo(thirty, seat: 0, rivals: [.person]) == ["matgo.hard"])
        #expect(MissionJudge.matgo(thirty, seat: 1, rivals: [.person]).isEmpty)
    }

    @Test("끝나지 않은 판은 피만 본다")
    func 진행_중() {
        var s = finished(sevenPoints + tenPi, safe, go: 4)
        s.phase = .play
        #expect(MissionJudge.matgo(s, seat: 0, rivals: [.person]) == ["matgo.easy"])
    }

    @Test("온라인 view로도 같은 판정을 하고, 서버가 끝낸 판은 이김으로 세지 않는다")
    func 공개_투영() {
        let state = finished(sevenPoints + tenPi, safe, go: 4)
        let view = MatgoWire.view(MatgoWire.State(state))
        #expect(MissionJudge.matgo(view: view, seat: 0, rivals: [.person], engineEnded: true) == ["matgo.easy", "matgo.medium", "matgo.hard"])
        #expect(MissionJudge.matgo(view: view, seat: 1, rivals: [.person], engineEnded: true).isEmpty)
        #expect(MissionJudge.matgo(view: view, seat: 0, rivals: [.person], engineEnded: false) == ["matgo.easy"])
    }
}

@Suite("섯다 미션")
struct SeotdaMissionTests {
    private let man = 10_000

    private func showdown(_ hands: [Int: [HwatuCard]], winner: Int, caught: SeotdaSpecial? = nil) -> Seotda.Event {
        .showdown(hands: hands, result: .win(seat: winner, caught: caught))
    }

    private func judge(_ events: [Seotda.Event], seat: Int = 0) -> Set<String> {
        MissionJudge.seotda(events: events, seat: seat, ante: man)
    }

    @Test("공개에서 이기면 쉬움이다")
    func 공개() {
        let events = [showdown([0: [.m05Yeol, .m03Hongdan], 1: [.m02Yeol, .m04Chodan]], winner: 0), .won(seat: 0, pot: 4 * man)]
        #expect(judge(events) == ["seotda.easy"])
        #expect(judge(events, seat: 1).isEmpty)
    }

    @Test("공개 없이 혼자 남아 이긴 손은 쉬움이 아니다")
    func 혼자_남음() {
        #expect(judge([.bet(seat: 1, move: .die, amount: 0), .uncontested(seat: 0), .won(seat: 0, pot: 2 * man)]).isEmpty)
    }

    @Test("재경기는 이긴 것이 아니다")
    func 재경기() {
        let events: [Seotda.Event] = [.showdown(hands: [0: [.m04Yeol, .m09Yeol], 1: [.m02Yeol, .m05Yeol]],
                                                result: .rematch(seats: [0, 1], reason: .gusa)),
                                      .rematch(seats: [0, 1], reason: .gusa)]
        #expect(judge(events).isEmpty)
    }

    @Test("땡이나 광땡으로 공개에서 이기면 보통이다")
    func 땡() {
        func won(_ a: HwatuCard, _ b: HwatuCard) -> Set<String> {
            judge([showdown([0: [a, b], 1: [.m02Yeol, .m05Yeol]], winner: 0)])
        }
        #expect(SeotdaHand.evaluate(.m01Gwang, .m01Hongdan).step == 12)
        #expect(won(.m01Gwang, .m01Hongdan) == ["seotda.easy", "seotda.medium"])   // 1땡(가장 낮은 땡)
        #expect(won(.m10Yeol, .m10Cheongdan) == ["seotda.easy", "seotda.medium"])  // 장땡
        #expect(won(.m03Gwang, .m08Gwang) == ["seotda.easy", "seotda.medium"])     // 38광땡
        #expect(won(.m01Gwang, .m03Gwang) == ["seotda.easy", "seotda.medium"])     // 13광땡
        #expect(SeotdaHand.evaluate(.m01Gwang, .m02Yeol).step == 13)
        #expect(won(.m01Gwang, .m02Yeol) == ["seotda.easy"])                       // 알리
    }

    @Test("땡잡이로 잡아 이긴 손은 땡이 아니다")
    func 땡잡이() {
        let events = [showdown([0: [.m03Gwang, .m07Yeol], 1: [.m05Yeol, .m05Chodan]], winner: 0, caught: .ttaengjabi)]
        #expect(judge(events) == ["seotda.easy"])
    }

    @Test("남이 땡으로 이긴 손은 내 것이 아니다")
    func 남의_땡() {
        #expect(judge([showdown([0: [.m02Yeol, .m05Yeol], 1: [.m07Yeol, .m07Chodan]], winner: 1)]).isEmpty)
    }

    @Test("한 손에서 앤티의 스무 배 이상을 따면 어려움이다")
    func 큰_판() {
        #expect(judge([.uncontested(seat: 0), .won(seat: 0, pot: 20 * man)]) == ["seotda.hard"])
        #expect(judge([.uncontested(seat: 0), .won(seat: 0, pot: 19 * man)]).isEmpty)
        #expect(judge([.uncontested(seat: 1), .won(seat: 1, pot: 30 * man)]).isEmpty)
        let shown = [showdown([0: [.m09Yeol, .m09Cheongdan], 1: [.m02Yeol, .m05Yeol]], winner: 0), .won(seat: 0, pot: 40 * man)]
        #expect(judge(shown) == ["seotda.easy", "seotda.medium", "seotda.hard"])
    }

    @Test("상대가 나가서 혼자 남아 딴 판돈은 어려움으로 세지 않는다")
    func 상대_나감() {
        let left: [Seotda.Event] = [.bet(seat: 1, move: .die, amount: 18 * man), .stoodUp(seat: 1), .uncontested(seat: 0),
                                    .won(seat: 0, pot: 20 * man), .matchOver(winner: 0)]
        #expect(judge(left).isEmpty)
        // 판 칩이 떨어져 다음 판 시작에 일어난 것은 앞 손의 딴 돈과 상관없다.
        let busted: [Seotda.Event] = [.bet(seat: 1, move: .die, amount: 0), .uncontested(seat: 0), .won(seat: 0, pot: 20 * man),
                                      .stoodUp(seat: 1), .matchOver(winner: 0)]
        #expect(judge(busted) == ["seotda.hard"])
    }

    @Test("엔진이 낸 사건으로도 판정한다")
    func 엔진_사건() {
        // 2인: 좌석 0이 9땡, 좌석 1이 5끗. 둘 다 체크로 공개까지 간다.
        var s = Seotda.start(chips: [20 * man, 20 * man], ante: man, dealer: 0, clockwise: true,
                             deck: seotdaDeck([.m09Yeol, .m02Yeol, .m09Cheongdan, .m03Hongdan]))
        for move in [Seotda.Move.check, .check, .check, .check] { s = Seotda.apply(move, to: s) }
        #expect(MissionJudge.seotda(events: s.events, seat: 0, ante: s.ante) == ["seotda.easy", "seotda.medium"])
        #expect(MissionJudge.seotda(events: s.events, seat: 1, ante: s.ante).isEmpty)
    }
}

@Suite("뱀주사위 미션 기록기")
struct SnakesMissionTrackerTests {
    /// 굴림마다 기록기를 먹이며 정한 눈으로 굴린다. 굴림마다 이룬 미션을 모은다.
    private func play(_ start: Snakes.State, _ dice: [Snakes.Dice], seat: Int = 0,
                      tracker: inout SnakesMissionTracker) -> (state: Snakes.State, ids: Set<String>) {
        var state = start
        var ids = tracker.feed(state, seat: seat)
        for d in dice {
            state = Snakes.apply(d, to: state)
            ids.formUnion(tracker.feed(state, seat: seat))
        }
        return (state, ids)
    }

    @Test("내가 오르는 길을 타면 쉬움이다")
    func 오름() {
        // 체육관: 6칸에서 27칸으로 오른다. 1칸에서 5(2+3)를 굴린다.
        var mine = SnakesMissionTracker()
        #expect(play(snakesTable(), [snakesDice(2, 3)], tracker: &mine).ids == ["snakes.easy"])
        // 남이 탄 길은 내 것이 아니다.
        var theirs = SnakesMissionTracker()
        #expect(play(snakesTable(), [snakesDice(2, 3)], seat: 1, tracker: &theirs).ids.isEmpty)
    }

    @Test("내 굴림 둘이 잇달아 더블이면 보통이다")
    func 더블() {
        var twice = SnakesMissionTracker()
        // 1 → 3(1+1) → 7(2+2): 길이 없는 칸이다.
        #expect(play(snakesTable(), [snakesDice(1, 1), snakesDice(2, 2)], tracker: &twice).ids == ["snakes.medium"])
        var once = SnakesMissionTracker()
        #expect(play(snakesTable(), [snakesDice(1, 1), snakesDice(1, 3)], tracker: &once).ids.isEmpty)
    }

    @Test("더블 사이에 더블이 아닌 내 굴림이 끼면 잇달아가 아니다")
    func 끊긴_더블() {
        var tracker = SnakesMissionTracker()
        // 나 더블(1+1) → 나 4(1+3) → 상대 3(1+2) → 나 더블(2+2). 내 말은 3 → 7 → 11칸으로 길이 없는 칸만 밟는다.
        let result = play(snakesTable(), [snakesDice(1, 1), snakesDice(1, 3), snakesDice(1, 2), snakesDice(2, 2)], tracker: &tracker)
        #expect(result.ids.isEmpty)
        // 이어서 한 번 더 더블이면 그때 이룬다.
        var state = result.state
        state = Snakes.apply(snakesDice(3, 3), to: state)
        let fed4 = tracker.feed(state, seat: 0)
        #expect(fed4 == ["snakes.medium"])
    }

    @Test("남의 더블 둘은 내 것이 아니다")
    func 남의_더블() {
        var tracker = SnakesMissionTracker()
        #expect(play(snakesTable(), [snakesDice(1, 1), snakesDice(2, 2)], seat: 1, tracker: &tracker).ids.isEmpty)
    }

    @Test("둘째 더블로 100칸에 닿아 이겨도 더블 둘로 센다")
    func 더블로_이김() {
        var tracker = SnakesMissionTracker()
        // 94 → 96은 내려가는 길이라 92에서 시작한다: 92 → 94(1+1) → 100(3+3).
        let start = snakesTable(positions: [92, 1])
        let result = play(start, [snakesDice(1, 1), snakesDice(3, 3)], tracker: &tracker)
        #expect(result.state.winner == 0)
        #expect(result.ids == ["snakes.medium", "snakes.hard"])
    }

    @Test("내려가는 길을 타지 않고 100칸에 닿아 이기면 어려움이다")
    func 어려움() {
        var clean = SnakesMissionTracker()
        let won = play(snakesTable(positions: [95, 1]), [snakesDice(2, 3)], tracker: &clean)
        #expect(won.state.winner == 0 && won.state.positions[0] == Snakes.goal)
        #expect(won.ids == ["snakes.hard"])
        // 진 쪽은 받지 못한다.
        var loser = SnakesMissionTracker()
        #expect(play(snakesTable(positions: [95, 1]), [snakesDice(2, 3)], seat: 1, tracker: &loser).ids.isEmpty)
    }

    @Test("내려가는 길을 한 번이라도 탔으면 어려움이 아니다")
    func 내려감() {
        var tracker = SnakesMissionTracker()
        // 체육관: 30칸에서 9칸으로 내려간다. 27 → 30(1+2), 상대 3(1+2), 그 뒤 9칸에서 판을 옮겨 100에 닿게 한다.
        var result = play(snakesTable(positions: [27, 1]), [snakesDice(1, 2), snakesDice(1, 2)], tracker: &tracker)
        #expect(result.state.positions[0] == 9)
        var state = result.state
        state.positions[0] = 95
        state = Snakes.apply(snakesDice(2, 3), to: state)
        #expect(state.winner == 0)
        result.ids.formUnion(tracker.feed(state, seat: 0))
        #expect(result.ids.isEmpty)
        // 남이 내려간 것은 내 기록이 아니다.
        var other = SnakesMissionTracker()
        var theirs = play(snakesTable(positions: [1, 27], turn: 1), [snakesDice(1, 2)], tracker: &other)
        theirs.state.positions[0] = 95
        let end = Snakes.apply(snakesDice(2, 3), to: theirs.state)
        let fed5 = other.feed(end, seat: 0)
        #expect(fed5 == ["snakes.hard"])
    }

    @Test("남이 모두 나가 이긴 판은 어려움이 아니다")
    func 혼자_남음() {
        var tracker = SnakesMissionTracker()
        let start = snakesTable()
        _ = tracker.feed(start, seat: 0)
        let left = Snakes.leave(1, from: start)
        #expect(left.winner == 0)
        let fed6 = tracker.feed(left, seat: 0)
        #expect(fed6.isEmpty)
    }

    @Test("굴림을 건너뛰어 받았으면 어려움을 주지 않고 더블 잇기도 끊는다")
    func 끊김() {
        var tracker = SnakesMissionTracker()
        var state = snakesTable()
        _ = tracker.feed(state, seat: 0)
        state = Snakes.apply(snakesDice(1, 1), to: state)
        _ = tracker.feed(state, seat: 0)
        // 굴림 하나(내 더블이 아닌 굴림)를 받지 못했다.
        state = Snakes.apply(snakesDice(1, 2), to: state)
        state = Snakes.apply(snakesDice(1, 2), to: state)
        let fed7 = tracker.feed(state, seat: 0)
        #expect(fed7.isEmpty)
        #expect(!tracker.unbroken)
        state = Snakes.apply(snakesDice(2, 2), to: state)
        let fed8 = tracker.feed(state, seat: 0)
        #expect(fed8.isEmpty)
        state = Snakes.apply(snakesDice(3, 3), to: state)
        let fed9 = tracker.feed(state, seat: 0)
        #expect(fed9 == ["snakes.medium"])
        state.positions[0] = 95
        state = Snakes.apply(snakesDice(2, 3), to: state)
        #expect(state.winner == 0)
        let fed10 = tracker.feed(state, seat: 0)
        #expect(fed10.isEmpty)
    }

    @Test("굴림이 있는 판을 도중에 처음 받으면(다시 연 판) 어려움을 주지 않는다")
    func 다시_연_판() {
        var state = snakesTable()
        state = Snakes.apply(snakesDice(1, 2), to: state)
        state = Snakes.apply(snakesDice(1, 2), to: state)
        var tracker = SnakesMissionTracker()
        _ = tracker.feed(state, seat: 0)
        #expect(!tracker.unbroken)
        state.positions[0] = 95
        state = Snakes.apply(snakesDice(2, 3), to: state)
        let fed11 = tracker.feed(state, seat: 0)
        #expect(fed11.isEmpty)
    }

    @Test("한 번에 여러 굴림의 사건을 이어 받아도 굴림 단위로 훑는다")
    func 이어_붙인_사건() {
        var state = snakesTable()
        var tracker = SnakesMissionTracker()
        _ = tracker.feed(state, seat: 0)
        let first = Snakes.apply(snakesDice(1, 1), to: state)
        var second = Snakes.apply(snakesDice(2, 2), to: first)
        second.events = first.events + second.events
        state = second
        let fed12 = tracker.feed(state, seat: 0)
        #expect(fed12 == ["snakes.medium"])
        #expect(tracker.unbroken)
    }

    @Test("같은 상태를 두 번 먹여도 굴림을 두 번 세지 않는다")
    func 두_번() {
        var tracker = SnakesMissionTracker()
        var state = snakesTable()
        _ = tracker.feed(state, seat: 0)
        state = Snakes.apply(snakesDice(1, 1), to: state)
        _ = tracker.feed(state, seat: 0)
        let fed13 = tracker.feed(state, seat: 0)
        #expect(fed13.isEmpty)
        #expect(tracker.unbroken)
        state = Snakes.apply(snakesDice(2, 2), to: state)
        let fed14 = tracker.feed(state, seat: 0)
        #expect(fed14 == ["snakes.medium"])
    }

    @Test("기록은 저장했다가 되읽어도 이어진다")
    func 저장() throws {
        var tracker = SnakesMissionTracker()
        var state = snakesTable()
        _ = tracker.feed(state, seat: 0)
        state = Snakes.apply(snakesDice(1, 1), to: state)
        _ = tracker.feed(state, seat: 0)
        var restored = try JSONDecoder().decode(SnakesMissionTracker.self, from: JSONEncoder().encode(tracker))
        #expect(restored == tracker)
        state = Snakes.apply(snakesDice(2, 2), to: state)
        let fed15 = restored.feed(state, seat: 0)
        #expect(fed15 == ["snakes.medium"])
    }
}

@Suite("사과 게임 미션")
struct AppleMissionTests {
    private func judge(best: Int = 0, scores: [Int], rivals: [MissionRival]) -> Set<String> {
        MissionJudge.apple(bestClear: best, scores: scores, seat: 0, rivals: rivals)
    }

    @Test("쉬움은 한 번에 사과 4개부터이고 3개는 아니다(져도 된다)")
    func 한_번에_네_개() {
        #expect(judge(best: 3, scores: [10, 50], rivals: [.easyComputer]).isEmpty)
        #expect(judge(best: 4, scores: [10, 50], rivals: [.easyComputer]) == ["apple.easy"])
        #expect(judge(best: 7, scores: [10, 50], rivals: [.hardComputer]) == ["apple.easy"])
    }

    @Test("보통은 내 점수 60점부터이고 59점은 아니다(져도 된다)")
    func 육십_점() {
        #expect(judge(scores: [59, 80], rivals: [.normalComputer]).isEmpty)
        #expect(judge(scores: [60, 80], rivals: [.normalComputer]) == ["apple.medium"])
        #expect(judge(scores: [61, 61], rivals: [.easyComputer]) == ["apple.medium"])
    }

    @Test("어려움은 어려움 상대에게 단독 1등일 때만이고 공동 1등과 2등은 아니다")
    func 어려움_상대() {
        #expect(judge(scores: [30, 29], rivals: [.hardComputer]) == ["apple.hard"])
        #expect(judge(scores: [30, 30], rivals: [.hardComputer]).isEmpty)
        #expect(judge(scores: [29, 30], rivals: [.hardComputer]).isEmpty)
        #expect(judge(scores: [0, 0], rivals: [.hardComputer]).isEmpty)
        // 여럿이면 모두를 넘어야 하고, 하나라도 같으면 공동 1등이다.
        #expect(judge(scores: [40, 39, 12, 5], rivals: [.hardComputer, .hardComputer, .hardComputer]) == ["apple.hard"])
        #expect(judge(scores: [40, 12, 40], rivals: [.hardComputer, .hardComputer]).isEmpty)
        #expect(judge(scores: [40, 41, 12], rivals: [.hardComputer, .hardComputer]).isEmpty)
        // 온라인 사람은 어려움 상대다.
        #expect(judge(scores: [30, 20], rivals: [.person]) == ["apple.hard"])
    }

    @Test("보통 상대에게 이긴 판과 어려움이 아닌 상대가 섞인 판은 어려움이 아니다")
    func 보통_상대() {
        #expect(judge(scores: [30, 10], rivals: [.normalComputer]).isEmpty)
        #expect(judge(scores: [30, 10], rivals: [.easyComputer]).isEmpty)
        #expect(judge(scores: [30, 10, 10], rivals: [.hardComputer, .normalComputer]).isEmpty)
    }

    @Test("셋을 한 판에 모두 이루고, 상대가 없는 판(혼자 하기)은 아무것도 없다")
    func 모두와_혼자() {
        #expect(judge(best: 5, scores: [75, 74], rivals: [.hardComputer]) == ["apple.easy", "apple.medium", "apple.hard"])
        #expect(judge(best: 9, scores: [90], rivals: []).isEmpty)
        #expect(judge(best: 9, scores: [90, 10], rivals: []).isEmpty)
    }

    @Test("내 좌석이 점수 밖이면 아무것도 없고 다른 좌석으로도 판정한다")
    func 좌석() {
        #expect(MissionJudge.apple(bestClear: 9, scores: [90, 10], seat: 2, rivals: [.hardComputer]).isEmpty)
        #expect(MissionJudge.apple(bestClear: 9, scores: [90, 10], seat: -1, rivals: [.hardComputer]).isEmpty)
        #expect(MissionJudge.apple(bestClear: 4, scores: [60, 10], seat: 1, rivals: [.hardComputer]) == ["apple.easy"])
        #expect(MissionJudge.apple(bestClear: 0, scores: [10, 60], seat: 1, rivals: [.hardComputer]) == ["apple.medium", "apple.hard"])
    }
}
