import Testing
import GameCore
@testable import YachtDice

struct MatgoFloorCycleTests {
    @Test func 맨_위_패부터_아래로_보내고_모든_패를_돌려_보인다() {
        let cards: [HwatuCard] = [.m03Gwang, .m03Pi1, .m03Pi2]
        #expect(MatgoFloorCycle.order(cards, tick: 0) == cards)
        #expect(MatgoFloorCycle.order(cards, tick: 1) == [.m03Pi2, .m03Gwang, .m03Pi1])
        #expect(MatgoFloorCycle.order(cards, tick: 2) == [.m03Pi1, .m03Pi2, .m03Gwang])
        #expect(MatgoFloorCycle.order(cards, tick: 3) == cards)
        #expect(MatgoFloorCycle.order(cards, tick: 3_001) == [.m03Pi2, .m03Gwang, .m03Pi1])
    }

    @Test func 빈_자리와_한_장인_자리는_그대로다() {
        for tick in [0, 1, 2, 100, Int.max] {
            #expect(MatgoFloorCycle.order([], tick: tick).isEmpty)
            #expect(MatgoFloorCycle.order([.m01Gwang], tick: tick) == [.m01Gwang])
        }
    }

    @Test func 두_장은_번갈아_보이고_같은_박자의_세_장도_빠짐없이_보인다() {
        let pair: [HwatuCard] = [.m01Gwang, .m01Hongdan]
        let triple: [HwatuCard] = [.m03Gwang, .m03Pi1, .m03Pi2]
        #expect(MatgoFloorCycle.order(pair, tick: 1) == [.m01Hongdan, .m01Gwang])
        #expect(MatgoFloorCycle.order(pair, tick: 2) == pair)
        #expect(Set((0..<6).compactMap { MatgoFloorCycle.order(triple, tick: $0).last }) == Set(triple))
        #expect(MatgoFloorCycle.order(triple, tick: 6) == triple)
    }
    @Test func 자리별로_앞뒤로_넘기고_끝에서_돌아온다() {
        var cycle = MatgoFloorCycle()
        let cards: [HwatuCard] = [.m03Gwang, .m03Pi1, .m03Pi2]
        let other: [HwatuCard] = [.m01Gwang, .m01Hongdan]
        cycle.sync([1: other, 3: cards])
        cycle.advance(month: 3, by: 1)
        #expect(cycle.order(cards, month: 3).last == .m03Pi1)
        #expect(cycle.order(other, month: 1) == other)
        cycle.advance(month: 3, by: -1)
        #expect(cycle.order(cards, month: 3) == cards)
        cycle.advance(month: 3, by: -1)
        #expect(cycle.order(cards, month: 3).last == .m03Gwang)
        cycle.advance(month: 3, by: -1)
        cycle.advance(month: 3, by: -1)
        #expect(cycle.order(cards, month: 3) == cards)
    }

    @Test func 패_구성이_바뀌거나_사라졌다_돌아오면_처음으로_돌아간다() {
        var cycle = MatgoFloorCycle()
        let cards: [HwatuCard] = [.m03Gwang, .m03Pi1, .m03Pi2]
        cycle.sync([3: cards])
        cycle.advance(month: 3, by: 1)
        cycle.sync([3: cards])
        #expect(cycle.order(cards, month: 3).last == .m03Pi1)
        let changed: [HwatuCard] = [.m03Gwang, .m03Pi1, .m03Hongdan]
        cycle.sync([3: changed])
        #expect(cycle.order(changed, month: 3) == changed)
        cycle.advance(month: 3, by: 1)
        cycle.sync([:])
        cycle.sync([3: changed])
        #expect(cycle.order(changed, month: 3) == changed)
        cycle.sync([3: [.m03Gwang]])
        cycle.advance(month: 3, by: -1)
        #expect(cycle.order([.m03Gwang], month: 3) == [.m03Gwang])
    }
}
