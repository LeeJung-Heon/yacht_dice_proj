import Testing
import GameCore
@testable import YachtDice

@MainActor
struct MatgoSoundTests {
    @Test(arguments: [false, true])
    func 뒤집기_소리는_착지_때_한번_나고_사건은_앞면_전환_뒤에_반영한다(reduced: Bool) async {
        let initial = MatgoFixtureScene.deckOne.deal.model
        let target = MatgoFixtureScene.deckOne.lastDeckTarget
        var impacts: [MatgoTableModel.Event] = []
        var reflected: [MatgoTableModel.Event] = []
        var playback: MatgoPlayback!
        playback = MatgoPlayback(model: initial, onEvent: { event in
            #expect(impacts == [event])
            #expect(playback.flights.isEmpty)
            #expect(playback.model.floor.contains { $0.cards.contains(.m06Pi1) })
            if !reduced { #expect(playback.faceUp) }
            reflected.append(event)
        }, onImpact: { event in
            impacts.append(event)
            if !reduced {
                #expect(playback.landed)
                #expect(!playback.faceUp, "뒤집기 소리가 앞면 전환이 끝날 때까지 늦어진다")
                #expect(playback.flights.map(\.card) == [.m06Pi1])
            }
        })
        playback.receive(initial, reduced: reduced)
        playback.receive(target, reduced: reduced, speed: 0.02)
        await playback.waitUntilIdle()
        #expect(impacts == target.events)
        #expect(reflected == target.events)
        #expect(playback.model == target)
    }

    @Test func 사건과_좌석에_맞는_소리를_고르고_폭탄을_중복하지_않는다() {
        let cases: [(MatgoTableModel.Event, HwatuSound?)] = [
            (.played(seat: 0, cards: [.m01Pi1]), .slap),
            (.played(seat: 1, cards: [.m01Pi1]), .slap),
            (.played(seat: 0, cards: [.m01Hongdan, .m01Pi1, .m01Pi2]), .bomb),
            (.played(seat: 1, cards: [.m01Hongdan, .m01Pi1, .m01Pi2]), .bomb),
            (.played(seat: 0, cards: []), nil),
            (.flipped(seat: 1, card: .m06Pi1), .flip),
            (.captured(seat: 0, cards: [.m01Gwang, .m01Pi1]), .capture),
            (.captured(seat: 1, cards: []), nil),
            (.ppeok(seat: 0), .ppeok), (.jjok(seat: 1), .jjok),
            (.ttadak(seat: 0), .ttadak), (.sseul(seat: 1), .sweep),
            (.stolePi(from: 1, card: .m11Pi1), .steal),
            (.shake(seat: 0, cards: [.m01Hongdan, .m01Pi1, .m01Pi2]), .shake),
            (.bomb(seat: 0), nil),
            (.go(seat: 0, count: 1), .go), (.go(seat: 1, count: 4), .go),
            (.nagari(multiplier: 2), .draw)
        ]
        for (event, expected) in cases { #expect(MatgoSounds.sound(for: event) == expected) }
    }

    @Test func 내_좌석에서_본_승패와_총통을_구분하고_나가리_사건을_중복하지_않는다() {
        let win = MatgoTableModel.Result(winner: 1, points: 7, multipliers: [], totalMultiplier: 1, money: nil)
        #expect(MatgoSounds.ending(win, mySeat: 1) == [.stop, .win])
        #expect(MatgoSounds.ending(win, mySeat: 0) == [.stop, .lose])
        var chongtong = win
        chongtong.isChongtong = true
        #expect(MatgoSounds.ending(chongtong, mySeat: 1) == [.chongtong, .win])
        #expect(MatgoSounds.ending(chongtong, mySeat: 0) == [.chongtong, .lose])
        var draw = win
        draw.winner = nil
        #expect(MatgoSounds.ending(draw, mySeat: 0).isEmpty)
    }

    @Test(arguments: [false, true])
    func 움직임을_마친_사건과_판_결과를_한번씩_순서대로_알린다(reduced: Bool) async {
        let initial = MatgoFixtureScene.motionOpponent.deal.model
        var target = MatgoFixtureScene.motionOpponent.motionTarget
        target.result = .init(winner: 1, points: 7, multipliers: [], totalMultiplier: 1, money: nil)
        var output: [HwatuSound] = []
        var playback: MatgoPlayback!
        playback = MatgoPlayback(model: initial, onEvent: { event in
            #expect(playback.flights.isEmpty)
            #expect(playback.model.result == nil)
            if case .played(_, let cards) = event {
                #expect(playback.model.floor.contains { $0.cards.contains(cards[0]) })
            }
        }, onImpact: { event in
            if let sound = MatgoSounds.sound(for: event) { output.append(sound) }
        }, onResult: { result in
            #expect(playback.model.result == result)
            #expect(playback.flights.isEmpty)
            #expect(output == [.slap, .flip, .capture, .capture])
            output += MatgoSounds.ending(result, mySeat: initial.mySeat)
        })
        playback.receive(initial, reduced: reduced)
        playback.receive(target, reduced: reduced, speed: 0.02)
        var updated = target
        updated.result?.money = -7_000
        playback.receive(updated, reduced: reduced, speed: 0.02)
        await playback.waitUntilIdle()
        #expect(output == [.slap, .flip, .capture, .capture, .stop, .lose])
        #expect(playback.model == updated)
    }

    @Test func 사건이_없는_종료도_한번만_알리고_새_판에서는_다시_알린다() {
        let initial = MatgoFixtureScene.myTurn.deal.model
        var output: [HwatuSound] = []
        let playback = MatgoPlayback(model: initial, onResult: { output += MatgoSounds.ending($0, mySeat: 0) })
        var target = initial
        target.result = .init(winner: 0, points: 7, multipliers: [], totalMultiplier: 1, money: nil)
        playback.receive(target, reduced: true)
        target.result?.money = 7_000
        playback.receive(target, reduced: true)
        #expect(output == [.stop, .win])
        playback.receive(initial, reduced: true)
        target.result = .init(winner: 1, points: 10, multipliers: [], totalMultiplier: 1, money: nil, isChongtong: true)
        playback.receive(target, reduced: true)
        #expect(output == [.stop, .win, .chongtong, .lose])
    }

    @Test func 나가리_결과만_와도_소리는_한번만_난다() async {
        let initial = MatgoFixtureScene.myTurn.deal.model
        var output: [HwatuSound] = []
        let playback = MatgoPlayback(model: initial, onImpact: {
            if let sound = MatgoSounds.sound(for: $0) { output.append(sound) }
        }, onResult: { output += MatgoSounds.ending($0, mySeat: 0) })
        var target = initial
        target.result = .init(winner: nil, points: 0, multipliers: [.nagari], totalMultiplier: 2, money: nil)
        playback.receive(target, reduced: true)
        await playback.waitUntilIdle()
        playback.receive(target, reduced: true)
        #expect(output == [.draw])
    }

    @Test func 취소한_이동에서는_착지와_종료_소리가_나지_않는다() async {
        let initial = MatgoFixtureScene.motionOpponent.deal.model
        var target = MatgoFixtureScene.motionOpponent.motionTarget
        target.result = .init(winner: 0, points: 7, multipliers: [], totalMultiplier: 1, money: nil)
        var output: [HwatuSound] = []
        let playback = MatgoPlayback(model: initial, onImpact: {
            if let sound = MatgoSounds.sound(for: $0) { output.append(sound) }
        }, onResult: { output += MatgoSounds.ending($0, mySeat: 0) })
        playback.receive(target, reduced: false)
        playback.cancel()
        await playback.waitUntilIdle()
        #expect(output.isEmpty)
    }
}
