import Testing
import GameCore
@testable import YachtDice

@Suite("뱀주사위 고정 장면")
struct SnakesFixtureTests {
    private func has(_ scene: SnakesFixtureScene, _ match: (Snakes.Event) -> Bool) -> Bool { scene.model.events.contains(where: match) }

    @Test func 녹화_선택이_없거나_잘못되면_기존_장면을_유지한다() {
        for arguments in [[], ["-snakesFixtureMap"], ["-snakesFixtureMap", "unknown"],
                          ["-snakesFixtureMap", "ice", "-snakesFixtureFrom", "999"],
                          ["-snakesFixtureMap", "ice", "-snakesFixtureFrom", "invalid"]] {
            let model = SnakesFixtureScene.climb.model(arguments: arguments)
            #expect(model.map == .gym && model.seats[0].cell == 27)
            #expect(model.events.contains(.climbed(seat: 0, from: 6, to: 27)))
        }
        let wave = SnakesFixtureScene.wave.model(arguments: ["-snakesFixtureMap", "gym"])
        #expect(wave.map == .pool)
        #expect(wave.events.contains { if case .wave = $0 { true } else { false } })
    }

    @Test("장면마다 좌석 수와 차례, 팝업이 맞다")
    func 좌석_수와_차례와_팝업() {
        let four: Set<SnakesFixtureScene> = [.fourMyTurn, .stackFour, .wave, .wonFour, .rewardCapped, .onlineMyTurn, .onlineAway, .onlineLeft, .onlineLeave,
                                             .onlineResultWin, .onlineResultLost, .onlineLast]
        for scene in SnakesFixtureScene.allCases {
            let m = scene.model
            let want = four.contains(scene) ? 4 : scene == .threeMyTurn ? 3 : 2
            #expect(m.seats.count == want, "\(scene)")
            #expect(m.mySeat == 0 && m.showsIntro == scene.rawValue.hasPrefix("intro-"), "\(scene)")
            if !m.showsIntro, case .rolled? = m.events.first {} else if case .left? = m.events.first {}
            else if !m.showsIntro { Issue.record("\(scene)의 사건이 굴림으로 시작하지 않는다") }
        }
        for scene in [SnakesFixtureScene.twoMyTurn, .threeMyTurn, .fourMyTurn, .double] { #expect(scene.model.canRoll, "\(scene)") }
        #expect(!SnakesFixtureScene.opponentTurn.model.canRoll)
        let intros: [SnakesFixtureScene: Snakes.MapID] = [.introGym: .gym, .introIce: .ice, .introPool: .pool, .introWorkshop: .workshop, .introMoon: .moon]
        for (scene, map) in intros {
            #expect(scene.model.map == map && scene.model.events == [.turn(seat: 0)] && !scene.model.canRoll, "\(scene)")
        }
    }

    @Test("특수 연출 장면은 그 사건을 담는다")
    func 특수_연출_장면() {
        #expect(has(.climb) { if case .climbed = $0 { true } else { false } })
        #expect(has(.descend) { if case .descended = $0 { true } else { false } })
        #expect(has(.double) { if case .double = $0 { true } else { false } })
        #expect(has(.bounce) { if case .bounced = $0 { true } else { false } })
        #expect(SnakesFixtureScene.stackFour.model.events.contains(.stacked(cell: 5, seats: [0, 1, 2, 3])))
        #expect(has(.conveyor) { if case .conveyed = $0 { true } else { false } } && SnakesFixtureScene.conveyor.model.map == .workshop)
        #expect(has(.crater) { if case .cratered = $0 { true } else { false } } && SnakesFixtureScene.crater.model.map == .moon)
        let ice = SnakesFixtureScene.iceSlide.model.events
        let slid = ice.firstIndex { if case .iceSlid = $0 { true } else { false } }
        let down = ice.firstIndex { if case .descended = $0 { true } else { false } }
        #expect(slid != nil && down != nil && slid! < down! && SnakesFixtureScene.iceSlide.model.map == .ice)
        let wave = SnakesFixtureScene.wave.model.events
        let ended = wave.firstIndex(of: .roundEnded(round: 3))
        let push = wave.firstIndex { if case .wave = $0 { true } else { false } }
        #expect(ended != nil && push != nil && ended! < push! && SnakesFixtureScene.wave.model.map == .pool)
    }

    @Test("결과 장면의 보상과 순위")
    func 결과_장면() throws {
        let won = try #require(SnakesFixtureScene.won.model.result)
        #expect(won.won && won.reward == 5_000 && won.ranking.first == .init(seat: 0, rank: 1, cell: 100))
        let lost = try #require(SnakesFixtureScene.lost.model.result)
        #expect(!lost.won && lost.reward == nil && lost.ranking.first?.seat == 1)
        let four = try #require(SnakesFixtureScene.wonFour.model.result)
        #expect(four.won && four.reward == 15_000 && four.ranking.map(\.rank) == [1, 2, 2, 4])
        let results: Set<SnakesFixtureScene> = [.won, .lost, .wonFour, .rewardCapped, .onlineResultWin, .onlineResultLost, .onlineLast]
        for scene in SnakesFixtureScene.allCases where !results.contains(scene) { #expect(scene.model.result == nil, "\(scene)") }
    }

    @Test("온라인 장면 일곱은 이름·접속·나감·결과의 손익을 담는다")
    func 온라인_장면() throws {
        let turn = SnakesFixtureScene.onlineMyTurn.model
        #expect(turn.seats.map(\.name) == ["나", "컴퓨터 1", "하늘", "컴퓨터 2"] && turn.canRoll)
        #expect(turn.online == .init(stake: 10_000, present: [0: true, 2: true]))
        #expect(SnakesFixtureScene.onlineAway.model.online?.present[2] == false)
        let left = SnakesFixtureScene.onlineLeft.model
        #expect(left.seats[1].left && left.events == [.left(seat: 1)] && left.online != nil)
        let leave = SnakesFixtureScene.onlineLeave.model
        #expect(leave.canRoll && leave.online?.stake == 10_000 && leave.result == nil)
        let win = try #require(SnakesFixtureScene.onlineResultWin.model.result)
        #expect(win.won && win.net == 20_000 && win.reward == nil && win.ranking.first?.seat == 0)
        let lost = SnakesFixtureScene.onlineResultLost.model
        #expect(lost.seats[0].left && lost.result?.won == false && lost.result?.net == -10_000)
        let last = SnakesFixtureScene.onlineLast.model
        #expect(last.events.last == .lastStanding(seat: 0) && last.result?.won == true && last.result?.net == 10_000)
    }
}
