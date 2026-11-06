import Testing
import GameCore
@testable import YachtDice

@Suite("섯다 고정 장면")
struct SeotdaFixtureTests {
    @Test("모든 장면이 엔진으로 만들어지고 내 차례 단추는 엔진 금액과 같다", arguments: SeotdaFixtureScene.allCases)
    func 장면(scene: SeotdaFixtureScene) {
        let s = scene.state
        let model = scene.model
        #expect(model.mySeat == 0)
        #expect(model.seats.count == s.players)
        #expect(model.seats[0].name == "나" && !model.seats[0].isComputer)
        if model.isMyTurn {
            for button in model.buttons { #expect(button.amount == (button.isEnabled ? Seotda.amount(button.move, in: s) : 0)) }
        }
        #expect((model.online != nil) == scene.rawValue.hasPrefix("online-"))
    }

    @Test("장면마다 보여야 할 것이 들어 있다")
    func 내용() {
        #expect(SeotdaFixtureScene.fourMyTurn.model.seats.count == 4)
        #expect(SeotdaFixtureScene.fourMyTurn.model.isMyTurn)
        #expect(SeotdaFixtureScene.fourMyTurn.model.seats[3].isAlive == false)
        #expect(SeotdaFixtureScene.secondRound.model.myHand?.name == "18광땡")
        #expect(!SeotdaFixtureScene.opponentTurn.model.isMyTurn)
        #expect(SeotdaFixtureScene.showdownWin.model.showdown?.outcome == .win(seat: 0, caught: nil))
        #expect(SeotdaFixtureScene.showdownLose.model.showdown?.outcome == .win(seat: 1, caught: nil))
        #expect(SeotdaFixtureScene.catchAmhaeng.model.showdown?.outcome == .win(seat: 0, caught: .amhaengeosa))
        #expect(SeotdaFixtureScene.catchTtaeng.model.showdown?.outcome == .win(seat: 0, caught: .ttaengjabi))
        #expect(SeotdaFixtureScene.rematchGusa.model.showdown?.outcome == .rematch(seats: [0, 1], reason: .gusa))
        #expect(SeotdaFixtureScene.rematchGusa.model.rematch == .gusa)
        #expect(SeotdaFixtureScene.rematchTie.model.showdown?.outcome == .rematch(seats: [0, 1], reason: .tie))
        #expect(SeotdaFixtureScene.uncontested.model.events.contains(.uncontested(seat: 0)))
        #expect(SeotdaFixtureScene.uncontested.model.showdown == nil)
        let cap = SeotdaFixtureScene.cap.model
        #expect(cap.buttons.first { $0.move == .ttadang }?.amount == 10_000)
        #expect(cap.buttons.first { $0.move == .half }?.amount == 10_000)
        #expect(SeotdaFixtureScene.matchWon.model.result == .init(won: true, reward: 25_000))
        #expect(SeotdaFixtureScene.matchWon.model.events.contains(.matchOver(winner: 0)))
        #expect(SeotdaFixtureScene.matchLost.model.events.contains(.matchOver(winner: 1)))
    }

    @Test("온라인 장면 여섯은 사람과 컴퓨터가 섞인 판과 시계·자리 비움·컴퓨터 칩 사라짐·돌려받음·일어난 결과를 담는다")
    func 온라인_장면() {
        let myTurn = SeotdaFixtureScene.onlineMyTurn
        #expect(myTurn.model.seats.count == 4 && myTurn.model.isMyTurn)
        #expect(myTurn.model.seats.map(\.isComputer) == [false, true, false, true])
        #expect(myTurn.model.online?.stake == 10_000)
        #expect(myTurn.clock?.turn(0) != nil && myTurn.clock?.turn(2) == nil)
        let away = SeotdaFixtureScene.onlineAway
        #expect(away.model.online?.present[2] == false && away.clock?.away(2) != nil)
        #expect(SeotdaFixtureScene.onlineLeave.model.isMyTurn)
        #expect(SeotdaFixtureScene.onlineHouseWin.model.events.contains(.vanished(amount: 30_000)))
        #expect(SeotdaFixtureScene.onlineHouseWin.model.showdown?.outcome == .win(seat: 0, caught: nil))
        let refund = SeotdaFixtureScene.onlineHouseRefund.model
        #expect(refund.events.contains(.refunded(seat: 0, amount: 30_000)) && refund.events.contains(.refunded(seat: 2, amount: 30_000)))
        let result = SeotdaFixtureScene.onlineResult.model
        #expect(result.result == .init(won: false, reward: nil, net: -30_000))
        #expect(!result.seats[0].isSeated)
        #expect(SeotdaFixtureScene.allCases.filter { $0.rawValue.hasPrefix("online-") }.count == 6)
    }
}
