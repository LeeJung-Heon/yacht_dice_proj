import Testing
import GameCore
@testable import YachtDice

@MainActor
struct SeotdaPlaybackTests {
    @Test(arguments: [false, true])
    func 공개한_좌석만_순서대로_펴고_판돈을_옮긴_뒤_한번_알린다(reduced: Bool) async {
        let target = SeotdaFixtureScene.showdownWin.model
        var shown: [Int] = []
        var count = 0
        var playback: SeotdaPlayback!
        playback = SeotdaPlayback(model: target, onSound: { sound in
            if [.kkeut, .named, .ttaeng, .gwang].contains(sound), case .reveal(let seat) = playback.cue {
                shown.append(seat)
                #expect(playback.revealedSeats == Set(shown))
                #expect(playback.model.pot == 90_000)
            }
        }, onPresented: { count += 1 })
        playback.receive(target, reduced: reduced, speed: 0.001)
        await playback.waitUntilIdle()
        #expect(shown == [0, 1, 2])
        #expect(count == 1)
        #expect(playback.model == target)
        #expect(playback.showdown == nil)
        #expect(!playback.isPlaying)
        playback.receive(target, reduced: reduced)
        #expect(count == 1)
    }

    @Test func 역방향_나누기를_기억하고_다이한_사람은_공개하지_않는다() async {
        var initial = SeotdaFixtureScene.fourMyTurn.model
        initial.events = [.dealt(seat: 1), .dealt(seat: 0), .dealt(seat: 3), .dealt(seat: 2)]
        var target = initial
        let hands: [Int: [HwatuCard]] = [0: [.m10Yeol, .m10Cheongdan], 1: [.m01Gwang, .m02Yeol], 2: [.m05Yeol, .m06Yeol]]
        target.events = [.showdown(hands: hands, result: .win(seat: 0, caught: nil)), .won(seat: 0, pot: 100_000)]
        target.showdown = .init(hands: hands.mapValues { .evaluate($0[0], $0[1]) }, outcome: .win(seat: 0, caught: nil), pot: 100_000)
        var shown: [Int] = []
        var playback: SeotdaPlayback!
        playback = SeotdaPlayback(model: initial, onSound: { sound in
            if [.kkeut, .named, .ttaeng, .gwang].contains(sound), case .reveal(let seat) = playback.cue { shown.append(seat) }
        })
        playback.receive(initial, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        playback.receive(target, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        #expect(shown == [1, 0, 2])
        #expect(!shown.contains(3))
    }

    @Test func 나누기_이력_없이_이어_받은_공개는_선부터_시계_방향으로_편다() async {
        // 이어 하기로 판 중간부터 받은 화면은 나누기 사건을 보지 못한다. 4인 장면의 선은 1번이다.
        var initial = SeotdaFixtureScene.fourMyTurn.model
        initial.events = []
        #expect(initial.seats.first(where: \.isDealer)?.seat == 1)
        var target = initial
        let hands: [Int: [HwatuCard]] = [0: [.m10Yeol, .m10Cheongdan], 2: [.m05Yeol, .m06Yeol], 3: [.m01Gwang, .m02Yeol]]
        target.events = [.showdown(hands: hands, result: .win(seat: 0, caught: nil)), .won(seat: 0, pot: 100_000)]
        target.showdown = .init(hands: hands.mapValues { .evaluate($0[0], $0[1]) }, outcome: .win(seat: 0, caught: nil), pot: 100_000)
        var shown: [Int] = []
        var playback: SeotdaPlayback!
        playback = SeotdaPlayback(model: initial, onSound: { sound in
            if [.kkeut, .named, .ttaeng, .gwang].contains(sound), case .reveal(let seat) = playback.cue { shown.append(seat) }
        })
        playback.receive(initial, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        playback.receive(target, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        #expect(shown == [2, 3, 0])
    }

    @Test func 잡기와_재경기는_공개_뒤에_나고_혼자_남으면_패를_안_보인다() async {
        for scene in [SeotdaFixtureScene.catchAmhaeng, .catchTtaeng, .rematchGusa, .rematchTie, .uncontested] {
            var sounds: [SeotdaSound] = []
            var playback: SeotdaPlayback!
            playback = SeotdaPlayback(model: scene.model, onSound: { sound in
                sounds.append(sound)
                if sound == .rematch { #expect(playback.model.pot == 20_000) }
                if scene == .uncontested { #expect(playback.revealedSeats.isEmpty) }
            })
            playback.receive(scene.model, reduced: true, speed: 0)
            await playback.waitUntilIdle()
            if scene == .catchAmhaeng || scene == .catchTtaeng {
                #expect(sounds.contains(.catchHand))
                #expect(sounds.firstIndex(of: .catchHand)! < sounds.firstIndex(of: .sweep)!)
            }
            if scene == .rematchGusa || scene == .rematchTie { #expect(sounds.contains(.rematch)); #expect(!sounds.contains(.sweep)) }
            if scene == .uncontested { #expect(!sounds.contains(.flip)); #expect(sounds.contains(.sweep)) }
        }
    }

    @Test func 취소_직후_새_재생을_받아도_완료를_잃지_않는다() async {
        let first = SeotdaFixtureScene.twoMyTurn.model
        let next = SeotdaFixtureScene.threeMyTurn.model
        var completions = 0
        let playback = SeotdaPlayback(model: first, onSound: { _ in }, onPresented: { completions += 1 })
        playback.receive(first, reduced: true, speed: 0)
        playback.cancel()
        playback.receive(next, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        #expect(completions == 1)
        #expect(playback.model == next)
    }

    @Test func 결과가_나중에_붙어도_옛_공개를_반복하지_않는다() async {
        var target = SeotdaFixtureScene.matchWon.model
        let result = target.result
        target.result = nil
        var completions = 0
        var flips = 0
        let playback = SeotdaPlayback(model: target, onSound: { if $0 == .flip { flips += 1 } }, onPresented: { completions += 1 })
        playback.receive(target, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        target.result = result
        playback.receive(target, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        #expect(completions == 1)
        #expect(flips == 2)
        #expect(playback.model.result == result)
    }

    @Test func 보상_갱신은_재생하지_않고_취소하면_완료를_알리지_않는다() async {
        var target = SeotdaFixtureScene.matchWon.model
        var count = 0
        var wins = 0
        let playback = SeotdaPlayback(model: target, onSound: { if $0 == .win { wins += 1 } }, onPresented: { count += 1 })
        playback.receive(target, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        target.result?.reward = 5_000
        playback.receive(target, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        #expect(count == 1)
        #expect(wins == 1)
        #expect(playback.model.result?.reward == 5_000)
        playback.receive(SeotdaFixtureScene.fourMyTurn.model, reduced: false)
        playback.cancel()
        await playback.waitUntilIdle()
        #expect(count == 1)
    }
}
