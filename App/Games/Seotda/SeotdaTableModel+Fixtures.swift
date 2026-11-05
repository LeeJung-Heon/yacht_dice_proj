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

    private static let man = 10_000

    static func players(_ count: Int) -> [SeotdaSession.Seat] {
        [SeotdaSession.Seat(name: "나", avatarStyle: 0, isComputer: false)]
            + (1..<count).map { SeotdaSession.Seat(name: count == 2 ? "컴퓨터" : "컴퓨터 \($0)", avatarStyle: $0, isComputer: true) }
    }

    var model: SeotdaTableModel {
        let s = state
        return SeotdaSession.model(s, mySeat: 0, players: Self.players(s.players), result: result)
    }

    var result: SeotdaTableModel.Result? {
        switch self {
        case .matchWon: .init(won: true, reward: 25_000)
        case .matchLost: .init(won: false, reward: nil)
        default: nil
        }
    }

    var state: Seotda.State {
        let man = Self.man
        let full = 20 * man
        func table(_ chips: [Int], dealer: Int = 0, _ prefix: [HwatuCard], _ moves: [Seotda.Move] = []) -> Seotda.State {
            let deck = prefix + Seotda.deck.filter { !prefix.contains($0) }
            var s = Seotda.start(chips: chips, ante: man, dealer: dealer, clockwise: true, deck: deck, rng: 7)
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
        case .matchWon:
            return table([full, man], [.m10Yeol, .m02Hongdan, .m10Cheongdan, .m08Pi1], [.check, .check, .check, .check])
        case .matchLost:
            return table([man, full], [.m02Hongdan, .m10Yeol, .m08Pi1, .m10Cheongdan], [.check, .check, .check, .check])
        }
    }
}
