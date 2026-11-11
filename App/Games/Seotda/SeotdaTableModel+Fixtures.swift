import Foundation
import GameCore

/// 판 화면을 짓고 시험하는 고정 장면. 모두 엔진으로 정한 더미와 수를 두어 만든 실제 상태이고, 내 좌석은 0이다.
/// UI 시험은 실행 인자 `-seotdaFixture <rawValue>`로 연다(맞고의 `-matgoFixture`와 같은 꼴, 화면 연결은 Codex).
enum SeotdaFixtureScene: String, CaseIterable {
    case twoMyTurn = "two-my-turn", threeMyTurn = "three-my-turn", fourMyTurn = "four-my-turn"
    case secondRound = "second-round", opponentTurn = "opponent-turn"
    case showdownWin = "showdown-win", showdownLose = "showdown-lose"
    case catchAmhaeng = "catch-amhaeng", catchTtaeng = "catch-ttaeng"
    case rematchGusa = "rematch-gusa", rematchTie = "rematch-tie"
    case uncontested, cap, matchWon = "match-won", matchLost = "match-lost"
    case rewardCapped = "reward-capped"
    /// 온라인(20b): 사람 둘·컴퓨터 둘인 4인 판의 내 차례, 상대 자리 비움, 나가기 확인, 컴퓨터 칩 사라짐, 돌려받음, 일어난 결과.
    case onlineMyTurn = "online-my-turn", onlineAway = "online-away", onlineLeave = "online-leave"
    case onlineHouseWin = "online-house-win", onlineHouseRefund = "online-house-refund", onlineResult = "online-result"

    private static let man = 10_000

    static func players(_ count: Int) -> [SeotdaSession.Seat] {
        [SeotdaSession.Seat(name: "나", avatarStyle: 0, isComputer: false)]
            + (1..<count).map { SeotdaSession.Seat(name: count == 2 ? "컴퓨터" : "컴퓨터 \($0)", avatarStyle: $0, isComputer: true) }
    }

    var isOnline: Bool { rawValue.hasPrefix("online-") }

    /// 온라인 장면의 좌석: 사람은 이름, 집 좌석은 컴퓨터다.
    static func onlinePlayers(_ house: [Bool]) -> [SeotdaSession.Seat] {
        var humans = ["나", "하늘", "바다", "들"].makeIterator()
        var computers = 0
        return house.enumerated().map { seat, isHouse in
            if isHouse { computers += 1; return .init(name: "컴퓨터 \(computers)", avatarStyle: seat, isComputer: true) }
            return .init(name: humans.next() ?? "손님", avatarStyle: seat, isComputer: false)
        }
    }

    var model: SeotdaTableModel {
        let s = state
        guard isOnline else { return SeotdaSession.model(s, mySeat: 0, players: Self.players(s.players), result: result) }
        let house = s.house ?? Array(repeating: false, count: s.players)
        var present: [Int: Bool] = [:]
        for seat in 0..<s.players where !house[seat] { present[seat] = !(self == .onlineAway && seat == 2) }
        let view = SeotdaWire.view(s)
        let leave = SeotdaSession.leaveTerms(view, seat: 0)
        var model = SeotdaSession.model(view: view, hand: s.hands[0], mySeat: 0, players: Self.onlinePlayers(house), result: result,
                                        online: .init(stake: Self.man, present: present, held: 50 * Self.man,
                                                      leaveCost: leave.cost, leaveReturn: leave.returned))
        // 사람 좌석에는 자릿수가 다른 눈에 띄는 보유금을 싣는다.
        for index in model.seats.indices where !model.seats[index].isComputer {
            model.seats[index].money = FixtureSeatMoneyBackend.money[model.seats[index].seat]
        }
        if ProcessInfo.processInfo.arguments.contains("-p22LongNames") {
            for index in model.seats.indices {
                model.seats[index].name = "가나다라마바사아자차카타"
                model.seats[index].isComputer = false
                model.seats[index].money = FixtureSeatMoneyBackend.money[index]
            }
        }
        return model
    }

    var result: SeotdaTableModel.Result? {
        switch self {
        case .matchWon: .init(won: true, reward: 25_000)
        case .rewardCapped: .init(won: true, reward: 0, rewardLimit: .init(today: 500_000, cap: 500_000))
        case .matchLost: .init(won: false, reward: nil)
        case .onlineResult: .init(won: false, reward: nil, net: -3 * Self.man)
        default: nil
        }
    }

    /// 온라인 장면의 시계: 차례 좌석은 30초 가운데 18초가 남았고, 자리 비움 장면의 상대는 300초 가운데 45초가 남았다.
    var clock: SeotdaClockReading? {
        guard isOnline else { return nil }
        let turnSeat = state.turn
        let turn = OpeningSession.Countdown(deadline: .now.advanced(by: .seconds(18)), total: .seconds(30))
        let away = OpeningSession.Countdown(deadline: .now.advanced(by: .seconds(45)), total: .seconds(300))
        let scene = self
        return SeotdaClockReading(turn: { $0 == turnSeat ? turn : nil },
                                  away: { scene == .onlineAway && $0 == 2 ? away : nil })
    }

