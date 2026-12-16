import Foundation
import Observation
import GameCore

/// 서버가 판을 쥐는 온라인 사과 게임 한 판. 모든 좌석이 서버가 만든 같은 판을 동시에 각자 푼다. 앱은 내 판에서 먼저 지우고 지운 사각형을
/// 큐에 넣어 앞의 것이 응답을 받은 뒤 다음 것을 `apple_clear`로 보내며, 큐가 비면 서버가 준 가장 새 내 판과 다를 때 그 판으로 바꾼다.
/// 다른 좌석은 점수·신고·나감만 행 방송과 응답으로 받는다. 서버 시각 동기화·접속 표시·끝 시각 tick은 다른 온라인 판과 같은 시계 세션을
/// 턴 없이(`actors = []`) 쓰고, 끝·순위·정산은 서버가 정한다.
@MainActor
@Observable
final class AppleOnlineMatch: AppleMatchModel {
    /// 서버가 끝 시각 뒤에도 지우기를 받는 여유(초).
    static let grace: TimeInterval = 1
    /// 시작 전 나가기(무효)를 보내려면 시작까지 남아 있어야 하는 시간(초). 서버는 요청이 닿은 시각을 시작 시각과 비교하므로,
    /// 이보다 가까우면 시작 뒤로 닿아 판돈을 잃을 수 있다.
    static let voidLeaveMargin: TimeInterval = 1.5

    let matchID: UUID
    let mySeat: Int
    /// 좌석 이름(닉네임). 2좌석은 방장 0·손님 1이다.
    let names: [String]
    /// 좌석 계정. 상대의 신고·차단 메뉴가 쓰고, 모르면 비어 있다.
    let uids: [UUID?]
    /// 판돈(사람마다 묶은 돈).
    let stake: Int
    /// 내 판. 서버 확인 전에 먼저 지운 판이고, 첫 스냅샷 전에는 0×0 빈 판이다.
    private(set) var board: AppleGame.State
    /// 서버가 준 가장 새 스냅샷(상태 번호 기준). 시작·끝 시각, 판 상태, 결과의 점수·순위는 여기서만 읽는다.
    private(set) var snapshot: AppleSnapshot?
    /// 좌석별 점수·신고·나감. 스냅샷과 행 방송 가운데 상태 번호가 큰 쪽을 쓴다.
    private(set) var scores: [Int]
    private(set) var done: [Bool]
    private(set) var left: [Bool]
    /// 본 가장 새 상태 번호(`event_count`).
    private(set) var revision = 0
    /// 서버 확인을 기다리는 지우기. 맨 앞은 보내는 중일 수 있다.
    private(set) var pending: [AppleGame.Rect] = []
    /// 서버가 받아들인 지우기 가운데 한 번에 가장 많이 지운 사과 수. 미션 판정이 읽는다.
    private(set) var bestClear = 0
    /// 큐가 빈 뒤 서버 판으로 바꿔 내 점수가 달라진 횟수. 화면이 바뀔 때마다 VoiceOver로 한 번 알린다.
    private(set) var corrections = 0
    /// 화면에 보일 마지막 오류. 다음에 받은 지우기 응답, 나가기 성공, 사용자가 닫으면 지운다.
    private(set) var lastError: String?
    /// 컨테이너가 지갑에서 읽어 넣는 내 돈. 정산을 읽기 전이면 nil이다.
    var money: MatchMoney?
    /// 판이 끝났거나 내가 시작 뒤에 나갔을 때 한 번 부른다.
    @ObservationIgnored var onFinished: (@MainActor () -> Void)?
    /// 이모지 반응. 턴이 없으므로 `noteTurn`을 부르지 않아 배지가 다음 이모지까지 남는다.
    let reactions: ReactionBoard?
    let clockSession: MatchClockSession

