import Foundation
import GameCore
import Supabase

/// 서버가 돌려주는 온라인 뱀주사위의 한 순간: 내 좌석, 상태 번호(event_count), 판 view(씨앗 없는 상태), 최근 쓰기들.
/// 선이 정해지기 전이면 view가 nil이다.
struct SnakesSnapshot: Decodable, Equatable, Sendable {
    /// 최근 쓰기 하나의 사건(서버가 여덟 개까지 둔다).
    struct Recent: Decodable, Equatable, Sendable {
        var revision: Int
        var events: [SnakesWire.Event]
    }

    var seat: Int
    var revision: Int
    var view: SnakesWire.State?
    /// 쓰기를 건너뛴 앱이 그 사이 사건을 이어 재생할 최근 쓰기들.
    var recent: [Recent]? = nil
}

enum SnakesBackendError: Error, Equatable {
    /// 앱이 본 상태 번호가 서버보다 낡았다. 오류를 보이지 않고 다시 읽는다.
    case staleRevision
    case notYourTurn
    case notPlaying
}

/// 온라인 뱀주사위의 서버 함수(`snakes_roll`·`snakes_state`). 눈·컴퓨터 굴림·시계·정산·끝은 서버가 정한다.
protocol SnakesBackend: Sendable {
    func roll(match: UUID, revision: Int) async throws -> SnakesSnapshot
    func state(match: UUID) async throws -> SnakesSnapshot
    /// 선이 정해졌다. 운영 서버는 그 자리에서 이미 판을 열었으므로 아무것도 하지 않는다(시험 대역이 연다).
    func openingDecided(first: Int, clockwise: Bool, match: UUID) async
    /// 내가 나갔다(`leave_match`를 보낸 뒤). 운영 서버는 그 호출로 이미 처리했으므로 아무것도 하지 않는다(시험 대역이 내보낸다).
    func left(match: UUID) async
}

extension SnakesBackend {
    func openingDecided(first: Int, clockwise: Bool, match: UUID) async {}
    func left(match: UUID) async {}
}

struct SupabaseSnakesBackend: SnakesBackend {
    let client: SupabaseClient

    private struct RollParams: Encodable {
        let p_match: UUID
        let p_revision: Int
    }

    func roll(match: UUID, revision: Int) async throws -> SnakesSnapshot {
        do { return try await client.rpc("snakes_roll", params: RollParams(p_match: match, p_revision: revision)).execute().value }
        catch { throw Self.mapped(error) }
    }

    func state(match: UUID) async throws -> SnakesSnapshot {
        do { return try await client.rpc("snakes_state", params: ["p_match": match]).execute().value }
        catch { throw Self.mapped(error) }
    }

    static func mapped(_ error: any Error) -> any Error {
        guard let error = error as? PostgrestError else { return error }
        switch error.message {
        case "stale revision": return SnakesBackendError.staleRevision
        case "not your turn": return SnakesBackendError.notYourTurn
        case "match not playing": return SnakesBackendError.notPlaying
        default: return SupabaseService.mappedError(error)
        }
    }
}

/// 시험·UI 시험용 서버 흉내. Swift 엔진과 상태 안의 씨앗(`Snakes.dice`)으로 굴리고, 컴퓨터 좌석과 `autoplay` 좌석은 사람 차례가 올 때까지
/// 이어 굴려(사건을 이어 붙인 쓰기 하나) 바뀔 때마다 붙은 전송에 행 갱신을 흘리며, 최근 여덟 쓰기를 준다.
actor InMemorySnakesServer {
    private(set) var state: Snakes.State?
    private(set) var revision = 0
    private let map: Snakes.MapID
    private let players: Int
    private let bots: [Bool]?
    private let seed: UInt64
    private let autoplay: Set<Int>
    private var transports: [Int: InMemoryTurnTransport] = [:]
    private var recent: [SnakesSnapshot.Recent] = []

    init(map: Snakes.MapID, players: Int, bots: [Bool]?, seed: UInt64, autoplay: Set<Int>? = nil) {
        self.map = map
        self.players = players
        self.bots = bots
        self.seed = seed
        self.autoplay = autoplay ?? Set((bots ?? []).indices.filter { bots?[$0] == true })
    }

    func attach(_ transport: InMemoryTurnTransport, seat: Int) { transports[seat] = transport }

    func backend(seat: Int) -> InMemorySnakesBackend { InMemorySnakesBackend(server: self, seat: seat) }

    func snapshot(seat: Int) -> SnakesSnapshot {
        SnakesSnapshot(seat: seat, revision: revision, view: state.map(SnakesWire.State.init), recent: recent)
    }

    /// 선과 방향으로 판을 연다.
    func begin(first: Int, clockwise: Bool) {
        guard state == nil else { return }
        write(chained(Snakes.start(map: map, players: players, first: first, clockwise: clockwise, seed: seed, bots: bots)))
    }

    /// 시험용: 여러 번의 쓰기가 한꺼번에 지나간 것처럼 상태를 바꾸고 상태 번호를 건너뛴다.
    func replace(_ next: Snakes.State, revisionJump: Int) {
        revision += revisionJump - 1
        write(next)
    }

    func roll(seat: Int, revision: Int) throws -> SnakesSnapshot {
        guard let current = state, current.winner == nil else { throw SnakesBackendError.notPlaying }
        guard revision == self.revision else { throw SnakesBackendError.staleRevision }
        guard Snakes.currentSeat(current) == seat else { throw SnakesBackendError.notYourTurn }
        write(chained(Snakes.roll(current)))
        return snapshot(seat: seat)
    }

    /// 그 좌석이 판에서 나간다(서버 `leave_match`).
    func leave(seat: Int) {
        guard let current = state else { return }
        let next = Snakes.leave(seat, from: current)
        guard next != current else { return }
        write(chained(next))
    }

    /// 시간 초과로 서버가 대신 굴린다(서버 `snakes_tick`).
    func timeout() {
        guard let current = state, Snakes.currentSeat(current) != nil else { return }
        write(chained(Snakes.roll(current)))
    }

    /// 컴퓨터·autoplay 차례면 사람 차례가 오거나 끝날 때까지 이어 굴리고 사건을 이어 붙인다.
    private func chained(_ start: Snakes.State) -> Snakes.State {
        var s = start
        var events = s.events
        var guardCount = 0
        while let seat = Snakes.currentSeat(s), autoplay.contains(seat), guardCount < 400 {
            s = Snakes.roll(s)
            events += s.events
            guardCount += 1
        }
        s.events = events
        return s
    }

    private func write(_ next: Snakes.State) {
        state = next
        revision += 1
        recent = Array((recent + [SnakesSnapshot.Recent(revision: revision, events: next.events.map(SnakesWire.Event.init))]).suffix(8))
        let log = (try? JSONEncoder().encode(["snakes": SnakesWire.State(next)])) ?? Data()
        for transport in transports.values { transport.emitIncoming(RemoteUpdate(log: log, eventCount: revision, hints: [])) }
    }
}

struct InMemorySnakesBackend: SnakesBackend {
    let server: InMemorySnakesServer
    let seat: Int

    func roll(match: UUID, revision: Int) async throws -> SnakesSnapshot { try await server.roll(seat: seat, revision: revision) }
    func state(match: UUID) async throws -> SnakesSnapshot { await server.snapshot(seat: seat) }
    func openingDecided(first: Int, clockwise: Bool, match: UUID) async { await server.begin(first: first, clockwise: clockwise) }
    func left(match: UUID) async { await server.leave(seat: seat) }
}
