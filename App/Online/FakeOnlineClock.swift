import Foundation
import GameCore
import YachtCore

extension AppContainer {
    /// 명시한 UI 시험 인자에서만 연다. 운영 방·로그인·전적 갱신을 만들지 않는다.
    func openFakeOnlineClock(game: GameID, scenario: String) {
        let actor = ["opponent", "away"].contains(scenario) ? 1 : 0
        let pending = scenario == "void"
        let log: Data
        do {
            switch game {
            case .yacht:
                var value = MatchLog.awaitingOpening(playerCount: 2)
                if !pending { value.open(.init(firstSeat: actor, seed: 1)) }
                log = try value.encoded()
            case .omok: log = try (pending ? MoveLog<Omok>.awaitingOpening() : .init(opening: .init(firstSeat: actor, seed: 1))).encoded()
            case .cuppong: log = try (pending ? MoveLog<CupPong>.awaitingOpening() : .init(opening: .init(firstSeat: actor, seed: 1))).encoded()
            case .alkkagi: log = try (pending ? MoveLog<Alkkagi>.awaitingOpening() : .init(opening: .init(firstSeat: actor, seed: 1))).encoded()
            case .archery: log = try (pending ? MoveLog<Archery>.awaitingOpening() : .init(opening: .init(firstSeat: actor, seed: 1))).encoded()
            }
        } catch { return }
        let host = UUID()
        let row = MatchRow(id: UUID(), code: "000000", hostUid: host, guestUid: UUID(), hostName: "나", guestName: "상대",
                           log: log, eventCount: 0, status: "playing", totals: nil, turnSeat: actor, game: game.rawValue)
        let (transport, _) = InMemoryTurnTransport.pair()
        guard openSupabaseMatch(row, localUid: host, transport: transport) else { return }
        switch status {
        case .playing(let session): session.onFinished = nil
        case .playingOmok(let match): match.onFinished = nil
        case .playingCupPong(let match): match.onFinished = nil
        case .playingAlkkagi(let match): match.onFinished = nil
        case .playingArchery(let match): match.onFinished = nil
        default: break
        }
        let now = Date()
        var clock = MatchClock(phase: pending ? .opening : .play, actors: pending ? [0, 1] : [actor],
                               limitMs: pending ? 8000 : game == .yacht ? 60000 : 30000, deadline: now.addingTimeInterval(pending ? 8 : 25),
                               present: [true, true], seen: [now, now], started: !pending)
        if scenario == "away" {
            clock.present[1] = false; clock.deadline = nil; clock.leftMs = clock.limitMs
            clock.awaySince[1] = now; clock.awayUsedMs[1] = 241000
        }
        transport.emitClock(.init(clock: clock, status: "playing", winnerSeat: nil, serverNow: now, eventCount: 0, revision: now))
        if scenario == "timeout" || pending {
            let original = clock
            Task {
                try? await Task.sleep(for: .seconds(8))
                var ended = original
                ended.end = .init(reason: pending ? .void : .timeout, winner: pending ? nil : 1)
                transport.emitClock(.init(clock: ended, status: pending ? "abandoned" : "finished",
                                          winnerSeat: ended.end?.winner, serverNow: Date(), eventCount: 0, revision: Date()))
            }
        }
    }
}
