import Foundation
import Testing
import GameCore
import YachtCore
import DiceTrajectory
@testable import YachtDice

@Suite("온라인 판의 판돈") @MainActor
struct OnlineStakeTests {
    private let seats: [Participant] = [.human(name: "A"), .remote(playerID: "b", name: "B")]

    @Test("판 세션과 요트 세션은 받은 판돈을 들고, 주지 않으면 없다")
    func 세션() throws {
        let (ta, _) = InMemoryTurnTransport.pair()
        let match = OnlineMatch(game: Omok.self, mode: .online(matchID: "m"), participants: seats, log: MoveLog<Omok>(), transport: ta,
                                stake: 100_000)
        #expect(match.stake == 100_000)
        #expect(OnlineMatch(game: Omok.self, mode: .online(matchID: "m"), participants: seats, log: MoveLog<Omok>(), transport: ta).stake == nil)
        let library = try TrajectoryLibrary.bundled()
        let session = GameSession(driver: LocalDriver(), stage: DiceStage(library: library),
                                  record: MatchRecord(mode: .online(matchID: "m"), participants: seats, log: MatchLog(playerCount: 2)),
                                  transport: ta, stake: 50_000)
        #expect(session.stake == 50_000)
        #expect(GameSession(driver: LocalDriver(), stage: DiceStage(library: library), log: MatchLog(playerCount: 1)).stake == nil)
    }

    @Test("서버 행으로 연 판은 행의 판돈을 들고(2인 요트도), 컴퓨터 판은 판돈이 없다")
    func 행의_판돈() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "yacht-stake-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = AppContainer(store: MatchStore(directory: directory), arguments: ["-openingNoTimeout", "-noGameCenter"])
        defer { container.returnToHub() }
        let me = UUID(), them = UUID()
        func row(_ game: String, log: Data, stake: Int?) -> MatchRow {
            var row = MatchRow(id: UUID(), code: "111111", hostUid: me, guestUid: them, hostName: "A", guestName: "B",
                               log: log, eventCount: 0, status: "playing", totals: nil, turnSeat: 0, game: game)
            row.stake = stake
            return row
        }
        #expect(container.openSupabaseMatch(row("omok", log: try MoveLog<Omok>().encoded(), stake: 50_000), localUid: me,
                                            transport: InMemoryTurnTransport.pair().0))
        guard case .playingOmok(let omok) = container.status else { Issue.record("오목이 아니다: \(container.status)"); return }
        #expect(omok.stake == 50_000)
        #expect(container.openSupabaseMatch(row("cuppong", log: try MoveLog<CupPong>.awaitingOpening().encoded(), stake: 10_000), localUid: me,
                                            transport: InMemoryTurnTransport.pair().0))
        guard case .playingCupPong(let cuppong) = container.status else { Issue.record("컵퐁이 아니다: \(container.status)"); return }
        #expect(cuppong.stake == 10_000)
        #expect(container.openSupabaseMatch(row("alkkagi", log: try MoveLog<Alkkagi>.awaitingOpening().encoded(), stake: 500_000), localUid: me,
                                            transport: InMemoryTurnTransport.pair().0))
        guard case .playingAlkkagi(let alkkagi) = container.status else { Issue.record("알까기가 아니다: \(container.status)"); return }
        #expect(alkkagi.stake == 500_000)
        #expect(container.openSupabaseMatch(row("archery", log: try MoveLog<Archery>.awaitingOpening().encoded(), stake: nil), localUid: me,
                                            transport: InMemoryTurnTransport.pair().0))
        guard case .playingArchery(let archery) = container.status else { Issue.record("활쏘기가 아니다: \(container.status)"); return }
        #expect(archery.stake == nil, "판돈 없는 판에 판돈이 생겼다")
        #expect(container.openSupabaseMatch(row("yacht", log: try MatchLog.awaitingOpening(playerCount: 2).encoded(), stake: 100_000),
                                            localUid: me, transport: InMemoryTurnTransport.pair().0))
        guard case .playing(let yacht) = container.status else { Issue.record("요트가 아니다: \(container.status)"); return }
        #expect(yacht.stake == 100_000)
        container.startOmokBot(.easy)
        guard case .playingOmok(let bot) = container.status else { Issue.record("오목이 아니다"); return }
        #expect(bot.stake == nil)
    }

    @Test("온라인 맞고 모형은 점당을 싣는다")
    func 맞고_점당() async throws {
        let server = InMemoryMatgoServer(state: Matgo.initial(Opening(firstSeat: 0, seed: 5)))
        let (mine, _) = InMemoryTurnTransport.pair()
        let players = [MatgoSession.Seat(name: "나", avatarStyle: 0, money: nil), MatgoSession.Seat(name: "상대", avatarStyle: 1, money: nil)]
        let match = MatgoOnlineMatch(matchID: UUID(), mySeat: 0, players: players, pointValue: 5_000, needsOpening: false,
                                     transport: mine, backend: await server.backend(seat: 0), pollInterval: .seconds(30))
        match.start()
        for _ in 0..<200 where match.model == nil { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(match.model?.online?.pointValue == 5_000)
        #expect(StakeRules.label(for: .matgo, stake: match.pointValue) == "점당 5,000원 · 최대 50만 원")
        match.stop()
        // 화면 시안의 고정 온라인 장면도 점당을 싣는다.
        #expect(MatgoFixtureScene.onlineMyTurn.deal.model.online?.pointValue == 1_000)
    }
}
