import Testing
@testable import GameCore

/// 앞쪽 패를 정하고 나머지는 20장 순서대로 채운 더미.
func seotdaDeck(_ prefix: [HwatuCard]) -> [HwatuCard] {
    prefix + Seotda.deck.filter { !prefix.contains($0) }
}

@Suite("섯다 베팅")
struct SeotdaBettingTests {
    private let man = 10_000

    private func table(_ chips: [Int], dealer: Int = 0, clockwise: Bool = true) -> Seotda.State {
        Seotda.start(chips: chips, ante: man, dealer: dealer, clockwise: clockwise, deck: seotdaDeck([]))
    }

    private func play(_ state: Seotda.State, _ moves: Seotda.Move...) -> Seotda.State {
        moves.reduce(state) { s, m in
            #expect(Seotda.legalMoves(s).contains(m), "\(m)는 좌석 \(String(describing: Seotda.currentSeat(s)))에게 합법이어야 한다")
            return Seotda.apply(m, to: s)
        }
    }

    @Test("단추 금액은 콜·따당·하프 규칙대로이고 만 원 단위로 올림한다")
    func 금액() {
        var s = table([20 * man, 20 * man, 20 * man])
        #expect(s.pot == 3 * man)
        #expect(Seotda.amount(.ttadang, in: s) == 2 * man)
        #expect(Seotda.amount(.half, in: s) == 2 * man) // 3만의 절반 1만 5천을 올림
        s = play(s, .ttadang)
        #expect(s.pot == 5 * man)
        #expect(Seotda.currentSeat(s) == 1)
        #expect(Seotda.amount(.call, in: s) == 2 * man)
        #expect(Seotda.amount(.ttadang, in: s) == 4 * man)
        #expect(Seotda.amount(.half, in: s) == 6 * man) // 콜 2만 + (5만 + 2만)/2 = 3만 5천을 올린 4만
    }

    @Test("아무도 걸지 않았으면 체크할 수 있고 따당은 앤티의 두 배다")
    func 체크() {
        let s = table([20 * man, 20 * man])
        #expect(Seotda.legalMoves(s) == [.die, .check, .ttadang, .half])
        #expect(Seotda.amount(.check, in: s) == 0)
        #expect(Seotda.amount(.die, in: s) == 0)
    }

    @Test("한 바퀴에 한 사람은 한 번만 올린다")
    func 한번만() {
        let s = play(table([20 * man, 20 * man]), .ttadang, .ttadang)
        #expect(Seotda.currentSeat(s) == 0)
        #expect(Seotda.legalMoves(s) == [.die, .call])
        #expect(Seotda.amount(.call, in: s) == 2 * man)
    }

    @Test("올린 뒤에는 이미 고른 사람도 다시 고른다")
    func 다시_고르기() {
        let s = play(table([20 * man, 20 * man, 20 * man]), .check, .check, .ttadang)
        #expect(Seotda.currentSeat(s) == 0)
        #expect(s.round == 1)
        #expect(Seotda.amount(.call, in: s) == 2 * man)
    }

    @Test("한도에 닿은 사람이 있어도 금액이 한도로 잘리고 바퀴가 끝난다")
    func 한도() {
        var s = table([20 * man, 5 * man, 20 * man])
        #expect(s.cap == 5 * man)
        s = play(s, .half)                                  // 좌석 0: 2만
        #expect(Seotda.amount(.half, in: s) == 4 * man)     // 6만이지만 한도(5만 − 앤티 1만)로 잘린다
        s = play(s, .half, .call)                           // 좌석 1: 4만, 좌석 2: 4만
        #expect(Seotda.legalMoves(s) == [.die, .call])      // 좌석 0은 이미 올렸다
        s = play(s, .call)
        #expect(s.round == 2)
        #expect(s.bets == [5 * man, 5 * man, 5 * man])
        #expect(s.hands.allSatisfy { $0.count == 2 })
        #expect(Seotda.legalMoves(s) == [.die, .check])    // 모두 한도라 올릴 수 없다
        s = play(s, .check, .check, .check)
        #expect(s.handNumber == 2 || s.rematch != nil)
    }
}
