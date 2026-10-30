import Foundation
import GameCore
import GameBots
import Supabase

/// 서버가 돌려주는 온라인 맞고의 한 순간: 내 좌석, 상태 번호(event_count), 공개 투영, 내 손패. 나누기 전이면 view가 nil이다.
struct MatgoSnapshot: Decodable, Equatable, Sendable {
    var seat: Int
    var revision: Int
    var view: MatgoWire.View?
    var hand: [HwatuCard]
}

enum MatgoBackendError: Error, Equatable {
    /// 앱이 본 상태 번호가 서버보다 낡았다. 오류를 보이지 않고 다시 읽는다.
    case staleRevision
    case notYourTurn
    case illegalMove
    case notPlaying
}

/// 온라인 맞고의 서버 함수(`matgo_move`·`matgo_hand`). 판정·뒤집기·점수·끝은 서버가 정한다.
protocol MatgoBackend: Sendable {
    func move(match: UUID, revision: Int, move: MatgoWire.Move) async throws -> MatgoSnapshot
    func hand(match: UUID) async throws -> MatgoSnapshot
    /// 선이 정해졌다. 운영 서버는 그 자리에서 이미 나눴으므로 아무것도 하지 않는다(시험 대역이 나눈다).
    func openingDecided(_ opening: Opening, match: UUID) async
}

extension MatgoBackend {
    func openingDecided(_ opening: Opening, match: UUID) async {}
}

struct SupabaseMatgoBackend: MatgoBackend {
    let client: SupabaseClient

    private struct MoveParams: Encodable {
        let p_match: UUID
        let p_revision: Int
        let p_move: MatgoWire.Move
    }

    func move(match: UUID, revision: Int, move: MatgoWire.Move) async throws -> MatgoSnapshot {
        do {
            return try await client.rpc("matgo_move", params: MoveParams(p_match: match, p_revision: revision, p_move: move))
                .execute().value
        } catch { throw Self.mapped(error) }
    }

    func hand(match: UUID) async throws -> MatgoSnapshot {
        do { return try await client.rpc("matgo_hand", params: ["p_match": match]).execute().value }
        catch { throw Self.mapped(error) }
    }

    static func mapped(_ error: any Error) -> any Error {
        guard let error = error as? PostgrestError else { return error }
        switch error.message {
        case "stale revision": return MatgoBackendError.staleRevision
        case "not your turn": return MatgoBackendError.notYourTurn
        case "illegal move": return MatgoBackendError.illegalMove
        case "match not playing": return MatgoBackendError.notPlaying
        default: return SupabaseService.mappedError(error)
        }
    }
}

/// 시험·UI 시험용 서버 흉내. Swift 엔진으로 판을 쥐고 좌석마다 손패만 돌려주며, 바뀔 때마다 두 좌석의 전송에 행 갱신을 흘린다.
/// `autoplay` 좌석은 서버가 컴퓨터로 대신 둔다(UI 시험의 상대).
actor InMemoryMatgoServer {
    private(set) var state: Matgo.State?
    private(set) var revision = 0
    private let autoplay: Int?
    private var transports: [Int: InMemoryTurnTransport] = [:]
    private var random = SplitMix(seed: 7)

    init(state: Matgo.State? = nil, autoplay: Int? = nil) {
        self.state = state
        self.autoplay = autoplay
        if state != nil { revision = 1 }
    }

    func attach(_ transport: InMemoryTurnTransport, seat: Int) { transports[seat] = transport }
    func backend(seat: Int) -> InMemoryMatgoBackend { InMemoryMatgoBackend(server: self, seat: seat) }

    func snapshot(seat: Int) -> MatgoSnapshot {
        MatgoSnapshot(seat: seat, revision: revision, view: state.map { MatgoWire.view(MatgoWire.State($0)) },
                      hand: state?.hands[seat] ?? [])
    }

    /// 시험용: 여러 번의 쓰기가 한꺼번에 지나간 것처럼 상태를 바꾸고 상태 번호를 건너뛴다.
    func replace(_ next: Matgo.State, revisionJump: Int) {
        state = next
        revision += revisionJump - 1
        changed()
    }

    func deal(_ opening: Opening) {
        guard state == nil else { return }
        state = Matgo.initial(opening)
        changed()
    }

    func move(seat: Int, revision: Int, move: Matgo.Move?) throws -> MatgoSnapshot {
        guard let current = state else { throw MatgoBackendError.notPlaying }
        guard revision == self.revision else { throw MatgoBackendError.staleRevision }
        guard Matgo.currentSeat(current) == seat else { throw MatgoBackendError.notYourTurn }
        guard let move, Matgo.canApply(move, to: current) else { throw MatgoBackendError.illegalMove }
        apply(move)
        return snapshot(seat: seat)
    }

    /// 서버 쪽에서 그 좌석의 수를 둔다(시간 초과 대신 두기·상대 흉내). 사건은 한 번의 쓰기로 이어 붙인다.
    func serverMoves(_ moves: [Matgo.Move]) {
        guard var s = state else { return }
        var events: [Matgo.Event] = []
        for move in moves where Matgo.canApply(move, to: s) {
            s = Matgo.apply(move, to: s)
            events += s.events
        }
        s.events = events
        state = s
        changed()
    }

    private func apply(_ move: Matgo.Move) {
        guard let s = state else { return }
        state = Matgo.apply(move, to: s)
        changed()
    }

    private func changed() {
        revision += 1
        var moves = 0
        while let autoplay, let s = state, Matgo.currentSeat(s) == autoplay, moves < 20 {
            state = Matgo.apply(MatgoBot.move(for: s, level: .easy, using: &random), to: s)
            revision += 1
            moves += 1
        }
        let log = (try? JSONEncoder().encode(["matgo": state.map { MatgoWire.view(MatgoWire.State($0)) }])) ?? Data()
        for transport in transports.values { transport.emitIncoming(RemoteUpdate(log: log, eventCount: revision, hints: [])) }
    }
}

struct InMemoryMatgoBackend: MatgoBackend {
    let server: InMemoryMatgoServer
    let seat: Int

    func move(match: UUID, revision: Int, move: MatgoWire.Move) async throws -> MatgoSnapshot {
        try await server.move(seat: seat, revision: revision, move: move.move)
    }

    func hand(match: UUID) async throws -> MatgoSnapshot { await server.snapshot(seat: seat) }

    func openingDecided(_ opening: Opening, match: UUID) async { await server.deal(opening) }
}
