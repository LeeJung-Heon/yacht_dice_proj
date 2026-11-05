import Testing
@testable import GameCore

@Suite("섯다 족보")
struct SeotdaHandTests {
    private func hand(_ a: HwatuCard, _ b: HwatuCard) -> SeotdaHand { SeotdaHand.evaluate(a, b) }

    @Test("패는 1–10월 20장이다")
    func 스무장() {
        #expect(Seotda.deck.count == 20)
        #expect(Set(Seotda.deck).count == 20)
        for month in 1...10 { #expect(Seotda.deck.filter { $0.month == month }.count == 2) }
        #expect(Seotda.deck.contains(.m08Pi1))
        #expect(!Seotda.deck.contains(.m08Yeol))
    }

    @Test("광땡·땡·이름패·끗의 단계")
    func 단계() {
        #expect(hand(.m03Gwang, .m08Gwang).step == 1)
        #expect(hand(.m03Gwang, .m08Gwang).name == "38광땡")
        #expect(hand(.m01Gwang, .m08Gwang).step == 2)
        #expect(hand(.m01Gwang, .m08Gwang).name == "18광땡")
        #expect(hand(.m01Gwang, .m03Gwang).step == 2)
        #expect(hand(.m01Gwang, .m03Gwang).name == "13광땡")
        #expect(hand(.m01Hongdan, .m03Gwang).step == 24)
        #expect(hand(.m01Hongdan, .m03Gwang).name == "4끗")
        #expect(hand(.m10Yeol, .m10Cheongdan).step == 3)
        #expect(hand(.m10Yeol, .m10Cheongdan).name == "장땡")
        #expect(hand(.m09Yeol, .m09Cheongdan).step == 4)
        #expect(hand(.m09Yeol, .m09Cheongdan).name == "9땡")
        #expect(hand(.m05Yeol, .m05Chodan).step == 8)
        #expect(hand(.m01Gwang, .m01Hongdan).step == 12)
        #expect(hand(.m01Gwang, .m01Hongdan).name == "1땡")
        #expect(hand(.m01Gwang, .m02Yeol).step == 13)
        #expect(hand(.m01Gwang, .m02Yeol).name == "알리")
        #expect(hand(.m01Hongdan, .m04Chodan).step == 14)
        #expect(hand(.m01Hongdan, .m04Chodan).name == "독사")
        #expect(hand(.m01Gwang, .m09Cheongdan).step == 15)
        #expect(hand(.m01Gwang, .m09Cheongdan).name == "구삥")
        #expect(hand(.m10Yeol, .m01Hongdan).step == 16)
        #expect(hand(.m10Yeol, .m01Hongdan).name == "장삥")
        #expect(hand(.m10Cheongdan, .m04Chodan).step == 17)
        #expect(hand(.m10Cheongdan, .m04Chodan).name == "장사")
        #expect(hand(.m04Chodan, .m06Yeol).step == 18)
        #expect(hand(.m04Chodan, .m06Yeol).name == "세륙")
        #expect(hand(.m02Yeol, .m07Chodan).step == 19)
        #expect(hand(.m02Yeol, .m07Chodan).name == "갑오")
        #expect(hand(.m05Yeol, .m03Hongdan).step == 20)
        #expect(hand(.m05Yeol, .m03Hongdan).name == "8끗")
        #expect(hand(.m02Hongdan, .m08Pi1).step == 28)
        #expect(hand(.m02Hongdan, .m08Pi1).name == "망통")
        #expect(hand(.m02Hongdan, .m08Pi1).special == nil)
    }

    @Test("특수패는 이름과 밑 단계를 함께 든다")
    func 특수패() {
        let amhaeng = hand(.m04Yeol, .m07Yeol)
        #expect(amhaeng.special == .amhaengeosa)
        #expect(amhaeng.name == "암행어사")
        #expect(amhaeng.step == 27)
        let ttaeng = hand(.m03Gwang, .m07Yeol)
        #expect(ttaeng.special == .ttaengjabi)
        #expect(ttaeng.name == "땡잡이")
        #expect(ttaeng.step == 28)
        let gusa = hand(.m04Chodan, .m09Yeol)
        #expect(gusa.special == .gusa)
        #expect(gusa.name == "구사")
        #expect(gusa.step == 25)
        #expect(hand(.m04Yeol, .m09Cheongdan).special == .gusa)
        #expect(hand(.m04Chodan, .m09Cheongdan).special == .gusa)
        let meong = hand(.m04Yeol, .m09Yeol)
        #expect(meong.special == .meongteongguriGusa)
        #expect(meong.name == "멍텅구리구사")
        #expect(meong.step == 25)
        // 열끗이 아닌 4·7과 광이 아닌 3·7은 보통 끗이다.
        #expect(hand(.m04Chodan, .m07Yeol).special == nil)
        #expect(hand(.m04Chodan, .m07Yeol).name == "1끗")
        #expect(hand(.m03Hongdan, .m07Yeol).special == nil)
        #expect(hand(.m03Hongdan, .m07Yeol).name == "망통")
    }

    @Test("스무 장의 모든 두 장 조합이 1–28단계이고 순서와 상관없다")
    func 모든_조합() {
        let deck = Seotda.deck
        var count = 0
        for i in 0..<deck.count {
            for j in (i + 1)..<deck.count {
                let a = hand(deck[i], deck[j]), b = hand(deck[j], deck[i])
                #expect(a == b)
                #expect((1...28).contains(a.step))
                if a.step <= 2 { #expect(deck[i].kind == .gwang && deck[j].kind == .gwang) }
                count += 1
            }
        }
        #expect(count == 190)
    }

    @Test("사다리는 28단계 대표 이름이다")
    func 사다리() {
        #expect(SeotdaHand.ladder.count == 28)
        #expect(SeotdaHand.ladder.map(\.step) == Array(1...28))
        #expect(SeotdaHand.ladder.first?.name == "38광땡")
        #expect(SeotdaHand.ladder[1].name == "18·13광땡")
        #expect(SeotdaHand.ladder.last?.name == "망통")
    }
}
