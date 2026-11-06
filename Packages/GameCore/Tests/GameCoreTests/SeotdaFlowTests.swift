import Testing
@testable import GameCore

@Suite("섯다 판 흐름")
struct SeotdaFlowTests {
    private let man = 10_000

    private func play(_ state: Seotda.State, _ moves: Seotda.Move...) -> Seotda.State {
        moves.reduce(state) { s, m in
            #expect(Seotda.legalMoves(s).contains(m), "\(m)는 좌석 \(String(describing: Seotda.currentSeat(s)))에게 합법이어야 한다")
            return Seotda.apply(m, to: s)
        }
    }

    @Test("판 시작에 앤티를 걷고 선부터 방향대로 한 장씩 나눈다")
    func 앤티와_첫_장() {
        let s = Seotda.start(chips: [20 * man, 20 * man, 20 * man], ante: man, dealer: 1, clockwise: true,
                             deck: seotdaDeck([.m05Yeol, .m06Yeol, .m07Yeol]))
        #expect(s.hands == [[.m07Yeol], [.m05Yeol], [.m06Yeol]])
        #expect(s.pot == 3 * man)
        #expect(s.chips == [19 * man, 19 * man, 19 * man])
        #expect(s.bets == [man, man, man])
        #expect(s.deck.count == 17)
        #expect(Seotda.currentSeat(s) == 1)
        #expect(s.events.first == .ante(seats: [0, 1, 2], amount: man))
        #expect(s.events.filter { if case .dealt = $0 { true } else { false } }.count == 3)
    }

    @Test("둘째 장은 살아 있는 사람에게만 선부터 나눈다")
    func 둘째_장() {
        var s = Seotda.start(chips: [20 * man, 20 * man, 20 * man], ante: man, dealer: 1, clockwise: true,
                             deck: seotdaDeck([.m05Yeol, .m06Yeol, .m07Yeol, .m02Yeol, .m03Hongdan]))
        s = play(s, .check, .die, .check)
        #expect(s.round == 2)
        #expect(s.events.contains(.secondRound))
        #expect(s.hands == [[.m07Yeol, .m03Hongdan], [.m05Yeol, .m02Yeol], [.m06Yeol]])
        #expect(Seotda.currentSeat(s) == 1)
    }

    @Test("선이 죽으면 다음 바퀴는 방향대로 다음 살아 있는 사람부터다")
    func 선이_죽으면() {
        var s = Seotda.start(chips: [20 * man, 20 * man, 20 * man], ante: man, dealer: 0, clockwise: false,
                             deck: seotdaDeck([.m05Yeol, .m06Yeol, .m07Yeol]))
        #expect(s.hands == [[.m05Yeol], [.m07Yeol], [.m06Yeol]])  // 반시계: 0 → 2 → 1
        #expect(Seotda.currentSeat(s) == 0)
        s = play(s, .die)
        #expect(Seotda.currentSeat(s) == 2)
        s = play(s, .check, .check)
        #expect(s.round == 2)
        #expect(Seotda.currentSeat(s) == 2)
    }

    @Test("둘이서 한 사람이 죽으면 공개 없이 남은 사람이 판돈을 가져간다")
    func 혼자_남기() {
        var s = Seotda.start(chips: [20 * man, 20 * man], ante: man, dealer: 0, clockwise: true, deck: seotdaDeck([]))
        s = play(s, .ttadang, .die)
        #expect(s.events.contains(.uncontested(seat: 0)))
        #expect(s.events.contains(.won(seat: 0, pot: 4 * man)))
        #expect(!s.events.contains { if case .showdown = $0 { true } else { false } })
        #expect(s.handNumber == 2)
        #expect(s.dealer == 0)
        #expect(s.chips == [20 * man, 18 * man])  // 다음 판 앤티를 이미 냈다
        #expect(s.chips.reduce(0, +) + s.pot == 40 * man)
    }

