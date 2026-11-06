import Foundation
import GameCore
import GameBots
import Supabase

/// 서버가 돌려주는 온라인 섯다의 한 순간: 내 좌석, 상태 번호(event_count), 공개 view, 이번 판의 내 패. 나누기 전이면 view가 nil이다.
struct SeotdaSnapshot: Decodable, Equatable, Sendable {
    /// 최근 쓰기 하나의 사건(서버가 여덟 개까지 둔다).
    struct Recent: Decodable, Equatable, Sendable {
        var revision: Int
        var events: [SeotdaWire.Event]
    }

    var seat: Int
    var revision: Int
    var view: SeotdaWire.View?
    var hand: [HwatuCard]
    /// 쓰기를 건너뛴 앱이 그 사이 사건을 이어 재생할 최근 쓰기들. 예전 서버는 보내지 않는다.
    var recent: [Recent]? = nil
}

enum SeotdaBackendError: Error, Equatable {
    /// 앱이 본 상태 번호가 서버보다 낡았다. 오류를 보이지 않고 다시 읽는다.
    case staleRevision
    case notYourTurn
    case illegalMove
    case notPlaying
}

/// 온라인 섯다의 서버 함수(`seotda_move`·`seotda_hand`). 판정·컴퓨터 수·정산·끝은 서버가 정한다.
protocol SeotdaBackend: Sendable {
    func move(match: UUID, revision: Int, move: Seotda.Move) async throws -> SeotdaSnapshot
    func hand(match: UUID) async throws -> SeotdaSnapshot
    /// 선이 정해졌다. 운영 서버는 그 자리에서 이미 나눴으므로 아무것도 하지 않는다(시험 대역이 나눈다).
    func openingDecided(dealer: Int, clockwise: Bool, match: UUID) async
    /// 내가 나갔다(`leave_match`를 보낸 뒤). 운영 서버는 그 호출로 이미 처리했으므로 아무것도 하지 않는다(시험 대역이 일으킨다).
    func left(match: UUID) async
}

extension SeotdaBackend {
    func openingDecided(dealer: Int, clockwise: Bool, match: UUID) async {}
    func left(match: UUID) async {}
}

struct SupabaseSeotdaBackend: SeotdaBackend {
    let client: SupabaseClient

    private struct MoveParams: Encodable {
        let p_match: UUID
        let p_revision: Int
        let p_move: String
    }

    func move(match: UUID, revision: Int, move: Seotda.Move) async throws -> SeotdaSnapshot {
        do {
            return try await client.rpc("seotda_move", params: MoveParams(p_match: match, p_revision: revision, p_move: move.rawValue))
                .execute().value
        } catch { throw Self.mapped(error) }
    }

    func hand(match: UUID) async throws -> SeotdaSnapshot {
        do { return try await client.rpc("seotda_hand", params: ["p_match": match]).execute().value }
        catch { throw Self.mapped(error) }
    }

    static func mapped(_ error: any Error) -> any Error {
        guard let error = error as? PostgrestError else { return error }
        switch error.message {
        case "stale revision": return SeotdaBackendError.staleRevision
        case "not your turn": return SeotdaBackendError.notYourTurn
        case "illegal move": return SeotdaBackendError.illegalMove
        case "match not playing": return SeotdaBackendError.notPlaying
        default: return SupabaseService.mappedError(error)
        }
    }
}

