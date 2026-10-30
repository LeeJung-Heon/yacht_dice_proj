import Testing
@testable import GameCore

@Suite("맞고 차례 처리")
struct MatgoTurnTests {
    typealias F = MatgoFixture

    @Test("짝이 없으면 낸 패와 뒤집은 패가 바닥에 놓이고 상대 차례가 된다")
    func 짝_0장() {
        let s = F.play(F.state(h0: [.m01Pi1], h1: [.m05Pi1], floor: [.m02Pi1], draws: [.m03Pi1]), .play(.m01Pi1, shake: false))
        #expect(Set(s.floor) == [.m01Pi1, .m02Pi1, .m03Pi1] && s.captured[0].isEmpty)
        #expect(s.phase == .play && Matgo.currentSeat(s) == 1)
    }

    @Test("바닥 한 장과 짝이 맞으면 둘 다 가져온다")
    func 짝_1장() {
        let s = F.play(F.state(h0: [.m01Pi1], h1: [.m05Pi1], floor: [.m01Gwang, .m02Pi1], draws: [.m03Pi1]), .play(.m01Pi1, shake: false))
        #expect(Set(s.captured[0]) == [.m01Pi1, .m01Gwang] && Set(s.floor) == [.m02Pi1, .m03Pi1])
    }

    @Test("바닥 두 장의 종류가 다르면 고르게 하고 고른 패만 가져온다")
    func 짝_2장_고르기() {
        let start = F.state(h0: [.m01Pi1], h1: [.m05Pi1], floor: [.m01Gwang, .m01Pi2, .m02Pi1], draws: [.m03Pi1])
        let asked = F.play(start, .play(.m01Pi1, shake: false))
        #expect(asked.phase == .chooseFloor(seat: 0, played: .m01Pi1, options: [.m01Gwang, .m01Pi2]))
        #expect(Set(Matgo.legalMoves(asked)) == [.choose(.m01Gwang), .choose(.m01Pi2)])
        let s = F.play(asked, .choose(.m01Gwang))
        #expect(Set(s.captured[0]) == [.m01Pi1, .m01Gwang] && Set(s.floor) == [.m01Pi2, .m02Pi1, .m03Pi1])
    }

    @Test("바닥 두 장의 종류가 같으면 묻지 않는다")
    func 짝_2장_같은_종류() {
        let s = F.play(F.state(h0: [.m01Gwang], h1: [.m05Pi1], floor: [.m01Pi1, .m01Pi2, .m02Pi1], draws: [.m03Pi1]),
                       .play(.m01Gwang, shake: false))
        #expect(Set(s.captured[0]) == [.m01Gwang, .m01Pi1] && s.floor.contains(.m01Pi2))
    }

    @Test("바닥 석 장이면 넉 장을 가져오고, 뻑이 아니면 피를 가져오지 않는다")
    func 짝_3장() {
        let s = F.play(F.state(h0: [.m01Hongdan], h1: [.m05Pi2], floor: [.m01Gwang, .m01Pi1, .m01Pi2, .m02Pi1], draws: [.m03Pi1],
                               captured1: [.m05Pi1]), .play(.m01Hongdan, shake: false))
        #expect(Set(s.captured[0]) == [.m01Gwang, .m01Hongdan, .m01Pi1, .m01Pi2] && s.captured[1] == [.m05Pi1])
    }

    @Test("쪽: 바닥에 없던 월을 내고 같은 월을 뒤집으면 둘 다 가져오고 상대 피 한 장")
    func 쪽() {
        let s = F.play(F.state(h0: [.m01Pi1], h1: [.m06Pi1], floor: [.m02Pi1], draws: [.m01Pi2], captured1: [.m05Pi1]),
                       .play(.m01Pi1, shake: false))
        #expect(Set(s.captured[0]) == [.m01Pi1, .m01Pi2, .m05Pi1] && s.captured[1].isEmpty)
        #expect(s.events.contains(.jjok(seat: 0)) && s.events.contains(.stolePi(from: 1, card: .m05Pi1)))
    }