    @ObservationIgnored private let transport: any TurnTransport
    @ObservationIgnored private let backend: any AppleBackend
    @ObservationIgnored private let pollInterval: Duration
    @ObservationIgnored private let retryDelay: Duration
    /// 서버 시각으로 시작 시각이 지났다.
    private var began = false
    /// 서버 시각으로 끝 시각이 지나 입력을 닫았다.
    private var closed = false
    /// 끝 시각 + 여유가 지나 남은 큐를 버린다.
    @ObservationIgnored private var graceOver = false
    /// `apple_done`을 보냈다(보내는 중 포함). 한 판에 한 번만 보낸다.
    private var reported = false
    private var leaving = false
    /// 끝난 때의 남은 초.
    private var frozenRemaining: TimeInterval?
    @ObservationIgnored private var didFinish = false
    @ObservationIgnored private var stopped = false
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    /// `pending`과 같은 순서로, 그 지우기가 내 판에서 지운 사과 수.
    @ObservationIgnored private var pendingRemoved: [Int] = []
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var refreshAgain = false
    @ObservationIgnored private var sendTask: Task<Void, Never>?
    @ObservationIgnored private var reportTask: Task<Void, Never>?
    @ObservationIgnored private var timerTask: Task<Void, Never>?

    /// `retryDelay`는 통신 실패 뒤 다시 보내기까지의 첫 간격이고 실패가 이어지면 다섯 배까지 늘린다.
    init(matchID: UUID, mySeat: Int, names: [String], uids: [UUID?] = [], stake: Int, transport: any TurnTransport,
         backend: any AppleBackend, clockTiming: ClockTiming = .init(), pollInterval: Duration = .seconds(3),
         retryDelay: Duration = .milliseconds(300)) {
        self.matchID = matchID
        self.mySeat = mySeat
        self.names = names
        self.uids = uids
        self.stake = stake
        self.transport = transport
        self.backend = backend
        self.pollInterval = pollInterval
        self.retryDelay = retryDelay
        board = AppleGame.initial(seed: 0, columns: 0, rows: 0)
        scores = Array(repeating: 0, count: names.count)
        done = Array(repeating: false, count: names.count)
        left = Array(repeating: false, count: names.count)
        let remotes = Dictionary(uniqueKeysWithValues: names.indices.filter { $0 != mySeat }.map { ($0, names[$0]) })
        reactions = remotes.isEmpty ? nil : ReactionBoard(localSeat: mySeat, remoteSeats: remotes, transport: transport)
        clockSession = MatchClockSession(transport: transport, localSeat: mySeat, timing: clockTiming)
        // 시간·모두 막힘으로 끝난 판은 시계에 끝 이유가 없어 행이 끝났다는 소식으로, 나가기로 끝난 판(away·last·void)은 서버 끝으로 온다.
        // 둘 다 스냅샷을 다시 읽어 순위를 얻는다.
        clockSession.onRowFinished = { [weak self] in self?.refresh() }
        clockSession.onEnd = { [weak self] in self?.refresh() }
        // 서버 시각 표본이 바뀌면 시작·끝 시각을 다시 잰다.
        clockSession.onClock = { [weak self] in self?.scheduleTimers() }
    }

    // MARK: 화면

    /// 제한 시간(초). 첫 스냅샷 전에는 기본값이다.
    var seconds: TimeInterval {
        snapshot.map { $0.endsAt.timeIntervalSince($0.startsAt) } ?? TimeInterval(AppleGame.defaultSeconds)
    }

    var remaining: TimeInterval {
        if let frozenRemaining { return frozenRemaining }
        guard let snapshot else { return seconds }
        return min(seconds, max(0, (instant(for: snapshot.endsAt) - .now).timeInterval))
    }

    var startsIn: TimeInterval? {
        guard result == nil, let snapshot, let start = clockSession.serverInstant(for: snapshot.startsAt) else { return nil }
        let wait = (start - .now).timeInterval
        return wait > 0 ? wait : nil
    }

    var rivals: [AppleRival] {
        names.indices.filter { $0 != mySeat }.map { seat in
            AppleRival(seat: seat, name: names[seat], score: scores[safe: seat] ?? 0, left: left[safe: seat] ?? false,
                       present: clockSession.clock?.present[safe: seat] ?? true)
        }
    }

    var stage: AppleStage {
        if let result { return .finished(result) }
        guard let snapshot, !leaving, clockSession.serverInstant(for: snapshot.startsAt) != nil else { return .connecting }
        if !began { return .countdown }
        if closed || reported || done[safe: mySeat] == true { return .waiting }
        return clockSession.acceptsInput ? .playing : .connecting
    }

