import Foundation
import GameCore

/// 섯다 컴퓨터. 자기 패와 공개 정보(판돈·누적 베팅·살아 있음·올린 사람)만 보고, 남의 패와 더미는 읽지 않는다.
/// 자기 패로 한 상대를 이길 확률을 아직 보지 못한 패를 모두 세어 구한 표를 쓰고, 상대가 여럿이면 그 수만큼 거듭제곱한다.
public enum SeotdaBot {
    public static func move(for state: Seotda.State, level: BotLevel, using random: inout some RandomNumberGenerator) -> Seotda.Move {
        guard let seat = Seotda.currentSeat(state) else { return .die }
        let legal = Seotda.legalMoves(state)
        let others = state.alive.indices.filter { $0 != seat && state.alive[$0] }
        var p = pow(equity(state.hands[seat]), Double(max(1, others.count)))
        let call = Seotda.amount(.call, in: state)
        let odds = call == 0 ? 0 : Double(call) / Double(state.pot + call)
        // 숨은 정보와 상관없이 늘 두 번 뽑아 같은 씨앗이면 같은 수열을 쓴다.
        let roll = Double(random.next() % 10_000) / 10_000
        let roll2 = Double(random.next() % 10_000) / 10_000

        func pick(_ preferred: [Seotda.Move]) -> Seotda.Move {
            preferred.first(where: legal.contains) ?? legal.first(where: { $0 == .check || $0 == .call }) ?? .die
        }

        switch level {
        case .easy:
            // 패를 흐리게 보고 거의 따라간다.
            let guess = p + (roll - 0.5) * 0.5
            if call == 0 { return guess > 0.7 && roll2 < 0.25 ? pick([.ttadang, .check]) : pick([.check]) }
            if guess < 0.15 && roll2 < 0.5 { return .die }
            return guess > 0.8 && roll2 < 0.2 ? pick([.ttadang, .call]) : pick([.call])
        case .normal:
            if call == 0 { return p > 0.62 ? pick([p > 0.8 ? .half : .ttadang, .ttadang, .check]) : pick([.check]) }
            if p < odds { return .die }
            return p > 0.72 ? pick([.ttadang, .call]) : pick([.call])
        case .hard:
            // 이번 바퀴에 올린 상대가 있으면 그만큼 센 패로 보고 확률을 낮춘다.
            let raisers = others.filter { state.raised[$0] }.count
            p *= pow(0.8, Double(raisers))
            if call == 0 {
                if p > 0.55 { return pick([p > 0.75 ? .half : .ttadang, .ttadang, .check]) }
                if state.round == 2 && roll < 0.1 { return pick([.ttadang, .check]) }
                return pick([.check])
            }
            if p < odds * 0.95 { return .die }
            if p > 0.65 { return pick([p > 0.8 ? .half : .ttadang, .ttadang, .call]) }
            return pick([.call])
        }
    }

    /// 자기 패(한 장이나 두 장)로 한 상대를 이길 확률. 재경기는 반으로 센다.
    static func equity(_ cards: [HwatuCard]) -> Double {
        switch cards.count {
        case 1: firstCardEquity[cards[0]] ?? 0.5
        case 2: pairEquity[key(cards[0], cards[1])] ?? 0.5
        default: 0.5
        }
    }

    private static func key(_ a: HwatuCard, _ b: HwatuCard) -> String {
        a.rawValue < b.rawValue ? a.rawValue + "|" + b.rawValue : b.rawValue + "|" + a.rawValue
    }

    /// 두 장 190가지마다 남은 18장에서 상대 두 장 153가지를 모두 세어 구한 확률.
    static let pairEquity: [String: Double] = {
        let deck = Seotda.deck
        var table: [String: Double] = [:]
        for i in deck.indices {
            for j in deck.indices where j > i {
                let mine = SeotdaHand.evaluate(deck[i], deck[j])
                let rest = deck.filter { $0 != deck[i] && $0 != deck[j] }
                var total = 0.0, count = 0
                for a in rest.indices {
                    for b in rest.indices where b > a {
                        switch SeotdaShowdown.resolve([0: mine, 1: SeotdaHand.evaluate(rest[a], rest[b])]) {
                        case .win(let seat, _): total += seat == 0 ? 1 : 0
                        case .rematch: total += 0.5
                        }
                        count += 1
                    }
                }
                table[key(deck[i], deck[j])] = total / Double(count)
            }
        }
        return table
    }()

    /// 첫 장 하나로 본 확률. 둘째 장 19가지의 평균이다.
    static let firstCardEquity: [HwatuCard: Double] = {
        var table: [HwatuCard: Double] = [:]
        for card in Seotda.deck {
            let seconds = Seotda.deck.filter { $0 != card }
            table[card] = seconds.map { pairEquity[key(card, $0)] ?? 0.5 }.reduce(0, +) / Double(seconds.count)
        }
        return table
    }()
}
