import Foundation
import Testing
import GameCore
@testable import YachtDice

@Suite("나가기 금액") @MainActor
struct LeaveTermsTests {
    private let man = 10_000

    private func until(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<300 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    /// 세 사람이 30만·30만·12만 원으로 앉아 나눈 판. 이번 손의 상한은 가장 적은 판 칩인 12만 원이다.
    private func view() -> SeotdaWire.View {
        SeotdaWire.view(Seotda.start(chips: [30 * man, 30 * man, 12 * man], ante: man, dealer: 0, clockwise: true, seed: 3))
    }

    @Test("섯다: 살아 있으면 이번 손의 상한까지 더 내고 남은 판 칩을 돌려받는다")
    func 섯다_살아_있을_때() {
        let v = view()
        #expect(v.cap == 12 * man && v.bets[0] == man && v.chips[0] == 29 * man)
        let terms = SeotdaSession.leaveTerms(v, seat: 0)
        #expect(terms.cost == 11 * man && terms.returned == 18 * man)
        // 상한이 가장 적은 사람은 가진 판 칩을 모두 낸다.
        let short = SeotdaSession.leaveTerms(v, seat: 2)
        #expect(short.cost == 11 * man && short.returned == 0)
    }

    @Test("섯다: 이미 다이했거나 일어났으면 더 내지 않는다")
    func 섯다_다이한_뒤() {
        var v = view()
        v.alive[0] = false
        #expect(SeotdaSession.leaveTerms(v, seat: 0).cost == 0 && SeotdaSession.leaveTerms(v, seat: 0).returned == 29 * man)
        v.alive[0] = true
        v.seated[0] = false
        #expect(SeotdaSession.leaveTerms(v, seat: 0).cost == 0)
        // 이미 상한까지 냈으면 더 낼 것이 없다.
        v.seated[0] = true
        v.bets[0] = v.cap
        v.chips[0] = 18 * man
        #expect(SeotdaSession.leaveTerms(v, seat: 0).cost == 0 && SeotdaSession.leaveTerms(v, seat: 0).returned == 18 * man)
    }

    @Test("섯다 온라인 모형은 지금 나가면 더 내는 돈과 돌려받을 판 칩, 그 문구를 싣는다")
    func 섯다_모형() async throws {
        let server = InMemorySeotdaServer(chips: [30 * man, 12 * man], ante: man, house: [false, false])
        await server.deal(dealer: 0, clockwise: true)
        let (mine, _) = InMemoryTurnTransport.pair()
        let players = [SeotdaSession.Seat(name: "나", avatarStyle: 0, isComputer: false),
                       SeotdaSession.Seat(name: "하늘", avatarStyle: 1, isComputer: false)]
        let match = SeotdaOnlineMatch(matchID: UUID(), mySeat: 0, players: players, stake: man, held: 30 * man, transport: mine,
                                      backend: await server.backend(seat: 0), groupSeats: nil, needsOpening: false, pollInterval: .seconds(30))
        match.start()
        await until { match.model != nil }
        let online = try #require(match.model?.online)
        #expect(online.leaveCost == 11 * man && online.leaveReturn == 18 * man)
        #expect(online.leaveText == "지금 나가면 이번 판 상한까지 🪙 11만 원을 더 낸다")
        match.stop()
        #expect(SeotdaTableModel.Online(stake: man, present: [:], held: 30 * man).leaveText == nil)
    }

    @Test("섯다 고정 장면의 나가기 값은 더 내는 돈과 돌려받을 판 칩이 지금 판 칩과 맞는다")
    func 섯다_고정_장면() throws {
        let model = SeotdaFixtureScene.onlineLeave.model
        let online = try #require(model.online)
        #expect(online.leaveCost > 0 && online.leaveCost + online.leaveReturn == model.seats[model.mySeat].chips)
    }
}
