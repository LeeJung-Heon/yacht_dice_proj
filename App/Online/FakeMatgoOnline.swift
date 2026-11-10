import Foundation
import GameCore

extension AppContainer {
    /// UI 시험 전용(`-fakeMatgoOnline`): 운영 서버 없이 Swift 엔진이 서버를 흉내 내는 온라인 맞고 판을 연다.
    /// 선은 정해져 있고(내가 선), 상대 좌석은 대역 서버가 컴퓨터로 곧바로 둔다. 점당은 1,000원이고 두 좌석의 보유금은 고정 값
    /// (`FixtureSeatMoneyBackend`: 나 125만 원, 상대 30만 원)이다.
    /// `-fakeRivalReactions`를 함께 주면 상대가 2초 뒤부터 6초마다 이모티콘을 보낸다.
    func openFakeMatgoOnline(rivalReactions: Bool = AppContainer.fixtureRivalReactions, firstReaction: Duration = .seconds(2)) {
        let server = InMemoryMatgoServer(state: Matgo.initial(Opening(firstSeat: 0, seed: 11)), autoplay: 1)
        let (mine, theirs) = InMemoryTurnTransport.pair(uidA: "me", uidB: "rival")
        let now = Date()
        let clock = MatchClock(phase: .play, actors: [0], limitMs: 90_000, deadline: now.addingTimeInterval(90),
                               present: [true, true], seen: [now, now], started: true)
        mine.emitClock(.init(clock: clock, status: "playing", winnerSeat: nil, serverNow: now, eventCount: 1, revision: now))
        let players = [MatgoSession.Seat(name: "나", avatarStyle: 0, money: nil),
                       MatgoSession.Seat(name: "상대", avatarStyle: 1, money: nil)]
        Task {
            await server.attach(mine, seat: 0)
            await server.attach(theirs, seat: 1)
            let id = UUID()
            let match = MatgoOnlineMatch(matchID: id, mySeat: 0, players: players, pointValue: 1_000, needsOpening: false,
                                         transport: mine, backend: await server.backend(seat: 0), balances: balances(for: id))
            launchMatgoOnline(match)
            if rivalReactions { playFixtureReactions(over: theirs, first: firstReaction) { [weak match] in match?.revision } }
        }
    }
}
