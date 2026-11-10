import Foundation
import GameCore

extension AppContainer {
    /// UI 시험 전용(`-fakeSeotdaOnline`): 운영 서버 없이 Swift 엔진이 서버를 흉내 내는 4인 온라인 섯다 판을 연다.
    /// 사람 둘(나·하늘)과 컴퓨터 둘이고, 선은 정해져 있으며(내가 선, 시계 방향), 하늘과 컴퓨터 좌석은 대역 서버가 곧바로 둔다. 판돈은 1만 원이다.
    /// 사람 좌석의 보유금은 고정 값(`FixtureSeatMoneyBackend`: 나 125만 원, 하늘 8만 5천 원)이다.
    /// `-fakeRivalReactions`를 함께 주면 하늘(좌석 2)이 2초 뒤부터 6초마다 이모티콘을 보낸다.
    func openFakeSeotdaOnline(rivalReactions: Bool = AppContainer.fixtureRivalReactions, firstReaction: Duration = .seconds(2)) {
        let man = 10_000
        let server = InMemorySeotdaServer(chips: Array(repeating: 50 * man, count: 4), ante: man, house: [false, true, false, true],
                                          autoplay: [1, 2, 3])
        let (mine, theirs) = InMemoryTurnTransport.pair(uidA: "me", uidB: "rival")
        let now = Date()
        let clock = MatchClock(phase: .play, actors: [0], limitMs: 30_000, deadline: now.addingTimeInterval(30),
                               present: [true, true, true, true], seen: [now, now, now, now], started: true)
        mine.emitClock(.init(clock: clock, status: "playing", winnerSeat: nil, serverNow: now, eventCount: 1, revision: now))
        let players = [SeotdaSession.Seat(name: "나", avatarStyle: 0, isComputer: false),
                       SeotdaSession.Seat(name: "컴퓨터 1", avatarStyle: 1, isComputer: true),
                       SeotdaSession.Seat(name: "하늘", avatarStyle: 2, isComputer: false),
                       SeotdaSession.Seat(name: "컴퓨터 2", avatarStyle: 3, isComputer: true)]
        Task {
            await server.attach(mine, seat: 0)
            await server.attach(theirs, seat: 2)
            await server.deal(dealer: 0, clockwise: true)
            let id = UUID()
            let match = SeotdaOnlineMatch(matchID: id, mySeat: 0, players: players, stake: man, held: 50 * man,
                                          transport: mine, backend: await server.backend(seat: 0), groupSeats: nil, needsOpening: false,
                                          balances: balances(for: id))
            launchSeotdaOnline(match)
            if rivalReactions { playFixtureReactions(over: theirs, seat: 2, first: firstReaction) { [weak match] in match?.revision } }
        }
    }
}
