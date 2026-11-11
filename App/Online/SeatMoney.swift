import Foundation
import Observation
import Supabase

/// 판의 사람 좌석마다 보유금을 주는 서버 함수(`match_balances`).
@MainActor
protocol SeatMoneyBackend: AnyObject {
    /// 좌석 → 보유금(쓸 수 있는 돈 + 묶인 돈). 사람 좌석만 온다. 그 판의 좌석에 앉은 사람(대진 판이면 그 토너먼트 참가자)이
    /// 아니면 던진다.
    func matchBalances(_ match: UUID) async throws -> [Int: Int]
}

/// `match_balances`의 한 줄.
struct SeatBalance: Decodable, Equatable, Sendable {
    let seat: Int
    let money: Int

    static func table(_ rows: [SeatBalance]) -> [Int: Int] {
        rows.reduce(into: [:]) { $0[$1.seat] = $1.money }
    }
}

/// 온라인 판 하나의 좌석별 보유금. 판을 열 때 읽고, 차례가 바뀔 때 다시 읽되 `minimumInterval`에 한 번까지만 서버를 부르며,
/// 판이 끝나면 정산을 기다려 `settleDelays`마다 한 번씩 더 읽는다. 읽지 못하면 가진 값을 그대로 둔다(한 번도 읽지 못한 좌석은 비어 있다).
/// 컴퓨터 대전과 같은 기기 대전은 만들지 않는다.
@MainActor
@Observable
final class SeatMoney {
    /// 좌석 → 보유금. 사람 좌석만 있다.
    private(set) var money: [Int: Int] = [:]
    let matchID: UUID

    @ObservationIgnored private let backend: any SeatMoneyBackend
    @ObservationIgnored private let minimumInterval: Duration
    @ObservationIgnored private let settleDelays: [Duration]
    @ObservationIgnored private var lastRead: ContinuousClock.Instant?
    @ObservationIgnored private var trailingTask: Task<Void, Never>?
    @ObservationIgnored private var settleTask: Task<Void, Never>?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var finished = false
    /// 마지막으로 본 차례. 아직 본 적이 없으면 바깥 nil이다.
    @ObservationIgnored private var turn: Int??
    /// 읽기마다 올리는 번호. 늦게 닿은 앞선 읽기가 새 값을 덮지 않게 한다.
    @ObservationIgnored private var issued = 0
    @ObservationIgnored private var applied = 0

    init(matchID: UUID, backend: any SeatMoneyBackend, minimumInterval: Duration = .seconds(5),
         settleDelays: [Duration] = [.seconds(2), .seconds(10)]) {
        self.matchID = matchID
        self.backend = backend
        self.minimumInterval = minimumInterval
        self.settleDelays = settleDelays
    }

    /// 판을 열 때 한 번 읽는다. 세션의 `start()`·`startListening()`이 부른다.
    func start() {
        guard !started else { return }
        started = true
        read()
    }

    /// 다시 읽는다. 마지막 읽기에서 `minimumInterval`이 지나지 않았으면 그 간격이 찰 때 한 번만 읽는다.
    func refresh() {
        guard let last = lastRead else { return read() }
        let waited = ContinuousClock.now - last
        guard waited < minimumInterval else { return read() }
        guard trailingTask == nil else { return }
        let wait = minimumInterval - waited
        trailingTask = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled, let self else { return }
            self.trailingTask = nil
            self.read()
        }
    }

    /// 세션이 상태를 적용할 때마다 지금 차례를 알린다. 차례가 바뀌었을 때만 다시 읽는다.
    func noteTurn(_ seat: Int?) {
        defer { turn = .some(seat) }
        guard let known = turn, known != seat else { return }
        refresh()
    }

    /// 판이 끝났다. 서버의 정산이 끝난 값을 받도록 `settleDelays`(끝난 때부터 잰다)마다 간격과 상관없이 읽는다.
    func noteFinished() {
        guard !finished else { return }
        finished = true
        let delays = settleDelays
        settleTask = Task { [weak self] in
            var elapsed = Duration.zero
            for delay in delays {
                try? await Task.sleep(for: delay - elapsed)
                elapsed = delay
                guard !Task.isCancelled, let self else { return }
                self.read()
            }
        }
    }

    /// 판 화면을 떠났다. 기다리던 읽기를 접는다.
    func stop() {
        trailingTask?.cancel(); trailingTask = nil
        settleTask?.cancel(); settleTask = nil
        started = false
    }

    private func read() {
        lastRead = .now
        issued += 1
        let number = issued
        Task { [weak self, backend, matchID] in
            guard let fresh = try? await backend.matchBalances(matchID), let self, number > self.applied else { return }
            self.applied = number
            self.money = fresh
        }
    }
}

extension SupabaseService: SeatMoneyBackend {
    func matchBalances(_ match: UUID) async throws -> [Int: Int] {
        // 세션이 없으면 서버가 거절할 것이 뻔하므로 부르지 않는다.
        guard uid != nil else { throw ServiceError.notSignedIn }
        let rows: [SeatBalance] = try await client.rpc("match_balances", params: ["p_match": match.uuidString]).execute().value
        return SeatBalance.table(rows)
    }
}

/// UI 시험과 고정 판(`-fake…`)의 보유금. 좌석마다 자릿수가 다른 눈에 띄는 값을 준다. 컴퓨터 좌석의 값은 세션이 버린다.
@MainActor
final class FixtureSeatMoneyBackend: SeatMoneyBackend {
    nonisolated static let money = [0: 1_250_000, 1: 300_000, 2: 85_000, 3: 24_000_000]
    func matchBalances(_ match: UUID) async throws -> [Int: Int] { Self.money }
}