    var state: Seotda.State {
        let man = Self.man
        let full = 20 * man
        func table(_ chips: [Int], dealer: Int = 0, _ prefix: [HwatuCard], _ moves: [Seotda.Move] = [],
                   house: [Bool]? = nil) -> Seotda.State {
            let deck = prefix + Seotda.deck.filter { !prefix.contains($0) }
            var s = Seotda.start(chips: chips, ante: man, dealer: dealer, clockwise: true, deck: deck, rng: 7, house: house)
            for move in moves {
                precondition(Seotda.legalMoves(s).contains(move), "장면 \(self)의 수 \(move)가 합법이 아니다")
                s = Seotda.apply(move, to: s)
            }
            return s
        }
        switch self {
        case .twoMyTurn:
            return table([full, full], [.m08Gwang, .m05Yeol])
        case .threeMyTurn:
            return table([full, full, full], [.m03Gwang, .m05Yeol, .m06Yeol])
        case .fourMyTurn:
            return table([full, full, full, full], dealer: 1, [.m02Yeol, .m06Yeol, .m09Yeol, .m03Gwang], [.ttadang, .call, .die])
        case .secondRound:
            return table([full, full, full], [.m01Gwang, .m05Yeol, .m06Yeol, .m08Gwang, .m02Hongdan, .m07Chodan],
                         [.check, .check, .check])
        case .opponentTurn:
            return table([full, full, full], [.m03Gwang, .m05Yeol, .m06Yeol], [.ttadang])
        case .showdownWin:
            return table([full, full, full], [.m10Yeol, .m02Hongdan, .m05Yeol, .m10Cheongdan, .m08Pi1, .m06Yeol],
                         [.ttadang, .call, .call, .check, .check, .check])
        case .showdownLose:
            return table([full, full, full], [.m02Hongdan, .m10Yeol, .m05Yeol, .m08Pi1, .m10Cheongdan, .m06Yeol],
                         [.check, .check, .check, .check, .check, .check])
        case .catchAmhaeng:
            return table([full, full], [.m04Yeol, .m01Gwang, .m07Yeol, .m08Gwang], [.check, .check, .check, .check])
        case .catchTtaeng:
            return table([full, full], [.m03Gwang, .m09Yeol, .m07Yeol, .m09Cheongdan], [.check, .check, .check, .check])
        case .rematchGusa:
            return table([full, full], [.m04Chodan, .m01Gwang, .m09Cheongdan, .m02Yeol], [.check, .check, .check, .check])
        case .rematchTie:
            return table([full, full], [.m02Yeol, .m03Hongdan, .m05Chodan, .m04Chodan], [.check, .check, .check, .check])
        case .uncontested:
            return table([full, full, full], [.m03Gwang, .m05Yeol, .m06Yeol], [.ttadang, .die, .die])
        case .cap:
            return table([full, 2 * man, full], [.m03Gwang, .m05Yeol, .m06Yeol])
        case .matchWon, .rewardCapped:
            return table([full, man], [.m10Yeol, .m02Hongdan, .m10Cheongdan, .m08Pi1], [.check, .check, .check, .check])
        case .matchLost:
            return table([man, full], [.m02Hongdan, .m10Yeol, .m08Pi1, .m10Cheongdan], [.check, .check, .check, .check])
        case .onlineMyTurn:
            return table([50 * man, 50 * man, 50 * man, 50 * man], [.m03Gwang, .m05Yeol, .m06Yeol, .m09Yeol],
                         house: [false, true, false, true])
        case .onlineLeave:
            // 하늘의 판 칩이 20만 원이라 이번 손의 상한이 20만 원이다: 지금 나가면 19만 원을 더 내고 30만 원을 돌려받는다.
            return table([50 * man, 50 * man, 20 * man, 50 * man], [.m03Gwang, .m05Yeol, .m06Yeol, .m09Yeol],
                         house: [false, true, false, true])
        case .onlineAway:
            return table([50 * man, 50 * man, 50 * man, 50 * man], dealer: 2, [.m03Gwang, .m05Yeol, .m06Yeol, .m09Yeol],
                         house: [false, true, false, true])
        case .onlineHouseWin:
            return table([50 * man, 50 * man, 50 * man], [.m10Yeol, .m02Yeol, .m03Hongdan, .m10Cheongdan, .m07Chodan, .m05Chodan],
                         [.ttadang, .call, .call, .check, .check, .check], house: [false, true, false])
        case .onlineHouseRefund:
            return table([50 * man, 50 * man, 50 * man], [.m03Hongdan, .m10Yeol, .m02Yeol, .m05Chodan, .m10Cheongdan, .m07Chodan],
                         [.ttadang, .call, .call, .check, .check, .check], house: [false, true, false])
        case .onlineResult:
            let s = table([50 * man, 50 * man, 50 * man], [.m03Hongdan, .m10Yeol, .m02Yeol], [.ttadang, .call, .call],
                          house: [false, true, false])
            return Seotda.leave(0, from: s)
        }
    }
}
