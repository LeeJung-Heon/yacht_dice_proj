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
