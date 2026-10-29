import Foundation
import GameCore

/// UI 시험의 고정 토너먼트. `-fakeRoom tournament`의 고정 대기실(나 0·상대 1·컴퓨터 2, 시험이 좌석 3에 컴퓨터를 앉힌다)을
/// 시작하면 판돈 10만·사람 둘(상금 20만)·대진 [2,3,0,1]의 토너먼트가 열린다. 준결승 A는 컴퓨터끼리라 서버가 바로 정했고,
/// B는 나 대 상대다. `-fakeTournamentFlow semifinal|eliminated|final|champion`이 시작 뒤의 상태를 고른다.
@MainActor
final class FixtureTournamentBackend: TournamentBackend {
    enum Flow: String { case semifinal, eliminated, final, champion }
    static let tournamentID = UUID(uuidString: "40000000-0000-4000-8000-000000000018")!
    static let semiB = UUID(uuidString: "40000000-0000-4000-8000-00000000000b")!
    static let finalID = UUID(uuidString: "40000000-0000-4000-8000-0000000000ff")!
    let flow: Flow
    private let game: String

    init(arguments: [String], game: String = "archery") {
        flow = Self.flow(in: arguments)
        self.game = game
    }

    static func flow(in arguments: [String]) -> Flow {
        guard let index = arguments.firstIndex(of: "-fakeTournamentFlow"), arguments.indices.contains(index + 1) else { return .semifinal }
        return Flow(rawValue: arguments[index + 1]) ?? .semifinal
    }

    private static let entrants = [
        TournamentEntrant(seat: 0, uid: FixtureRoomBackend.me, name: "나#0001", avatarStyle: 0, bot: nil),
        TournamentEntrant(seat: 1, uid: FixtureRoomBackend.other, name: "상대#0007", avatarStyle: 1, bot: nil),
        TournamentEntrant(seat: 2, uid: nil, name: "컴퓨터 (보통)", avatarStyle: nil, bot: "normal"),
        TournamentEntrant(seat: 3, uid: nil, name: "컴퓨터 (보통)", avatarStyle: nil, bot: "normal"),
    ]

    static func state(_ flow: Flow, game: String = "archery") -> TournamentState {
        let semiA = TournamentGame(players: [2, 3], match: nil, winner: 2, how: .random)
        let open = TournamentGame(players: [0, 1], match: semiB, winner: nil, how: nil)
        let games: [TournamentGame], stage: TournamentState.Stage
        var champion: Int? = nil
        var money = TournamentMoney(state: .held, amount: nil, balanceAfter: nil)
        switch flow {
        case .semifinal:
            games = [semiA, open, TournamentGame(players: [nil, nil], match: nil, winner: nil, how: nil)]
            stage = .semifinals
        case .eliminated:
            games = [semiA, TournamentGame(players: [0, 1], match: semiB, winner: 1, how: .played),
                     TournamentGame(players: [1, 2], match: finalID, winner: nil, how: nil)]
            stage = .final
        case .final:
            games = [semiA, TournamentGame(players: [0, 1], match: semiB, winner: 0, how: .played),
                     TournamentGame(players: [0, 2], match: finalID, winner: nil, how: nil)]
            stage = .final
        case .champion:
            games = [semiA, TournamentGame(players: [0, 1], match: semiB, winner: 0, how: .played),
                     TournamentGame(players: [0, 2], match: finalID, winner: 0, how: .played)]
            stage = .finished
            champion = 0
            money = TournamentMoney(state: .settled, amount: 100_000, balanceAfter: 420_000)
        }
        return TournamentState(id: tournamentID, roomId: FixtureRoomBackend.roomID, game: game, stake: 100_000, pot: 200_000, stage: stage,
                               bracket: [2, 3, 0, 1], entrants: entrants, games: games, champion: champion, money: money)
    }

    /// 고정 대진 판 행. 준결승 B는 나 대 상대, 결승은 결승 진출자 대 컴퓨터(손님 좌석)다.
    static func row(_ id: UUID, flow: Flow, game: String = "archery") -> MatchRow? {
        let state = state(flow, game: game)
        guard let index = state.games.firstIndex(where: { $0.match == id }) else { return nil }
        let players = state.games[index].players.compactMap { $0 }.compactMap { seat in entrants.first { $0.seat == seat } }
        guard players.count == 2, let host = players[0].uid, let log = try? initialLog(game) else { return nil }
        var row = MatchRow(id: id, code: "000000", hostUid: host, guestUid: players[1].uid, hostName: players[0].name, guestName: players[1].name,
                           log: log, eventCount: 0, status: "playing", totals: nil, game: game, roomId: FixtureRoomBackend.roomID)
        row.guestBot = players[1].bot
        row.tournamentId = tournamentID
        row.bracketGame = index
        return row
    }

    private static func initialLog(_ game: String) throws -> Data {
        switch game {
        case Omok.id: try MoveLog<Omok>.awaitingOpening().encoded()
        case Alkkagi.id: try MoveLog<Alkkagi>.awaitingOpening().encoded()
        default: try MoveLog<Archery>.awaitingOpening().encoded()
        }
    }

    func tournamentState(_ id: UUID) async throws -> TournamentState { Self.state(flow, game: game) }

    func match(_ id: UUID) async throws -> MatchRow {
        guard let row = Self.row(id, flow: flow, game: game) else { throw SupabaseService.ServiceError.roomNotFound }
        return row
    }

    func cheerChannel(_ id: UUID) -> any TournamentCheerChannel { FixtureCheerChannel() }
}

/// 고정 응원 채널. 보낸 반응은 버리고 받을 반응도 없다.
final class FixtureCheerChannel: TournamentCheerChannel, @unchecked Sendable {
    let cheers: AsyncStream<TournamentCheer>
    private let continuation: AsyncStream<TournamentCheer>.Continuation
    init() {
        var c: AsyncStream<TournamentCheer>.Continuation!
        cheers = AsyncStream { c = $0 }
        continuation = c
    }
    func send(_ cheer: TournamentCheer) async {}
    func close() async { continuation.finish() }
}
