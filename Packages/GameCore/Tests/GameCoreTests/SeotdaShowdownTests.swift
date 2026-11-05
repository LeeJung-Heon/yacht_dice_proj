import Testing
@testable import GameCore

@Suite("섯다 공개 판정")
struct SeotdaShowdownTests {
    private func h(_ a: HwatuCard, _ b: HwatuCard) -> SeotdaHand { SeotdaHand.evaluate(a, b) }
    private let gwang38 = SeotdaHand.evaluate(.m03Gwang, .m08Gwang)
    private let gwang18 = SeotdaHand.evaluate(.m01Gwang, .m08Gwang)
    private let gwang13 = SeotdaHand.evaluate(.m01Gwang, .m03Gwang)
    private let jang = SeotdaHand.evaluate(.m10Yeol, .m10Cheongdan)
    private let amhaeng = SeotdaHand.evaluate(.m04Yeol, .m07Yeol)
    private let ttaeng = SeotdaHand.evaluate(.m03Gwang, .m07Yeol)
    private let gusa = SeotdaHand.evaluate(.m04Chodan, .m09Cheongdan)
    private let meong = SeotdaHand.evaluate(.m04Yeol, .m09Yeol)

    @Test("보통 족보는 단계가 작은 쪽이 이긴다")
    func 보통() {
        #expect(SeotdaShowdown.resolve([0: jang, 1: h(.m09Yeol, .m09Cheongdan)]) == .win(seat: 0, caught: nil))
        #expect(SeotdaShowdown.resolve([0: h(.m02Yeol, .m05Chodan), 1: h(.m01Gwang, .m02Hongdan), 2: h(.m06Yeol, .m06Cheongdan)])
                == .win(seat: 2, caught: nil))
    }

    @Test("암행어사는 18·13광땡만 잡는다")
    func 암행어사() {
        #expect(SeotdaShowdown.resolve([0: gwang18, 1: amhaeng]) == .win(seat: 1, caught: .amhaengeosa))
        #expect(SeotdaShowdown.resolve([0: amhaeng, 1: gwang13]) == .win(seat: 0, caught: .amhaengeosa))
        #expect(SeotdaShowdown.resolve([0: gwang38, 1: amhaeng]) == .win(seat: 0, caught: nil))
        #expect(SeotdaShowdown.resolve([0: gwang18, 1: amhaeng, 2: jang]) == .win(seat: 1, caught: .amhaengeosa))
        // 잡을 광땡이 없으면 1끗이다.
        #expect(SeotdaShowdown.resolve([0: amhaeng, 1: h(.m01Hongdan, .m01Gwang)]) == .win(seat: 1, caught: nil))
        #expect(SeotdaShowdown.resolve([0: amhaeng, 1: h(.m02Hongdan, .m08Pi1)]) == .win(seat: 0, caught: nil))
    }

    @Test("땡잡이는 1–9땡만 잡는다")
    func 땡잡이() {
        #expect(SeotdaShowdown.resolve([0: h(.m09Yeol, .m09Cheongdan), 1: ttaeng]) == .win(seat: 1, caught: .ttaengjabi))
        #expect(SeotdaShowdown.resolve([0: ttaeng, 1: h(.m01Gwang, .m01Hongdan)]) == .win(seat: 0, caught: .ttaengjabi))
        #expect(SeotdaShowdown.resolve([0: jang, 1: ttaeng]) == .win(seat: 0, caught: nil))
        #expect(SeotdaShowdown.resolve([0: ttaeng, 1: h(.m01Hongdan, .m02Yeol)]) == .win(seat: 1, caught: nil))
    }

    @Test("구사는 남의 가장 높은 족보가 알리 이하면 재경기다")
    func 구사() {
        #expect(SeotdaShowdown.resolve([0: gusa, 1: h(.m01Gwang, .m02Yeol)]) == .rematch(seats: [0, 1], reason: .gusa))
        #expect(SeotdaShowdown.resolve([2: h(.m05Yeol, .m06Yeol), 0: gusa, 1: h(.m02Hongdan, .m03Hongdan)])
                == .rematch(seats: [0, 1, 2], reason: .gusa))
        // 남이 1땡이면 구사는 3끗으로 비교해 진다.
        #expect(SeotdaShowdown.resolve([0: gusa, 1: h(.m01Gwang, .m01Hongdan)]) == .win(seat: 1, caught: nil))
    }

    @Test("멍텅구리구사는 남의 가장 높은 족보가 9땡 이하면 재경기다")
    func 멍텅구리구사() {
        #expect(SeotdaShowdown.resolve([0: meong, 1: h(.m09Cheongdan, .m09Yeol)]) == .rematch(seats: [0, 1], reason: .gusa))
        #expect(SeotdaShowdown.resolve([0: meong, 1: jang]) == .win(seat: 1, caught: nil))
        #expect(SeotdaShowdown.resolve([0: meong, 1: gwang13]) == .win(seat: 1, caught: nil))
    }

    @Test("가장 높은 단계가 같으면 공개한 모두의 재경기다")
    func 동점() {
        #expect(SeotdaShowdown.resolve([0: h(.m02Yeol, .m05Chodan), 1: h(.m03Hongdan, .m04Chodan)])
                == .rematch(seats: [0, 1], reason: .tie))
        #expect(SeotdaShowdown.resolve([0: h(.m02Yeol, .m05Chodan), 1: h(.m03Hongdan, .m04Chodan), 3: h(.m02Hongdan, .m08Pi1)])
                == .rematch(seats: [0, 1, 3], reason: .tie))
        #expect(SeotdaShowdown.resolve([0: gwang18, 1: gwang13]) == .rematch(seats: [0, 1], reason: .tie))
    }
}