    @Test("뻑: 짝을 맞춘 뒤 같은 월을 뒤집으면 석 장이 바닥에 남고, 넉 번째로 먹으면 상대 피 한 장")
    func 뻑과_뻑_먹기() {
        let start = F.state(h0: [.m01Pi1, .m07Pi1], h1: [.m01Hongdan, .m08Pi1], floor: [.m01Gwang, .m02Pi1],
                            draws: [.m01Pi2, .m03Pi1], captured0: [.m06Pi1])
        let ppeok = F.play(start, .play(.m01Pi1, shake: false))
        #expect(Set(ppeok.floor.filter { $0.month == 1 }) == [.m01Gwang, .m01Pi1, .m01Pi2])
        #expect(ppeok.ppeok == [1] && ppeok.events.contains(.ppeok(seat: 0, month: 1)))
        let eaten = F.play(ppeok, .play(.m01Hongdan, shake: false))
        #expect(Set(eaten.captured[1]) == [.m01Gwang, .m01Hongdan, .m01Pi1, .m01Pi2, .m06Pi1])
        #expect(eaten.ppeok.isEmpty && eaten.captured[0].isEmpty)
    }

    @Test("따닥: 바닥 두 장 위에 내고 같은 월을 뒤집으면 넉 장과 상대 피 한 장")
    func 따닥() {
        let asked = F.play(F.state(h0: [.m01Pi1], h1: [.m06Pi1], floor: [.m01Gwang, .m01Pi2, .m02Pi1], draws: [.m01Hongdan],
                                   captured1: [.m05Pi1]), .play(.m01Pi1, shake: false))
        let s = F.play(asked, .choose(.m01Gwang))
        #expect(Set(s.captured[0]) == [.m01Gwang, .m01Hongdan, .m01Pi1, .m01Pi2, .m05Pi1] && s.events.contains(.ttadak(seat: 0)))
    }

    @Test("쓸: 차례 끝에 바닥이 비면 상대 피 한 장")
    func 쓸() {
        let s = F.play(F.state(h0: [.m01Pi1], h1: [.m06Pi1], floor: [.m01Gwang, .m03Gwang], draws: [.m03Pi1], captured1: [.m05Pi1]),
                       .play(.m01Pi1, shake: false))
        #expect(s.floor.isEmpty && s.events.contains(.sseul(seat: 0)) && s.captured[0].contains(.m05Pi1))
    }

    @Test("마지막 차례에는 바닥을 쓸어도 피를 가져오지 않는다")
    func 마지막_쓸() {
        let s = F.play(F.state(h0: [.m01Pi1], h1: [], floor: [.m01Gwang, .m03Gwang], draws: [.m03Pi1], lastDraws: true),
                       .play(.m01Pi1, shake: false))
        #expect(!s.events.contains(.sseul(seat: 0)))
    }

    @Test("상대 피는 일반 피부터, 없으면 쌍피, 그것도 없으면 가져오지 않는다")
    func 피_가져오기_순서() {
        func jjok(_ theirs: [HwatuCard]) -> Matgo.State {
            F.play(F.state(h0: [.m01Pi1], h1: [.m06Pi1], floor: [.m02Pi1], draws: [.m01Pi2], captured1: theirs), .play(.m01Pi1, shake: false))
        }
        #expect(jjok([.m11Ssangpi, .m05Pi1]).captured[1] == [.m11Ssangpi])
        #expect(jjok([.m11Ssangpi]).captured[1].isEmpty)
        let none = jjok([.m05Yeol])
        #expect(none.captured[1] == [.m05Yeol] && !none.events.contains { if case .stolePi = $0 { true } else { false } })
    }

    @Test("흔들기: 같은 월 석 장이고 바닥에 그 월이 없으면 흔들며 낼 수 있다")
    func 흔들기() {
        let start = F.state(h0: [.m01Gwang, .m01Pi1, .m01Pi2, .m02Pi1], h1: [.m06Pi1], floor: [.m03Pi1], draws: [.m04Pi1])
        #expect(Matgo.legalMoves(start).contains(.play(.m01Gwang, shake: true)))
        #expect(!Matgo.legalMoves(start).contains(.play(.m02Pi1, shake: true)))
        let s = F.play(start, .play(.m01Gwang, shake: true))
        #expect(Set(s.shown[0]) == [.m01Gwang, .m01Pi1, .m01Pi2] && s.shakes[0] == 1)
        let blocked = F.state(h0: [.m01Gwang, .m01Pi1, .m01Pi2], h1: [.m06Pi1], floor: [.m01Hongdan], draws: [.m04Pi1])
        #expect(!Matgo.legalMoves(blocked).contains(.play(.m01Gwang, shake: true)))
    }