    /// 끝난 판의 결과. 진행 중이면 nil이고, 3–4인 판에서 내가 시작 뒤에 나갔으면 남은 사람이 아직 하더라도 내 결과(나감)다.
    var result: AppleResult? {
        guard let snapshot else { return nil }
        let iLeft = snapshot.left[safe: mySeat] ?? false
        let reason: AppleResult.Reason
        if snapshot.status == .playing {
            guard iLeft else { return nil }
            reason = .iLeft
        } else if snapshot.status == .abandoned || snapshot.ending == .void {
            reason = .void
        } else if snapshot.ending == .away {
            // 2인 판의 나가기는 판 기록의 `left`를 바꾸지 않으므로 순위로 누가 남았는지 안다.
            reason = snapshot.ranks?[safe: mySeat] == 1 ? .opponentLeft : .iLeft
        } else if iLeft {
            reason = .iLeft
        } else {
            switch snapshot.ending {
            case .last: reason = .lastStanding
            case .done: reason = .noMoves
            default: reason = .timeUp
            }
        }
        let standings = snapshot.scores.indices.map { seat in
            GroupStanding(seat: seat, name: names[safe: seat] ?? "", total: snapshot.scores[seat], rank: snapshot.ranks?[safe: seat],
                          dropped: snapshot.left[seat], isBot: false, isMe: seat == mySeat)
        }
        .sorted { ($0.rank ?? 0, $0.seat) < ($1.rank ?? 0, $1.seat) }
        return AppleResult(reason: reason, standings: standings, money: money, isOnline: true)
    }

    var isFinished: Bool { result != nil }

    /// 지금 나가면 무효가 될 만큼 시작까지 여유가 남은 카운트다운인가. 화면은 이때만 무효 안내를 띄우고 보낸다.
    var canLeaveBeforeStart: Bool { stage == .countdown && (startsIn ?? 0) >= Self.voidLeaveMargin }

    /// 내 수. 입력을 받는 동안(시작 뒤·끝 시각 전, 접속 중, 신고·나가기 전) 성립하면 내 판에서 먼저 지우고 큐에 넣는다.
    @discardableResult
    func play(_ rect: AppleGame.Rect) -> Bool {
        guard stage == .playing, let snapshot, let end = clockSession.serverInstant(for: snapshot.endsAt), ContinuousClock.now < end,
              AppleGame.canApply(rect, to: board) else { return false }
        let before = board.score
        board = AppleGame.apply(rect, to: board)
        pending.append(rect)
        pendingRemoved.append(board.score - before)
        pump()
        return true
    }

    /// 이모지를 보낸다. 판정·간격에 걸리거나 내가 나갔으면 거짓이다.
    @discardableResult
    func sendReaction(_ text: String) -> Bool {
        guard !leaving, left[safe: mySeat] != true else { return false }
        return reactions?.send(text, eventCount: revision) ?? false
    }

    /// 나간다(`leave_match`). 시작 전이면 판이 무효가 되어 모두 돌려받고, 시작 뒤면 내 판돈을 잃는다. 판 화면에 남아 결과를 기다린다.
    /// 서버가 받아들였으면 참이다. 실패하면 판이 이어지고 `lastError`를 남긴다.
    @discardableResult
    func leave() async -> Bool {
        guard !isFinished, !leaving else { return false }
        leaving = true
        // 같은 실패가 이어져도 화면이 새 오류로 알 수 있게 먼저 지운다.
        lastError = nil
        do {
            try await transport.leaveMatch()
        } catch {
            leaving = false
            lastError = "나가지 못했다. 다시 해 주세요"
            return false
        }
        await backend.left(match: matchID)
        refresh()
        return true
    }

    /// 화면에 보인 오류를 사용자가 닫았다.
    func dismissError() { lastError = nil }

    // MARK: 수명