    @Test("공개 뒤 판돈은 이긴 사람에게 가고 다음 판의 선이 된다")
    func 공개() {
        var s = Seotda.start(chips: [20 * man, 20 * man], ante: man, dealer: 0, clockwise: true,
                             deck: seotdaDeck([.m02Hongdan, .m10Yeol, .m08Pi1, .m10Cheongdan]))
        s = play(s, .check, .check, .check, .check)
        let shown = s.events.first { if case .showdown = $0 { true } else { false } }
        #expect(shown == .showdown(hands: [0: [.m02Hongdan, .m08Pi1], 1: [.m10Yeol, .m10Cheongdan]], result: .win(seat: 1, caught: nil)))
        #expect(s.events.contains(.won(seat: 1, pot: 2 * man)))
        #expect(s.dealer == 1)
        #expect(Seotda.currentSeat(s) == 1)
        #expect(s.chips == [18 * man, 20 * man])
    }

    @Test("구사 재경기는 앤티 없이 판돈을 그대로 두고 공개한 사람끼리 다시 친다")
    func 구사_재경기() {
        var s = Seotda.start(chips: [20 * man, 20 * man, 20 * man], ante: man, dealer: 0, clockwise: true,
                             deck: seotdaDeck([.m04Chodan, .m01Gwang, .m05Yeol, .m09Cheongdan, .m02Yeol]))
        s = play(s, .check, .check, .die, .check, .check)
        #expect(s.events.contains(.rematch(seats: [0, 1], reason: .gusa)))
        #expect(s.rematch == .gusa)
        #expect(s.pot == 3 * man)
        #expect(s.bets == [man, man, man])
        #expect(s.chips == [19 * man, 19 * man, 19 * man])
        #expect(s.alive == [true, true, false])
        #expect(s.hands.map(\.count) == [1, 1, 0])
        #expect(s.round == 1)
        #expect(s.handNumber == 1)
        #expect(Seotda.currentSeat(s) == 0)
    }

    @Test("판 칩이 앤티보다 적은 사람은 일어나고 혼자 남으면 경기가 끝난다")
    func 일어나기() {
        var s = Seotda.start(chips: [20 * man, man], ante: man, dealer: 0, clockwise: true,
                             deck: seotdaDeck([.m10Yeol, .m02Hongdan, .m10Cheongdan, .m08Pi1]))
        #expect(s.cap == man)
        #expect(Seotda.legalMoves(s) == [.die, .check])
        s = play(s, .check, .check, .check, .check)
        #expect(s.events.contains(.stoodUp(seat: 1)))
        #expect(s.events.contains(.matchOver(winner: 0)))
        #expect(Seotda.winner(s) == 0)
        #expect(Seotda.currentSeat(s) == nil)
        #expect(Seotda.legalMoves(s).isEmpty)
        #expect(s.chips == [21 * man, 0])
        #expect(s.pot == 0)
    }

    @Test("셋 가운데 하나가 일어나면 남은 둘이 계속 친다")
    func 셋에서_하나_일어나기() {
        var s = Seotda.start(chips: [20 * man, man, 20 * man], ante: man, dealer: 0, clockwise: true,
                             deck: seotdaDeck([.m10Yeol, .m02Hongdan, .m05Yeol, .m10Cheongdan, .m08Pi1, .m06Yeol]))
        s = play(s, .check, .check, .check, .check, .check, .check)
        #expect(s.events.contains(.stoodUp(seat: 1)))
        #expect(Seotda.winner(s) == nil)
        #expect(s.seated == [true, false, true])
        #expect(s.alive == [true, false, true])
        #expect(s.pot == 2 * man)
        #expect(Seotda.currentSeat(s) == 0)
    }