    @Test("폭탄: 석 장을 한꺼번에 내 넉 장과 상대 피를 가져오고, 뒤 두 차례는 뒤집기만 한다")
    func 폭탄() {
        let start = F.state(h0: [.m01Gwang, .m01Pi1, .m01Pi2, .m02Pi1], h1: [.m07Pi1, .m07Pi2], floor: [.m01Hongdan, .m03Pi1],
                            draws: [.m04Pi1, .m05Pi1, .m06Pi1, .m09Pi1], captured1: [.m08Pi1])
        #expect(Matgo.legalMoves(start).contains(.bomb(month: 1)))
        let bombed = F.play(start, .bomb(month: 1))
        #expect(Set(bombed.captured[0]) == [.m01Gwang, .m01Hongdan, .m01Pi1, .m01Pi2, .m08Pi1])
        #expect(bombed.bombs[0] == 1 && bombed.drawOnly[0] == 2 && bombed.hands[0] == [.m02Pi1])
        let mine = F.play(bombed, .play(.m07Pi1, shake: false))
        #expect(Matgo.legalMoves(mine) == [.flip])
        let flipped = F.play(mine, .flip)
        #expect(flipped.drawOnly[0] == 1 && flipped.hands[0] == [.m02Pi1] && Matgo.currentSeat(flipped) == 1)
    }

    @Test("국진을 가져오면 열끗과 쌍피 중 고른다")
    func 국진() {
        let asked = F.play(F.state(h0: [.m09Pi1], h1: [.m06Pi1], floor: [.m09Yeol, .m02Pi1], draws: [.m03Pi1]), .play(.m09Pi1, shake: false))
        #expect(asked.phase == .gukjin(seat: 0))
        #expect(Set(Matgo.legalMoves(asked)) == [.gukjin(asPi: true), .gukjin(asPi: false)])
        let s = F.play(asked, .gukjin(asPi: true))
        #expect(s.gukjinAsPi[0] && s.phase == .play && Matgo.currentSeat(s) == 1)
    }

    @Test("7점이면 고·스톱을 묻고, 고 뒤에는 점수가 올라야 다시 묻는다")
    func 고스톱() {
        let start = F.state(h0: [.m03Hongdan, .m06Pi1, .m12Gwang], h1: [.m05Pi1, .m10Pi1], floor: [.m03Pi1, .m12Ssangpi],
                            draws: [.m04Pi1, .m02Pi1, .m11Pi1, .m09Pi1, .m08Pi1],
                            captured0: [.m01Gwang, .m03Gwang, .m08Gwang, .m11Gwang, .m01Hongdan, .m02Hongdan])
        let asked = F.play(start, .play(.m03Hongdan, shake: false))
        #expect(asked.phase == .goStop(seat: 0) && Set(Matgo.legalMoves(asked)) == [.go, .stop])
        let went = F.play(asked, .go)
        #expect(went.goCount[0] == 1 && went.goScore[0] == 7 && went.events.contains(.go(seat: 0, count: 1)))
        let same = F.play(went, .play(.m05Pi1, shake: false), .play(.m06Pi1, shake: false))
        #expect(same.phase == .play && Matgo.currentSeat(same) == 1)
        let rose = F.play(same, .play(.m10Pi1, shake: false), .play(.m12Gwang, shake: false))
        #expect(rose.phase == .goStop(seat: 0))
        let stopped = F.play(rose, .stop)
        #expect(stopped.phase == .finished(winner: 0, chongtong: false) && Matgo.outcome(stopped) == .win(seat: 0))
    }