/// 시험·UI 시험용 서버 흉내. Swift 엔진으로 판을 쥐고 좌석마다 자기 패만 돌려주며, 컴퓨터(집) 좌석은 사람 차례가 올 때까지
/// 이어 두고(사건을 이어 붙인 쓰기 하나), 바뀔 때마다 붙은 전송에 행 갱신을 흘린다.
actor InMemorySeotdaServer {
    private(set) var state: Seotda.State?
    private(set) var revision = 0
    private let chips: [Int]
    private let ante: Int
    private let house: [Bool]
    /// 서버 대역이 곧바로 두는 좌석(집 좌석과 UI 시험의 상대 사람 좌석).
    private let autoplay: Set<Int>
    private var transports: [Int: InMemoryTurnTransport] = [:]
    private var random = SplitMix(seed: 7)

    init(chips: [Int], ante: Int, house: [Bool], autoplay: Set<Int>? = nil) {
        self.chips = chips
        self.ante = ante
        self.house = house
        self.autoplay = autoplay ?? Set(house.indices.filter { house[$0] })
    }

    func attach(_ transport: InMemoryTurnTransport, seat: Int) { transports[seat] = transport }

    func backend(seat: Int) -> InMemorySeotdaBackend { InMemorySeotdaBackend(server: self, seat: seat) }

    private var recent: [SeotdaSnapshot.Recent] = []

    func snapshot(seat: Int) -> SeotdaSnapshot {
        SeotdaSnapshot(seat: seat, revision: revision, view: state.map(SeotdaWire.view), hand: state?.hands[seat] ?? [], recent: recent)
    }

    /// 선과 방향으로 첫 판을 나눈다. 더미를 정하면 그 순서로 나눈다.
    func deal(dealer: Int, clockwise: Bool, deck: [HwatuCard]? = nil) {
        guard state == nil else { return }
        let start = deck.map { Seotda.start(chips: chips, ante: ante, dealer: dealer, clockwise: clockwise, deck: $0, rng: 7, house: house) }
            ?? Seotda.start(chips: chips, ante: ante, dealer: dealer, clockwise: clockwise, seed: 7, house: house)
        write(chained(start))
    }

    /// 시험용: 여러 번의 쓰기가 한꺼번에 지나간 것처럼 상태를 바꾸고 상태 번호를 건너뛴다.
    func replace(_ next: Seotda.State, revisionJump: Int) {
        state = next
        revision += revisionJump - 1
        write(next)
    }

    func move(seat: Int, revision: Int, move: Seotda.Move) throws -> SeotdaSnapshot {
        guard let current = state else { throw SeotdaBackendError.notPlaying }
        guard revision == self.revision else { throw SeotdaBackendError.staleRevision }
        guard Seotda.currentSeat(current) == seat else { throw SeotdaBackendError.notYourTurn }
        guard Seotda.legalMoves(current).contains(move) else { throw SeotdaBackendError.illegalMove }
        write(chained(Seotda.apply(move, to: current)))
        return snapshot(seat: seat)
    }

    /// 그 좌석이 경기에서 나간다(서버 `leave_match`).
    func leave(seat: Int) {
        guard let current = state else { return }
        let next = Seotda.leave(seat, from: current)
        guard next != current else { return }
        write(chained(next))
    }

    /// 시간 초과로 서버가 대신 고른다(서버 `seotda_tick`).
    func timeout() {
        guard let current = state, Seotda.currentSeat(current) != nil else { return }
        write(chained(Seotda.apply(Seotda.defaultMove(current), to: current)))
    }

    /// 컴퓨터 차례면 사람 차례가 오거나 끝날 때까지 이어 두고 사건을 이어 붙인다.
    private func chained(_ start: Seotda.State) -> Seotda.State {
        var s = start
        var events = s.events
        var guardCount = 0
        while let seat = Seotda.currentSeat(s), autoplay.contains(seat), guardCount < 200 {
            s = Seotda.apply(SeotdaBot.move(for: s, level: .easy, using: &random), to: s)
            events += s.events
            guardCount += 1
        }
        s.events = events
        return s
    }

    private func write(_ next: Seotda.State) {
        state = next
        revision += 1
        recent = Array((recent + [SeotdaSnapshot.Recent(revision: revision, events: next.events.map(SeotdaWire.Event.init))]).suffix(8))
        let log = (try? JSONEncoder().encode(["seotda": SeotdaWire.view(next)])) ?? Data()
        for transport in transports.values { transport.emitIncoming(RemoteUpdate(log: log, eventCount: revision, hints: [])) }
    }
}

struct InMemorySeotdaBackend: SeotdaBackend {
    let server: InMemorySeotdaServer
    let seat: Int

    func move(match: UUID, revision: Int, move: Seotda.Move) async throws -> SeotdaSnapshot {
        try await server.move(seat: seat, revision: revision, move: move)
    }

    func hand(match: UUID) async throws -> SeotdaSnapshot { await server.snapshot(seat: seat) }

    func openingDecided(dealer: Int, clockwise: Bool, match: UUID) async { await server.deal(dealer: dealer, clockwise: clockwise) }

    func left(match: UUID) async { await server.leave(seat: seat) }
}
