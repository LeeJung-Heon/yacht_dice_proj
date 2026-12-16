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
            // 맞고의 온라인 판은 19b에서 서버가 연다.
            case .matgo: return
            // 섯다의 온라인 판은 20b에서 서버가 연다.
            case .seotda: return
            // 뱀주사위의 온라인 판은 21b에서 연다.
            case .snakes: return
            // 사과 게임 온라인 판은 판 기록이 아니라 서버 스냅샷으로 움직여 이 가짜 시계로 열지 않는다.
            case .apple: return
            }
        } catch { return }
        let host = UUID()
        var row = MatchRow(id: UUID(), code: "000000", hostUid: host, guestUid: UUID(), hostName: "나", guestName: "상대",
                           log: log, eventCount: 0, status: "playing", totals: nil, turnSeat: actor, game: game.rawValue)
        row.stake = 100_000
        let args = ProcessInfo.processInfo.arguments
        if game == .archery, let index = args.firstIndex(of: "-fakeArcheryVenue"), args.indices.contains(index + 1) {
            row.archeryVenue = args[index + 1]
        }
        guard let transport = openFakeOnlineClock(row: row, localUid: scenario == "guest" ? row.guestUid! : host, spectating: scenario == "spectator") else { return }
        #if DEBUG
        if game == .archery, scenario == "opponent", ProcessInfo.processInfo.arguments.contains("-archeryLoadIncoming") {
            Task {
                try? await Task.sleep(for: .seconds(2))
                var incoming = MoveLog<Archery>(opening: .init(firstSeat: 1, seed: 1))
                incoming.append(.shoot(.init(yaw: 0, pitch: 360, power: 600, holdMillis: 1000)))
                if let data = try? incoming.encoded() {
                    transport.emitIncoming(.init(log: data, eventCount: 1, hints: []))
                }
            }
        }
        #endif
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
    /// 메뉴에서 돌아올 때 이미 저장된 마감을 그대로 사용한다.
    /// 고정 토너먼트의 대진 판도 이 길로 연다(`spectating`이면 관전).
    @discardableResult
    func openFakeOnlineClock(row: MatchRow, localUid: UUID, spectating: Bool = false) -> InMemoryTurnTransport? {
        let (transport, _) = InMemoryTurnTransport.pair()
        guard openSupabaseMatch(row, localUid: localUid, transport: transport, spectating: spectating) else { return nil }
        // 전적은 갱신하지 않고, 고정 지갑이 있으면 결과 카드의 돈만 읽는다.
        switch status {
        case .playing(let session): session.onFinished = { [weak self, weak session] in if let session { Task { await self?.trackMoney(session) } } }
        case .playingOmok(let match): match.onFinished = { [weak self, weak match] in if let match { Task { await self?.trackMoney(match) } } }
        case .playingCupPong(let match): match.onFinished = { [weak self, weak match] in if let match { Task { await self?.trackMoney(match) } } }
        case .playingAlkkagi(let match): match.onFinished = { [weak self, weak match] in if let match { Task { await self?.trackMoney(match) } } }
        case .playingArchery(let match): match.onFinished = { [weak self, weak match] in if let match { Task { await self?.trackMoney(match) } } }
        default: break
        }
        if let clock = row.clock {
            transport.emitClock(.init(clock: clock, status: row.status, winnerSeat: row.winnerSeat,
                                      serverNow: Date(), eventCount: row.eventCount, revision: row.updatedAt))
        }
        return transport
    }

}
