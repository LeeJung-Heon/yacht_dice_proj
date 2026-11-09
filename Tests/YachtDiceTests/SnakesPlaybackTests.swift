import Testing
import GameCore
@testable import YachtDice

@MainActor
struct SnakesPlaybackTests {
    @Test func 나가기_장면은_말을_복원해_재생하고_끝나면_판에서_뺀다() async {
        let target = SnakesFixtureScene.onlineLeft.model
        let playback = SnakesPlayback(model: target, onSound: { _ in })
        #expect(playback.model.seats[1].left == false)
        let stage = SnakesBoardStage(map: target.map, seats: playback.model.seats)
        stage.update(model: playback.model, motion: .init(id: 1, event: .left(seat: 1), progress: 0.5))
        #expect((stage.tokens[1]?.scale.x ?? 1) < 1)
        playback.receive(target, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        stage.update(model: playback.model, motion: nil)
        #expect(stage.tokens[1]?.isEnabled == false)
        #expect(stage.tokens[0]?.isEnabled == true)
    }

    @Test func 혼자_남은_이김과_백칸의_이김은_같은_말_연출이다() {
        let model = SnakesFixtureScene.onlineLast.model
        let stage = SnakesBoardStage(map: model.map, seats: model.seats)
        stage.update(model: model, motion: .init(id: 1, event: .won(seat: 0), progress: 0.5))
        let won = stage.tokens[0]!.transform
        #expect(won.scale.x > 1)
        stage.update(model: model, motion: .init(id: 2, event: .lastStanding(seat: 0), progress: 0.5))
        #expect(stage.tokens[0]!.transform == won)
    }

    @Test(arguments: [false, true])
    func 한_쓰기의_여러_굴림은_순서대로_재생하고_한번만_알린다(reduced: Bool) async {
        var target = SnakesFixtureScene.onlineMyTurn.model
        target.seats[0].cell = 7; target.seats[1].cell = 9
        target.events = [.rolled(seat: 0, dice: .init(1, 2)), .walked(seat: 0, path: [5, 6, 7]),
                         .turn(seat: 1), .rolled(seat: 1, dice: .init(2, 3)), .walked(seat: 1, path: [5, 6, 7, 8, 9]), .turn(seat: 2)]
        var sounds: [SnakesSound] = [], count = 0
        let playback = SnakesPlayback(model: target, onSound: { sounds.append($0) }, onPresented: { count += 1 })
        let start = ContinuousClock.now
        playback.receive(target, reduced: reduced, speed: 0.05)
        await playback.waitUntilIdle()
        #expect(sounds == [.rollA, .land, .gymStep, .gymStep, .gymStep, .rollA, .land,
                           .gymStep, .gymStep, .gymStep, .gymStep, .gymStep])
        #expect(count == 1)
        #expect(playback.model.seats.map(\.cell) == [7, 9, 33, 50])
        #expect(start.duration(to: .now) >= .seconds(2.72 * 0.05 * 0.9))
    }

    @Test func 접속과_정산만_바뀌면_같은_굴림을_다시_재생하지_않는다() async {
        var target = SnakesFixtureScene.onlineMyTurn.model
        var count = 0
        let playback = SnakesPlayback(model: target, onSound: { _ in }, onPresented: { count += 1 })
        playback.receive(target, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        target.online?.present[2] = false
        target.canRoll = false
        playback.receive(target, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        #expect(count == 1)
        #expect(playback.model.online?.present[2] == false)
        #expect(playback.model.result == nil)
    }

    @Test func 끝난_사건만_오면_정산_결과가_올_때까지_결과를_만들지_않는다() async {
        let settled = SnakesFixtureScene.onlineResultWin.model
        var pending = settled
        pending.result = nil
        var count = 0
        let playback = SnakesPlayback(model: pending, onSound: { _ in }, onPresented: { count += 1 })
        playback.receive(pending, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        #expect(playback.model.result == nil)
        playback.receive(settled, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        #expect(playback.model.result?.net == 20_000)
        #expect(count == 1)
    }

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

    /// 물놀이장 세 좌석 판에서 파도만 친 굴림의 모형. `positions`는 파도 뒤 칸이다.
    private func waveModel(positions: [Int], pushes: [Snakes.Push]) -> SnakesTableModel {
        var s = Snakes.start(map: .pool, players: 3, first: 0, clockwise: true, seed: 1)
        s.positions = positions
        s.events = [.wave(pushes: pushes)]
        let players = (0..<3).map { SnakesSession.Seat(name: "\($0)", isComputer: $0 != 0) }
        return SnakesSession.model(s, mySeat: 0, players: players, introSeen: true, result: nil)
    }

    @Test("파도에 밀려 다른 말과 새로 겹치면 겹침 소리를 낸다")
    func 파도로_새로_겹치면_겹침_소리를_낸다() async {
        var sounds: [SnakesSound] = []
        let target = waveModel(positions: [25, 25, 40], pushes: [.init(seat: 0, from: 20, to: 25)])
        let playback = SnakesPlayback(model: target, onSound: { sounds.append($0) })
        playback.receive(target, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        #expect(sounds.filter { $0 == .stack }.count == 1)
        #expect(playback.model.seats.map(\.cell) == [25, 25, 40])
    }

    @Test("이미 함께 서 있던 말들이 함께 밀리면 새 겹침이 아니다")
    func 함께_밀린_말은_새_겹침이_아니다() async {
        var sounds: [SnakesSound] = []
        let target = waveModel(positions: [25, 25, 40], pushes: [.init(seat: 0, from: 20, to: 25), .init(seat: 1, from: 20, to: 25)])
        let playback = SnakesPlayback(model: target, onSound: { sounds.append($0) })
        playback.receive(target, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        #expect(!sounds.contains(.stack))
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