    func start() {
        clockSession.start()
        reactions?.start()
        let transport = transport
        tasks.append(Task { [weak self] in
            for await update in transport.incoming {
                guard !Task.isCancelled, let self else { return }
                self.receive(update)
            }
        })
        // 행 방송은 놓치거나 막힐 수 있으므로 끝날 때까지 주기적으로도 읽는다.
        tasks.append(Task { [weak self, pollInterval] in
            while !Task.isCancelled {
                try? await Task.sleep(for: pollInterval)
                guard !Task.isCancelled, let self, !self.isFinished else { return }
                self.refresh()
            }
        })
        refresh()
    }

    func stop() {
        stopped = true
        tasks.forEach { $0.cancel() }
        tasks = []
        refreshTask?.cancel()
        sendTask?.cancel()
        reportTask?.cancel()
        timerTask?.cancel()
        clockSession.stop()
        reactions?.stop()
    }

    func setOnScreen(_ value: Bool) { clockSession.setOnScreen(value) }

    /// 서버의 스냅샷을 다시 읽는다. 겹친 요청은 하나로 모은다.
    func refresh() {
        guard !stopped else { return }
        if refreshTask != nil { refreshAgain = true; return }
        refreshTask = Task { [weak self] in
            var failures = 0
            while let self, !Task.isCancelled {
                self.refreshAgain = false
                do {
                    self.absorb(try await self.backend.state(match: self.matchID))
                    failures = 0
                } catch {
                    failures += 1
                    if failures < 5, !Self.isPermanent(error) {
                        try? await Task.sleep(for: self.retryDelay * failures)
                        self.refreshAgain = true
                    }
                }
                if !self.refreshAgain { break }
            }
            self?.refreshTask = nil
        }
    }

    // MARK: 서버와 맞추기

    /// 행 방송의 판 기록. 다른 좌석의 점수·신고·나감을 바꾸고, 시간·모두 막힘으로 끝났으면 순위를 읽는다.
    private func receive(_ update: RemoteUpdate) {
        guard update.eventCount > revision, let wire = AppleWire.decode(log: update.log) else { return }
        revision = update.eventCount
        scores = wire.scores
        done = wire.done
        left = wire.left
        if wire.ending != nil { refresh() }
    }

    private func absorb(_ next: AppleSnapshot) {
        let previous = snapshot
        if previous.map({ next.revision >= $0.revision }) ?? true {
            snapshot = next
            if previous?.startsAt != next.startsAt || previous?.endsAt != next.endsAt { scheduleTimers() }
        }
        if next.revision >= revision {
            revision = next.revision
            scores = next.scores
            done = next.done
            left = next.left
        }
        settle()
        noteFinished()
    }

    /// 큐가 비었으면 내 판을 서버가 준 가장 새 판으로 바꾸고(받아들이지 않은 지우기의 사과가 다시 나타나고 점수가 내려갈 수 있다),
    /// 그 판에 둘 수가 없으면 신고한다. 받아들인 지우기는 그 뒤의 모든 스냅샷에 남으므로 상태 번호가 가장 큰 판이 맞는 판이다.
    private func settle() {
        guard pending.isEmpty, sendTask == nil, let snapshot else { return }
        if board != snapshot.board {
            // 첫 판을 받을 때(0×0 빈 판에서)는 고친 것이 아니다.
            if !board.cells.isEmpty, board.score != snapshot.board.score { corrections += 1 }
            board = snapshot.board
        }
        reportIfStuck()
    }

    private func pump() {
        guard sendTask == nil, !pending.isEmpty, !stopped else { return }
        sendTask = Task { [weak self] in await self?.drain() }
    }

    /// 큐의 맨 앞을 보내고 응답을 받으면 뺀다. 통신 실패는 같은 사각형을 조금 기다려 다시 보내고(이미 처리됐으면 서버가 거절로 돌려줘
    /// 안전하다), 끝 시각 + 여유가 지났거나 판이 끝났으면 남은 큐를 버린 뒤 서버 판을 다시 읽는다.
    private func drain() async {
        var failures = 0
        var dropped = false
        while let rect = pending.first, !Task.isCancelled {
            guard !graceOver, snapshot?.status == .playing else {
                dropped = true
                break
            }
            do {
                let reply = try await backend.clear(match: matchID, rect: rect)
                if !pending.isEmpty { pending.removeFirst() }
                // 받아들인 지우기는 서버 판에서도 같은 사과를 지운다(앞의 거절로 사과가 더 남아 있었다면 합이 10을 넘어 거절된다).
                let removed = pendingRemoved.isEmpty ? 0 : pendingRemoved.removeFirst()
                if reply.applied == true { bestClear = max(bestClear, removed) }
                failures = 0
                lastError = nil
                absorb(reply)
            } catch {
                if Self.isPermanent(error) {
                    lastError = Self.message(error)
                    dropped = true
                    break
                }
                failures += 1
                try? await Task.sleep(for: retryDelay * min(failures, 5))
            }
        }
        sendTask = nil
        if dropped {
            pending.removeAll()
            pendingRemoved.removeAll()
            refresh()
        }
        settle()
    }