    @Test("재경기가 연달아 나도 앤티는 한 번이고 판돈·낸 돈·한도가 이어지며 칩 합이 같다")
    func 연달은_재경기도_판돈과_한도가_이어진다() {
        var s = Seotda.start(chips: [20 * man, 20 * man], ante: man, dealer: 0, clockwise: true,
                             deck: seotdaDeck([.m01Gwang, .m02Yeol, .m05Yeol, .m04Yeol]))
        var antes = s.events.filter { if case .ante = $0 { true } else { false } }.count
        s = play(s, .ttadang, .call, .check, .check)
        #expect(s.events.contains(.rematch(seats: [0, 1], reason: .tie)))
        #expect(s.pot == 6 * man && s.bets == [3 * man, 3 * man] && s.cap == 20 * man)
        // 재경기 더미는 씨앗으로 섞이므로, 둘째 동점이 나도록 재경기의 패와 더미를 정해 둔다.
        s.hands = [[.m01Gwang], [.m02Yeol]]
        s.deck = seotdaDeck([.m05Yeol, .m04Yeol]).filter { ![HwatuCard.m01Gwang, .m02Yeol].contains($0) }
        antes += s.events.filter { if case .ante = $0 { true } else { false } }.count
        s = play(s, .check, .check, .check, .check)
        #expect(s.events.contains(.rematch(seats: [0, 1], reason: .tie)))
        #expect(s.pot == 6 * man && s.bets == [3 * man, 3 * man] && s.cap == 20 * man)
        #expect(s.chips.reduce(0, +) + s.pot == 40 * man)
        s.hands = [[.m10Yeol], [.m03Hongdan]]
        s.deck = seotdaDeck([.m10Cheongdan, .m05Chodan]).filter { ![HwatuCard.m10Yeol, .m03Hongdan].contains($0) }
        antes += s.events.filter { if case .ante = $0 { true } else { false } }.count
        #expect(antes == 1)
        s = play(s, .check, .check, .check, .check)
        #expect(s.events.contains(.won(seat: 0, pot: 6 * man)))
        #expect(s.chips.reduce(0, +) + s.pot == 40 * man)
    }

    @Test("합법이 아닌 수는 상태를 바꾸지 않는다")
    func 불법() {
        let s = Seotda.start(chips: [20 * man, 20 * man], ante: man, dealer: 0, clockwise: true, deck: seotdaDeck([]))
        #expect(Seotda.apply(.call, to: s) == s)
    }

    @Test("같은 씨앗이면 같은 판이다")
    func 씨앗() {
        let a = Seotda.start(chips: [20 * man, 20 * man, 20 * man], ante: man, dealer: 2, clockwise: false, seed: 42)
        let b = Seotda.start(chips: [20 * man, 20 * man, 20 * man], ante: man, dealer: 2, clockwise: false, seed: 42)
        #expect(a == b)
        #expect(Seotda.apply(.ttadang, to: a) == Seotda.apply(.ttadang, to: b))
        #expect(Seotda.start(chips: [20 * man, 20 * man], ante: man, dealer: 0, clockwise: true, seed: 43).hands
                != Seotda.start(chips: [20 * man, 20 * man], ante: man, dealer: 0, clockwise: true, seed: 44).hands)
    }

    @Test("무작위 500경기 내내 칩 합이 보존되고 패가 겹치지 않으며 재경기도 칩 합을 지킨다")
    func 불변식() {
        var rematches = 0
        for seed in UInt64(0)..<500 {
            let players = 2 + Int(seed % 3)
            var s = Seotda.start(chips: Array(repeating: 20 * man, count: players), ante: man,
                                 dealer: Int(seed) % players, clockwise: seed % 2 == 0, seed: seed)
            let total = 20 * man * players
            var rng = seed &+ 1
            for _ in 0..<600 {
                guard Seotda.currentSeat(s) != nil else { break }
                let moves = Seotda.legalMoves(s)
                #expect(!moves.isEmpty)
                s = Seotda.apply(moves[Int(Seotda.next(&rng) % UInt64(moves.count))], to: s)
                if s.events.contains(where: { if case .rematch = $0 { true } else { false } }) { rematches += 1 }
                #expect(s.chips.reduce(0, +) + s.pot == total)
                #expect(s.chips.allSatisfy { $0 >= 0 })
                let cards = s.hands.flatMap { $0 } + s.deck
                #expect(cards.count == 20 && Set(cards).count == 20)
                #expect(s.bets.indices.allSatisfy { !s.alive[$0] || s.bets[$0] <= s.cap })
            }
        }
        #expect(rematches > 0)
    }
}
