import Foundation
import GameCore

/// 맞고 엔진 상태를 판 화면 모형으로, 화면의 선택을 엔진 수로 옮긴다. 상태를 들지 않는 순수 변환이다.
enum MatgoSession {
    /// 좌석에 앉은 사람의 화면 정보. 컴퓨터는 돈이 nil이다.
    struct Seat: Equatable, Sendable {
        var name: String
        var avatarStyle: Int
        var money: Int?
    }

    /// `players`는 좌석 순서다. `pointValue`는 점당 금액(사람끼리 판)이고, nil이면 돈을 보이지 않는다(컴퓨터 대전).
    static func model(_ s: Matgo.State, mySeat: Int, players: [Seat], pointValue: Int? = nil) -> MatgoTableModel {
        let other = 1 - mySeat
        let current = Matgo.currentSeat(s)
        let isMyTurn = current == mySeat
        let playing = isMyTurn && s.phase == .play && s.drawOnly[mySeat] == 0
        let hand = s.hands[mySeat].map { card in
            MatgoTableModel.HandCard(card: card,
                                     matchesFloor: playing && s.floor.contains { $0.month == card.month },
                                     canShake: playing && Matgo.canShake(card, state: s),
                                     canBomb: playing && Matgo.canBomb(card.month, state: s))
        }
        let floor = Set(s.floor.map(\.month)).sorted().map { month in
            MatgoTableModel.FloorSlot(month: month, cards: s.floor.filter { $0.month == month }, isPpeok: s.ppeok.contains(month))
        }
        return MatgoTableModel(
            mySeat: mySeat,
            opponent: player(s, seat: other, info: players[other], current: current),
            me: player(s, seat: mySeat, info: players[mySeat], current: current),
            opponentHandCount: s.hands[other].count,
            opponentShown: s.shown[other],
            floor: floor,
            deckCount: s.deck.count,
            hand: hand,
            isMyTurn: isMyTurn,
            drawOnlyTurns: isMyTurn ? s.drawOnly[mySeat] : 0,
            prompt: prompt(s, mySeat: mySeat, pointValue: pointValue),
            events: s.events.map(event),
            secondsLeft: nil,
            nagariMultiplier: s.nagari,
            result: Matgo.result(s).map { result($0, mySeat: mySeat, pointValue: pointValue) })
    }

    /// 화면의 선택을 엔진 수로 보내는 길.
    static func actions(_ send: @escaping (Matgo.Move) -> Void, leave: @escaping () -> Void) -> MatgoTableActions {
        MatgoTableActions(play: { send(.play($0, shake: $1)) }, bomb: { send(.bomb(month: $0)) }, drawOnly: { send(.flip) },
                          chooseFloor: { send(.choose($0)) }, gukjin: { send(.gukjin(asPi: $0)) },
                          chongtong: { send(.chongtong(win: $0)) }, go: { send(.go) }, stop: { send(.stop) }, leave: leave)
    }

    private static func player(_ s: Matgo.State, seat: Int, info: Seat, current: Int?) -> MatgoTableModel.Player {
        let score = Matgo.score(s, seat: seat)
        let asPi = s.gukjinAsPi[seat]
        let cards = s.captured[seat]
        let captured = MatgoTableModel.Captured(
            gwang: cards.filter { $0.kind == .gwang },
            yeol: cards.filter { $0.kind == .yeol && !($0.isGukjin && asPi) },
            tti: cards.filter { $0.kind == .tti },
            pi: cards.filter { $0.kind == .pi || $0.kind == .ssangpi || ($0.isGukjin && asPi) },
            piCount: score.piCount,
            gukjinAsPi: asPi && cards.contains(.m09Yeol),
            sets: score.sets.compactMap { MatgoSet(rawValue: $0.rawValue) })
        return MatgoTableModel.Player(name: info.name, avatarStyle: info.avatarStyle, money: info.money, score: score.total,
                                      goCount: s.goCount[seat], isTurn: current == seat, captured: captured,
                                      shakes: s.shakes[seat] + s.bombs[seat])
    }

    private static func prompt(_ s: Matgo.State, mySeat: Int, pointValue: Int?) -> MatgoTableModel.Prompt {
        switch s.phase {
        case .chooseFloor(let seat, let played, let options) where seat == mySeat:
            return .chooseFloor(played: played, options: options)
        case .gukjin(let seat) where seat == mySeat:
            return .gukjin
        case .chongtong(let seat, let month) where seat == mySeat:
            return .chongtong(month: month)
        case .goStop(let seat) where seat == mySeat:
            let preview = Matgo.stopPreview(s, seat: mySeat)
            return .goStop(score: Matgo.score(s, seat: mySeat).total, stopPoints: preview.points,
                           stopAmount: pointValue.map { preview.points * $0 },
                           goCount: s.goCount[mySeat])
        default:
            return .none
        }
    }

    private static func event(_ e: Matgo.Event) -> MatgoTableModel.Event {
        switch e {
        case .played(let seat, let cards): .played(seat: seat, cards: cards)
        case .flipped(let seat, let card): .flipped(seat: seat, card: card)
        case .captured(let seat, let cards): .captured(seat: seat, cards: cards)
        case .ppeok(let seat, _): .ppeok(seat: seat)
        case .jjok(let seat): .jjok(seat: seat)
        case .ttadak(let seat): .ttadak(seat: seat)
        case .sseul(let seat): .sseul(seat: seat)
        case .stolePi(let from, let card): .stolePi(from: from, card: card)
        case .shake(let seat, let cards): .shake(seat: seat, cards: cards)
        case .bomb(let seat, _): .bomb(seat: seat)
        case .go(let seat, let count): .go(seat: seat, count: count)
        case .nagari(let multiplier): .nagari(multiplier: multiplier)
        }
    }

    private static func result(_ r: MatgoResult, mySeat: Int, pointValue: Int?) -> MatgoTableModel.Result {
        var badges = r.multipliers.compactMap { MatgoTableModel.Result.Multiplier(rawValue: $0.rawValue) }
        if r.goMultiplier > 1 { badges.append(.go) }
        if r.nagari > 1 { badges.append(.nagari) }
        let money = pointValue.map { r.points * $0 * (r.winner == mySeat ? 1 : -1) }
        return MatgoTableModel.Result(winner: r.winner, points: r.base + r.goAdd, multipliers: badges,
                                      totalMultiplier: r.goMultiplier * (1 << r.multipliers.count) * r.nagari,
                                      money: money, isChongtong: r.chongtong, goFactor: r.goMultiplier, nagariFactor: r.nagari)
    }
}
