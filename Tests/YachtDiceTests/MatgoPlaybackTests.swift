import Testing
import GameCore
@testable import YachtDice

@MainActor
struct MatgoPlaybackTests {
    @Test func 사건마다_공개된_패와_장수만_옮긴다() {
        var frame = MatgoFixtureScene.motionOpponent.deal.model
        let target = MatgoFixtureScene.motionOpponent.motionTarget
        let played = MatgoMotionFrame.flights(target.events[0], target: target)
        #expect(played.first?.card == .m01Hongdan)
        #expect(played.first?.fallback == "opponentHand")
        #expect(played.first?.destination == "floor.1")
        MatgoMotionFrame.apply(target.events[0], to: &frame, target: target)
        #expect(frame.opponentHandCount == 9)
        #expect(frame.floor.first { $0.month == 1 }?.cards.contains(.m01Hongdan) == true)
        #expect(frame.opponent.captured.gwang.isEmpty)
        let flipped = MatgoMotionFrame.flights(target.events[1], target: target)
        #expect(flipped.first?.source == "deck" && flipped.first?.flips == true)
        MatgoMotionFrame.apply(target.events[1], to: &frame, target: target)
        #expect(frame.deckCount == target.deckCount)
        #expect(frame.floor.first { $0.month == 6 }?.cards.contains(.m06Pi1) == true)
        MatgoMotionFrame.apply(target.events[2], to: &frame, target: target)
        #expect(frame.opponent.captured.gwang == [.m01Gwang])
        #expect(frame.opponent.captured.piCount == 0)
        MatgoMotionFrame.apply(target.events[3], to: &frame, target: target)
        #expect(frame.opponent.captured == target.opponent.captured)
        #expect(frame.floor.filter { !$0.cards.isEmpty } == target.floor)
        let restored = MatgoMotionFrame.rewind(target, events: target.events)
        #expect(restored.opponentHandCount == 10)
        #expect(restored.deckCount == target.deckCount + 1)
        #expect(restored.opponent.captured.pi.isEmpty)
    }

    @Test func 좌석과_국진의_피_선택에_맞춰_도착_칸을_잡는다() {
        var target = MatgoFixtureScene.myTurn.deal.model
        target.mySeat = 1
        target.me.captured.pi = [.m09Yeol]
        target.me.captured.gukjinAsPi = true
        #expect(MatgoMotionFrame.flights(.played(seat: 1, cards: [.m01Pi1]), target: target).first?.fallback == "hand")
        #expect(MatgoMotionFrame.flights(.captured(seat: 1, cards: [.m09Yeol]), target: target).first?.destination == "pile.me.3")
        let stolen = MatgoMotionFrame.flights(.stolePi(from: 1, card: .m11Pi1), target: target).first
        #expect(stolen?.source == "pile.me.3" && stolen?.destination == "pile.opponent.3")
    }

    @Test func 새_상태가_와도_사건_순서를_보존하고_같은_사건은_반복하지_않는다() async {
        let initial = MatgoFixtureScene.motionOpponent.deal.model
        let first = MatgoFixtureScene.motionOpponent.motionTarget
        var second = first
        second.events = [.played(seat: 0, cards: [.m01Pi1]), .flipped(seat: 0, card: .m09Yeol)]
        for event in second.events { MatgoMotionFrame.apply(event, to: &second, target: first) }
        second.prompt = .gukjin
        var seen: [MatgoTableModel.Event] = []
        var playback: MatgoPlayback!
        playback = MatgoPlayback(model: initial, onEvent: { event in
            seen.append(event)
            #expect(playback.flights.isEmpty, "동작 줄이기에서 날아가는 패를 만들었다")
            #expect(playback.model.prompt == .none, "사건이 끝나기 전에 선택을 열었다")
        })
        playback.receive(initial, reduced: true)
        playback.receive(first, reduced: true)
        playback.receive(second, reduced: true)
        #expect(playback.isPlaying)
        await playback.waitUntilIdle()
        #expect(seen == first.events + second.events)
        #expect(playback.model == second && !playback.isPlaying)
        second.secondsLeft = 18
        playback.receive(second, reduced: true)
        #expect(seen.count == 6)
        #expect(playback.model.secondsLeft == 18)
    }

    @Test func 특수_배지와_피_이동도_사건_사이에_남긴다() async {
        let initial = MatgoFixtureScene.motionOpponent.deal.model
        var target = MatgoFixtureScene.motionOpponent.motionTarget
        target.events.insert(.jjok(seat: 1), at: 3)
        target.events.insert(.stolePi(from: 0, card: .m11Pi1), at: 4)
        var seen: [MatgoTableModel.Event] = []
        let playback = MatgoPlayback(model: initial, onEvent: { seen.append($0) })
        playback.receive(initial, reduced: true)
        playback.receive(target, reduced: true)
        await playback.waitUntilIdle()
        #expect(seen == target.events)
        #expect(playback.badge == nil && !playback.isPlaying)
    }

    @Test func 취소된_재생이_새_재생을_지우지_않는다() async {
        let initial = MatgoFixtureScene.motionOpponent.deal.model
        let target = MatgoFixtureScene.motionOpponent.motionTarget
        let playback = MatgoPlayback(model: initial)
        playback.receive(initial, reduced: true)
        playback.receive(target, reduced: false)
        playback.cancel()
        var next = initial
        next.events = [.played(seat: 0, cards: [.m01Pi1])]
        MatgoMotionFrame.apply(next.events[0], to: &next, target: next)
        playback.receive(next, reduced: true)
        await playback.waitUntilIdle()
        #expect(playback.model == next)
        #expect(!playback.isPlaying && playback.flights.isEmpty)
    }
}