    @Test("마지막 차례에 7점이 되면 자동으로 스톱한다")
    func 자동_스톱() {
        let s = F.play(F.state(h0: [.m03Hongdan], h1: [], floor: [.m03Pi1], draws: [.m04Pi1],
                               captured0: [.m01Gwang, .m03Gwang, .m08Gwang, .m11Gwang, .m01Hongdan, .m02Hongdan], lastDraws: true),
                       .play(.m03Hongdan, shake: false))
        #expect(s.phase == .finished(winner: 0, chongtong: false))
    }

    @Test("아무도 스톱하지 못하면 나가리로 같은 선이 다시 나누고 배수가 2배씩 8배까지 쌓인다")
    func 나가리() {
        let start = F.state(h0: [.m06Pi1], h1: [], floor: [], draws: [.m07Pi1], lastDraws: true)
        let s = F.play(start, .play(.m06Pi1, shake: false))
        #expect(s.nagari == 2 && s.dealer == 0 && s.events.contains(.nagari(multiplier: 2)))
        #expect(s.hands[0].count == 10 && s.hands[1].count == 10 && s.floor.count == 8 && s.deck.count == 20)
        #expect(s.captured.allSatisfy(\.isEmpty) && s.goCount == [0, 0])
        var capped = start
        capped.nagari = 8
        #expect(F.play(capped, .play(.m06Pi1, shake: false)).nagari == 8)
    }

    @Test("무작위 합법 수로 끝까지 두어도 늘 48장이고 판이 끝난다")
    func 무작위_판() {
        for seed in UInt32(1)...60 {
            var s = Matgo.initial(Opening(firstSeat: Int(seed % 2), seed: seed))
            var rng = UInt64(seed) &* 0x9E37_79B9_7F4A_7C15
            var steps = 0
            while Matgo.outcome(s) == nil, steps < 3000 {
                let moves = Matgo.legalMoves(s)
                #expect(!moves.isEmpty)
                rng = rng &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                s = F.play(s, moves[Int((rng >> 33) % UInt64(moves.count))])
                steps += 1
            }
            #expect(Matgo.outcome(s) != nil, "씨앗 \(seed)")
        }
    }
}

@Suite("맞고 움직임 사건")
struct MatgoMotionEventTests {
    typealias F = MatgoFixture

    @Test("낸 패·뒤집은 패·가져온 패를 일어난 순서대로 사건에 남긴다")
    func 순서() {
        let s = F.play(F.state(h0: [.m01Pi1], h1: [.m06Pi1], floor: [.m01Gwang, .m03Gwang], draws: [.m03Pi1]),
                       .play(.m01Pi1, shake: false))
        #expect(s.events == [.played(seat: 0, cards: [.m01Pi1]), .flipped(seat: 0, card: .m03Pi1),
                             .captured(seat: 0, cards: [.m01Pi1, .m01Gwang]), .captured(seat: 0, cards: [.m03Pi1, .m03Gwang]),
                             .sseul(seat: 0)])
    }

    @Test("고르기에서 멈추면 낸 패까지만 남기고, 고른 뒤 나머지를 남긴다")
    func 고르기() {
        let asked = F.play(F.state(h0: [.m01Pi1], h1: [.m06Pi1], floor: [.m01Gwang, .m01Pi2, .m02Pi1], draws: [.m03Pi1]),
                           .play(.m01Pi1, shake: false))
        #expect(asked.events == [.played(seat: 0, cards: [.m01Pi1])])
        let s = F.play(asked, .choose(.m01Gwang))
        #expect(s.events == [.flipped(seat: 0, card: .m03Pi1), .captured(seat: 0, cards: [.m01Pi1, .m01Gwang])])
    }

    @Test("폭탄은 석 장을 낸 사건으로 남는다")
    func 폭탄() {
        let s = F.play(F.state(h0: [.m01Gwang, .m01Pi1, .m01Pi2, .m02Pi1], h1: [.m07Pi1], floor: [.m01Hongdan, .m03Pi1],
                               draws: [.m04Pi1]), .bomb(month: 1))
        #expect(s.events.prefix(3) == [.played(seat: 0, cards: [.m01Gwang, .m01Pi1, .m01Pi2]), .bomb(seat: 0, month: 1),
                                       .captured(seat: 0, cards: [.m01Gwang, .m01Pi1, .m01Pi2, .m01Hongdan])])
    }
}
