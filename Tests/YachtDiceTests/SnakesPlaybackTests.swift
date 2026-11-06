import Testing
import GameCore
@testable import YachtDice

@MainActor
struct SnakesPlaybackTests {
    @Test(arguments: SnakesFixtureScene.allCases, [false, true])
    func 모든_장면은_사건_소리_순서를_지키고_최종_칸에서_한번_알린다(scene: SnakesFixtureScene, reduced: Bool) async {
        let target = scene.model
        var sounds: [SnakesSound] = [], count = 0
        let playback = SnakesPlayback(model: target, onSound: { sounds.append($0) }, onPresented: { count += 1 })
        playback.receive(target, reduced: reduced, speed: 0)
        await playback.waitUntilIdle()
        #expect(playback.model == target)
        #expect(!playback.isPlaying)
        #expect(count == 1)
        #expect(sounds == target.events.flatMap { SnakesSounds.sounds(for: $0, map: target.map, mySeat: target.mySeat) })
        playback.receive(target, reduced: reduced, speed: 0)
        await playback.waitUntilIdle()
        #expect(count == 1)
    }

    @Test func 고정_장면은_굴리기_전_칸으로_되감는다() {
        for (scene, expected) in [(SnakesFixtureScene.climb, 1), (.descend, 25), (.bounce, 99), (.iceSlide, 24), (.crater, 30)] {
            let playback = SnakesPlayback(model: scene.model, onSound: { _ in })
            #expect(playback.model.seats[0].cell == expected)
            #expect(playback.model.result == nil)
        }
        let wave = SnakesPlayback(model: SnakesFixtureScene.wave.model, onSound: { _ in })
        #expect(wave.model.seats.map(\.cell) == [24, 39, 68, 45])
    }

    @Test func 동작_줄이기에서도_사건_길이만큼_기다린_뒤에_알려_소리가_밀리지_않는다() async throws {
        let target = SnakesFixtureScene.climb.model
        let total = target.events.map { SnakesPlayback.duration($0, map: target.map) }.reduce(0, +)
        var presented: ContinuousClock.Instant?
        let playback = SnakesPlayback(model: target, onSound: { _ in }, onPresented: { presented = .now })
        let start = ContinuousClock.now
        playback.receive(target, reduced: true, speed: 0.25)
        await playback.waitUntilIdle()
        let at = try #require(presented)
        #expect(start.duration(to: at) >= .seconds(total * 0.25 * 0.9))
        #expect(playback.model.seats[0].cell == 27)
    }

    @Test func 같은_결과의_연속_굴림도_두_번_재생한다() async {
        let players = SnakesFixtureScene.players(2)
        var s = Snakes.start(map: .gym, players: 2, first: 0, clockwise: true, seed: 1)
        s.positions = [97, 1]
        let first = Snakes.apply(Snakes.Dice(3, 3), to: s), second = Snakes.apply(Snakes.Dice(3, 3), to: first)
        var count = 0
        let playback = SnakesPlayback(model: SnakesSession.model(s, mySeat: 0, players: players, introSeen: true, result: nil),
                                      onSound: { _ in }, onPresented: { count += 1 })
        for state in [first, second] {
            playback.receive(SnakesSession.model(state, mySeat: 0, players: players, introSeen: true, result: nil), reduced: true, speed: 0)
            await playback.waitUntilIdle()
        }
        #expect(count == 2)
    }

    @Test func 보상만_바뀌면_이김을_다시_재생하지_않는다() async {
        var target = SnakesFixtureScene.won.model
        target.result?.reward = nil
        var count = 0
        let playback = SnakesPlayback(model: target, onSound: { _ in }, onPresented: { count += 1 })
        playback.receive(target, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        target.result?.reward = 5_000
        playback.receive(target, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        #expect(playback.model.result?.reward == 5_000)
        #expect(count == 1)
    }

    @Test func 구십팔칸에서_왕복한_장면도_출발칸을_복원한다() {
        var state = Snakes.start(map: .gym,players: 2,first: 0,clockwise: true,seed: 11)
        state.positions = [98,40]
        state = Snakes.apply(.init(2,2),to: state)
        let target = SnakesSession.model(state,mySeat: 0,players: SnakesFixtureScene.players(2),introSeen: true,result: nil)
        let playback = SnakesPlayback(model: target,onSound: { _ in })
        #expect(playback.model.seats[0].cell == 98)
    }

    @Test func 완료_콜백에서_들어온_다음_사건도_한번씩_재생한다() async {
        let first = SnakesFixtureScene.climb.model, second = SnakesFixtureScene.descend.model
        var count = 0
        var playback: SnakesPlayback!
        playback = SnakesPlayback(model: first,onSound: { _ in },onPresented: {
            count += 1
            if count == 1 { playback.receive(second,reduced: true,speed: 0) }
        })
        playback.receive(first,reduced: true,speed: 0)
        await playback.waitUntilIdle()
        #expect(count == 2)
        #expect(playback.model == second)
    }

    @Test func 취소한_재생은_완료를_알리지_않고_다시_받을_수_있다() async {
        let target = SnakesFixtureScene.climb.model
        var count = 0
        let playback = SnakesPlayback(model: target, onSound: { _ in }, onPresented: { count += 1 })
        playback.receive(target, reduced: false)
        playback.cancel()
        await playback.waitUntilIdle()
        #expect(count == 0)
        playback.receive(target, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        #expect(count == 1)
    }
}
