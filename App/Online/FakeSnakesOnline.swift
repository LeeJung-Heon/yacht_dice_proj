import Foundation
import GameCore

extension AppContainer {
    /// UI 시험 전용(`-fakeSnakesOnline`): 운영 서버 없이 Swift 엔진이 서버를 흉내 내는 4인 온라인 뱀주사위 판을 연다.
    /// 사람 둘(나·하늘)과 컴퓨터 둘이고, 맵은 구름 정글짐, 선은 정해져 있으며(내가 선, 시계 방향), 하늘과 컴퓨터 좌석은 대역 서버가 곧바로
    /// 굴린다. 씨앗은 7, 판돈은 1만 원이다. 사람 좌석의 보유금은 고정 값(`FixtureSeatMoneyBackend`: 나 125만 원, 하늘 8만 5천 원)이다.
    /// `-fakeRivalReactions`를 함께 주면 하늘(좌석 2)이 2초 뒤부터 6초마다 이모티콘을 보낸다.
    func openFakeSnakesOnline(rivalReactions: Bool = AppContainer.fixtureRivalReactions, firstReaction: Duration = .seconds(2)) {
        let server = InMemorySnakesServer(map: .gym, players: 4, bots: [false, true, false, true], seed: 7, autoplay: [1, 2, 3])
        let (mine, theirs) = InMemoryTurnTransport.pair(uidA: "me", uidB: "rival")
        let now = Date()
        let clock = MatchClock(phase: .play, actors: [0], limitMs: 30_000, deadline: now.addingTimeInterval(30),
                               present: [true, true, true, true], seen: [now, now, now, now], started: true)
        mine.emitClock(.init(clock: clock, status: "playing", winnerSeat: nil, serverNow: now, eventCount: 1, revision: now))
        let players = [SnakesSession.Seat(name: "나", isComputer: false), SnakesSession.Seat(name: "컴퓨터 1", isComputer: true),
                       SnakesSession.Seat(name: "하늘", isComputer: false), SnakesSession.Seat(name: "컴퓨터 2", isComputer: true)]
        Task {
            await server.attach(mine, seat: 0)
            await server.attach(theirs, seat: 2)
            await server.begin(first: 0, clockwise: true)
            let id = UUID()
            let match = SnakesOnlineMatch(matchID: id, mySeat: 0, players: players, stake: 10_000,
                                          transport: mine, backend: await server.backend(seat: 0), groupSeats: nil, needsOpening: false,
                                          balances: balances(for: id))
            launchSnakesOnline(match)
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-snakesLoadIncoming") {
                Task {
                    try? await Task.sleep(for: .milliseconds(900))
                    await server.timeout()
                }
            }
            #endif
            if rivalReactions { playFixtureReactions(over: theirs, seat: 2, first: firstReaction) { [weak match] in match?.revision } }
        }
    }
}
