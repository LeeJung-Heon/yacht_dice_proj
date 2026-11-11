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

    @Test(arguments: [false, true])
    func 사건의_공개_순서가_나누기_이력보다_우선한다(reduced: Bool) async {
        var target = SeotdaFixtureScene.showdownWin.model
        target.events = target.events.map { event in
            if case .reveal = event { return .reveal(order: [2, 0, 1]) }
            return event
        }
        target.revealOrder = [2, 0, 1]
        var order: [Int] = []
        var playback: SeotdaPlayback!
        playback = SeotdaPlayback(model: target, onSound: { sound in
            if sound == .flip, case .reveal(let seat) = playback.cue { order.append(seat) }
        })
        playback.receive(target, reduced: reduced, speed: 0)
        await playback.waitUntilIdle()
        #expect(order == [2, 0, 1])
    }

    @Test(arguments: [SeotdaFixtureScene.onlineHouseWin, .onlineHouseRefund])
    func 컴퓨터_칩을_소멸하거나_반환한_뒤_판돈과_좌석을_맞춘다(scene: SeotdaFixtureScene) async {
        let target = scene.model
        var settlement: [String] = []
        var pots: [Int] = []
        var chips: [[Int]] = []
        var completions = 0
        var playback: SeotdaPlayback!
        playback = SeotdaPlayback(model: target, onSound: { sound in
            if ["vanished", "refunded", "sweep"].contains(sound.rawValue) {
                settlement.append(sound.rawValue)
                pots.append(playback.model.pot)
                chips.append(playback.model.seats.map(\.chips))
            }
        }, onPresented: { completions += 1 })
        playback.receive(target, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        if scene == .onlineHouseWin {
            #expect(settlement == ["sweep", "vanished"])
            #expect(pots == [90_000, 30_000])
            #expect(chips.first == [470_000, 470_000, 470_000])
        } else {
            #expect(settlement == ["refunded", "refunded", "sweep"])
            #expect(pots == [90_000, 60_000, 30_000])
            #expect(chips == [[470_000, 470_000, 470_000], [500_000, 470_000, 470_000], [500_000, 470_000, 500_000]])
        }
        #expect(playback.model == target)
        #expect(completions == 1)
    }

    @Test(arguments: [SeotdaFixtureScene.onlineHouseWin, .onlineHouseRefund])
    func 공개_안내는_승자가_받는_금액을_읽고_가운데_판돈은_정산_전까지_유지한다(scene: SeotdaFixtureScene) async {
        let target = scene.model
        var playback: SeotdaPlayback!
        var announcements = 0
        playback = SeotdaPlayback(model: target, onSound: { sound in
            if sound == .flip {
                announcements += 1
                #expect(playback.showdown?.pot == (scene == .onlineHouseWin ? 60_000 : 30_000))
                #expect(playback.model.pot == 90_000)
            }
        })
        playback.receive(target, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        #expect(announcements == 3)
    }

    @Test func 접속만_바뀌면_지난_사건과_완료_알림을_반복하지_않는다() async {
        var target = SeotdaFixtureScene.onlineMyTurn.model
        var completed = 0
        var sounds: [SeotdaSound] = []
        let playback = SeotdaPlayback(model: target, onSound: { sounds.append($0) }, onPresented: { completed += 1 })
        playback.receive(target, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        let first = sounds
        target.online?.present[2] = false
        playback.receive(target, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        #expect(completed == 1)
        #expect(sounds == first)
        #expect(playback.model.online?.present[2] == false)
    }

    /// 온라인 판을 열면 입력이 잠긴 모형(단추가 모두 꺼짐)이 먼저 오고, 서버 시각을 맞춘 뒤 같은 판이 단추만 켜져 다시 온다.
    @Test func 입력_잠금이_풀려_단추만_켜지면_나누기를_다시_재생하지_않는다() async {
        let target = SeotdaFixtureScene.onlineMyTurn.model
        #expect(target.buttons.contains(where: \.isEnabled) && target.events.contains(.dealt(seat: 0)))
        var locked = target
        locked.buttons = locked.buttons.map { var b = $0; b.isEnabled = false; return b }
        var completed = 0
        var sounds: [SeotdaSound] = []
        let playback = SeotdaPlayback(model: locked, onSound: { sounds.append($0) }, onPresented: { completed += 1 })
        playback.receive(locked, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        let first = sounds
        #expect(completed == 1 && !first.isEmpty)
        playback.receive(target, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        #expect(completed == 1, "같은 사건을 한 번 더 재생했다")
        #expect(sounds == first)
        #expect(playback.model.buttons == target.buttons, "풀린 단추가 화면에 닿지 않았다")
    }

    @Test func 나누기를_재생하는_동안_단추가_켜져도_한_번만_재생하고_끝나면_켜진_단추를_보인다() async {
        let target = SeotdaFixtureScene.onlineMyTurn.model
        var locked = target
        locked.buttons = locked.buttons.map { var b = $0; b.isEnabled = false; return b }
        var completed = 0
        let playback = SeotdaPlayback(model: locked, onSound: { _ in }, onPresented: { completed += 1 })
        playback.receive(locked, reduced: true, speed: 0.01)
        #expect(playback.isPlaying)
        playback.receive(target, reduced: true, speed: 0.01)
        await playback.waitUntilIdle()
        #expect(completed == 1)
        #expect(playback.model == target)
    }

    @Test func 여러_공개가_한_모형에_와도_각_사건의_패와_순서를_쓴다() async {
        let first = SeotdaFixtureScene.onlineHouseWin.model
        var second = SeotdaFixtureScene.onlineHouseRefund.model
        second.events = second.events.map { event in
            if case .reveal = event { return .reveal(order: [2, 1, 0]) }
            return event
        }
        second.revealOrder = [2, 1, 0]
        var target = second
        target.events = first.events + second.events
        var order: [Int] = []
        var hands: [String] = []
        var payouts: [Int] = []
        var completed = 0
        var playback: SeotdaPlayback!
        playback = SeotdaPlayback(model: target, onSound: { sound in
            if sound == .flip, case .reveal(let seat) = playback.cue {
                order.append(seat)
                hands.append(playback.showdown?.hands[seat]?.name ?? "")
                payouts.append(playback.showdown?.pot ?? -1)
            }
        }, onPresented: { completed += 1 })
        playback.receive(target, reduced: true, speed: 0)
        await playback.waitUntilIdle()
        #expect(order == [0, 1, 2, 2, 1, 0])
        #expect(hands == ["장땡", "갑오", "8끗", "갑오", "장땡", "8끗"])
        #expect(payouts == [60_000, 60_000, 60_000, 30_000, 30_000, 30_000])
        #expect(completed == 1)
        #expect(playback.model == target)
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