    /// 큐가 비고 서버 판과 같은 내 판에 둘 수가 없으면 `apple_done`을 한 번 보낸다. 통신 실패는 끝 시각 + 여유까지 다시 보낸다.
    private func reportIfStuck() {
        guard !reported, !stopped, began, !graceOver, !leaving, pending.isEmpty, sendTask == nil, let snapshot,
              snapshot.status == .playing, snapshot.done[safe: mySeat] == false, snapshot.left[safe: mySeat] == false,
              board == snapshot.board, !AppleGame.hasMove(in: board) else { return }
        reported = true
        reportTask = Task { [weak self] in
            var failures = 0
            while let self, !Task.isCancelled, !self.graceOver, !self.leaving, self.snapshot?.status == .playing {
                do {
                    self.absorb(try await self.backend.done(match: self.matchID))
                    return
                } catch {
                    if Self.isPermanent(error) { self.lastError = Self.message(error); return }
                    failures += 1
                    try? await Task.sleep(for: self.retryDelay * min(failures, 5))
                }
            }
        }
    }

    /// 서버 시각으로 시작·끝·여유 시각이 지났는지 적고 다음 시각에 다시 잰다. 서버 시각을 맞추기 전에는 여유만 기기 시각으로 잰다.
    private func scheduleTimers() {
        timerTask?.cancel()
        timerTask = nil
        guard let snapshot, !stopped, !isFinished else { return }
        let now = ContinuousClock.now
        let grace = instant(for: snapshot.endsAt.addingTimeInterval(Self.grace))
        var marks = [grace]
        if let start = clockSession.serverInstant(for: snapshot.startsAt), let end = clockSession.serverInstant(for: snapshot.endsAt) {
            marks += [start, end]
            if !closed, now >= end { closed = true }
            if !began, now >= start {
                began = true
                // 처음부터 둘 수가 없는 판이면 시작하자마자 신고한다.
                reportIfStuck()
            }
        }
        // 서버 시각을 동기화하기 전에 기기 시각으로 어림한 값이 고정되지 않게 부를 때마다 다시 잰다. 서버 시각으로 잰 뒤에는
        // 시간이 뒤로 가지 않으므로 결과가 같다.
        graceOver = now >= grace
        guard let next = marks.filter({ $0 > now }).min() else { return }
        timerTask = Task { [weak self] in
            try? await Task.sleep(until: next, clock: .continuous)
            guard !Task.isCancelled else { return }
            self?.scheduleTimers()
        }
    }

    private func noteFinished() {
        guard !didFinish, result != nil else { return }
        frozenRemaining = remaining
        didFinish = true
        timerTask?.cancel()
        timerTask = nil
        onFinished?()
    }

    /// 서버 시각을 단조 시각으로 바꾼다. 서버 시각을 맞추기 전이면 기기 시각으로 어림한다.
    private func instant(for date: Date) -> ContinuousClock.Instant {
        clockSession.serverInstant(for: date) ?? .now + .seconds(date.timeIntervalSinceNow)
    }

    /// 다시 보내도 소용없는 오류. 통신 실패와 그 밖의 서버 오류는 끝 시각 + 여유까지 다시 보낸다.
    private static func isPermanent(_ error: any Error) -> Bool {
        error is AppleBackendError || (error as? SupabaseService.ServiceError) == .notSignedIn
    }

    private static func message(_ error: any Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "서버에 보내지 못했다"
    }
}

private extension Duration {
    var timeInterval: TimeInterval { Double(components.seconds) + Double(components.attoseconds) / 1e18 }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
