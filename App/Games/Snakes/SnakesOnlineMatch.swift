import Foundation
import Observation
import GameCore

/// 서버가 굴리는 온라인 뱀주사위 한 판. 앱은 판 view(씨앗 없는 상태)를 받아 그리고, 굴림은 본 상태 번호와 함께 `snakes_roll`로 보낸다(눈은
/// 서버가 정한다). 2좌석은 두 사람 가위바위보(이긴 사람이 선·후), 3–4좌석은 여럿 가위바위보로 시작하고, 시계·자리 비움은 다른 온라인 판과 같은
/// 세션을 쓰며, 30초 대신 굴리기·서버 컴퓨터 굴림·정산은 서버가 한다. 시작 팝업은 기기마다 띄우고 서버는 기다리지 않는다.
@MainActor @Observable
final class SnakesOnlineMatch {
    let matchID: UUID
    let mySeat: Int
    let players: [SnakesSession.Seat]
    /// 판돈(사람마다 묶은 돈).
    let stake: Int
    private(set) var view: SnakesWire.State?
    /// 서버 행의 event_count. 굴릴 때 함께 보내 늦은 굴림을 서버가 거절한다.
    private(set) var revision = 0
    private(set) var opening: OpeningSession?
    private(set) var multiOpening: MultiOpeningSession?
    private(set) var isSending = false
    private(set) var lastError: String?
    /// 시작 팝업을 닫았는가. 처음 받은 판에 굴림이 없었으면 거짓으로 시작해 닫을 때까지 남는다(다시 연 판은 참).
    private(set) var introSeen = true
    /// 서버가 정산한 내 손익(받은 돈 − 판돈). 정산을 받기 전에는 nil.
    var settledNet: Int?
    var onFinished: (@MainActor () -> Void)?
    /// 새 상태의 굴림에서 이룬 미션 id를 알린다(오르는 길, 더블 둘, 내려가는 길 없이 이김). 어려움은 굴림 0부터 끊김 없이 받은 판만 준다.
    var onMissions: (@MainActor (Set<String>) -> Void)?
    /// 받은 굴림을 훑는 미션 기록기. 다시 연 판이나 못 메운 틈은 굴림 수가 맞지 않아 끊긴 것으로 남는다.
    private var missionTracker = SnakesMissionTracker()
    /// 이모지 반응. 컴퓨터가 아닌 다른 좌석이 하나라도 있을 때만 있다.
    let reactions: ReactionBoard?

    let clockSession: MatchClockSession
    private let transport: any TurnTransport
    private let backend: any SnakesBackend
    /// 사람 좌석의 보유금을 읽는 저장소.
    private let balances: SeatMoney?
    private var tasks: [Task<Void, Never>] = []
    private var refreshTask: Task<Void, Never>?
    private var refreshAgain = false
    private var didFinish = false
    private var receivedView = false
    private let pollInterval: Duration

    var serverEnd: ServerEnd? { clockSession.serverEnd }
    var currentSeat: Int? { serverEnd == nil && view?.winner == nil ? view?.turn : nil }
    /// 경기가 끝났거나(서버 끝·엔진의 이김) 내가 나갔다.
    var isFinished: Bool {
        if serverEnd != nil { return true }
        guard let view else { return false }
        return view.winner != nil || (view.left ?? []).contains(mySeat)
    }

    var clock: SnakesClockReading {
        SnakesClockReading(turn: { [clockSession] in clockSession.turnCountdown(for: $0) },
                           away: { [clockSession] in clockSession.awayCountdown(for: $0) })
    }

    init(matchID: UUID, mySeat: Int, players: [SnakesSession.Seat], stake: Int,
         transport: any TurnTransport, backend: any SnakesBackend, groupSeats: [GroupSeat]?, needsOpening: Bool,
         groupOpening: OpeningStatus? = nil, openingTiming: OpeningTiming = .standard, clockTiming: ClockTiming = .init(),
         pollInterval: Duration = .seconds(3), balances: SeatMoney? = nil) {
        self.balances = balances
        self.matchID = matchID
        self.mySeat = mySeat
        self.players = players
        self.stake = stake
        self.transport = transport
        self.backend = backend
        self.pollInterval = pollInterval
        let remotes = Dictionary(uniqueKeysWithValues: players.indices.filter { $0 != mySeat && !players[$0].isComputer }
            .map { ($0, players[$0].name) })
        reactions = remotes.isEmpty ? nil : ReactionBoard(localSeat: mySeat, remoteSeats: remotes, transport: transport)
        clockSession = MatchClockSession(transport: transport, localSeat: mySeat, timing: clockTiming)
        if needsOpening {
            if let groupSeats, groupSeats.count > 2 {
                var initial = OpeningStatus(round: 1, thrown: Array(repeating: false, count: groupSeats.count))
                initial.active = Array(groupSeats.indices)
                let session = MultiOpeningSession(seats: groupSeats, localSeat: mySeat, transport: transport,
                                                  initial: groupOpening ?? initial, revealDuration: openingTiming.reveal)
                session.deadline = { [weak self] in self?.clockSession.openingDeadline() }
                multiOpening = session
            } else {
                let session = OpeningSession(seatNames: players.map(\.name), mode: .online(localSeat: mySeat, transport: transport),
                                             timing: openingTiming)
                session.onDecided = { [weak self] opening in self?.decided(first: opening.firstSeat, clockwise: true) }
                session.onError = { [weak self] error in self?.lastError = error }
                opening = session
            }
        }
        clockSession.onInputAvailability = { [weak self] value in self?.opening?.setOnlineActive(value) }
        // 서버가 끝낸 판(시간 초과·자리 비움·계정 삭제)은 진 좌석을 내보낸 마지막 쓰기가 있을 수 있으므로 view도 다시 읽는다.
        clockSession.onEnd = { [weak self] in
            self?.noteFinished()
            self?.refresh()
        }
        // 시계가 바뀌면(차례가 넘어가거나 서버가 대신 굴리면) 행 방송을 놓쳤어도 다시 읽는다.
        clockSession.onClock = { [weak self] in self?.refresh() }
    }

    /// 화면 모형. 선이 정해지기 전이면 nil이다. 끝났거나 내가 나갔으면 결과(정산한 손익)를 싣는다.
    var model: SnakesTableModel? {
        guard let view, let state = view.state() else { return nil }
        // 결과는 서버가 정산한 손익을 받은 뒤에만 보인다. 이김은 손익의 부호다.
        // 서버가 엔진 밖에서 끝낸 판(2좌석 계정 삭제)은 엔진의 이긴 사람이 없으므로 서버의 이긴 사람을 1등으로 매긴다.
        var ranked = state
        if ranked.winner == nil, let winner = serverEnd?.winnerSeat, (0..<ranked.players).contains(winner) { ranked.winner = winner }
        let result: SnakesTableModel.Result? = isFinished
            ? settledNet.map { .init(won: $0 > 0, reward: nil, ranking: SnakesSession.ranking(ranked), net: $0) } : nil
        var online = SnakesTableModel.Online(stake: stake, present: [:], isFinished: isFinished)
        for (seat, player) in players.enumerated() where !player.isComputer {
            online.present[seat] = seat == mySeat ? true : (clockSession.clock?.present[safe: seat] ?? true)
        }
        guard var model = SnakesSession.model(view: view, mySeat: mySeat, players: players, introSeen: introSeen, result: result,
                                              online: online) else { return nil }
        // 사람 좌석의 보유금. 컴퓨터 좌석과 아직 읽지 못한 좌석은 비어 있다.
        if let money = balances?.money {
            for index in model.seats.indices where !model.seats[index].isComputer { model.seats[index].money = money[model.seats[index].seat] }
        }
        // 온라인의 시작 팝업은 남이 굴려도 닫을 때까지 남는다.
        model.showsIntro = !introSeen
        if currentSeat != mySeat || isSending || !clockSession.acceptsInput || isFinished || !introSeen { model.canRoll = false }
        return model
    }

    func start() {
        clockSession.start()
        opening?.start()
        multiOpening?.start()
        balances?.start()
        reactions?.start()
        let transport = transport
        tasks.append(Task { [weak self] in
            for await status in transport.openingStatus {
                guard !Task.isCancelled, let self else { return }
                if let first = status.firstSeat { self.decided(first: first, clockwise: (status.direction ?? 1) != -1) }
            }
        })
        tasks.append(Task { [weak self] in
            for await update in transport.incoming {
                guard !Task.isCancelled, let self else { return }
                if update.eventCount > self.revision { self.refresh() }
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
        tasks.forEach { $0.cancel() }
        tasks = []
        refreshTask?.cancel()
        clockSession.stop()
        opening?.stop()
        multiOpening?.stop()
        balances?.stop()
        reactions?.stop()
    }

    func setOnScreen(_ value: Bool) { clockSession.setOnScreen(value) }

    /// 화면이 사건 재생을 마쳤다. 서버가 컴퓨터를 굴리므로 할 일은 없다(기기 안 판과 같은 입구를 둔다).
    func didFinishPresenting() {}

    /// 선이 정해지면 서버는 그 자리에서 판을 열었으므로 판을 읽는다.
    private func decided(first: Int, clockwise: Bool) {
        if let session = opening { session.stop(); opening = nil }
        Task { [weak self, backend, matchID] in
            await backend.openingDecided(first: first, clockwise: clockwise, match: matchID)
            self?.refresh()
        }
    }

    /// 서버의 판 view를 다시 읽는다. 겹친 요청은 하나로 모은다.
    func refresh() {
        if refreshTask != nil { refreshAgain = true; return }
        refreshTask = Task { [weak self] in
            var failures = 0
            while let self, !Task.isCancelled {
                self.refreshAgain = false
                do {
                    self.apply(try await self.backend.state(match: self.matchID))
                    failures = 0
                } catch {
                    failures += 1
                    if failures < 5 {
                        try? await Task.sleep(for: .milliseconds(300 * failures))
                        self.refreshAgain = true
                    }
                }
                if !self.refreshAgain { break }
            }
            self?.refreshTask = nil
        }
    }

    private func apply(_ snapshot: SnakesSnapshot) {
        guard snapshot.revision >= revision else { return }
        // 같은 상태 번호를 다시 읽거나(주기 읽기·시계·굴림 응답) 내가 이미 빠진 판이면 판은 그대로 두고 시계와 끝 알림만 갱신한다.
        // 앞의 것은 이어 붙인 사건을 마지막 쓰기의 사건으로 덮어 한 번 더 재생하지 않게 하고, 뒤의 것은 나간 순간의 판으로 결과를 고정한다.
        let frozen = view.map { ($0.left ?? []).contains(mySeat) } ?? false
        if view != nil, snapshot.revision == revision || frozen {
            revision = snapshot.revision
            clockSession.noteTurn(eventCount: revision, seat: currentSeat, turnID: revision)
            balances?.noteTurn(currentSeat)
            reactions?.noteTurn(currentSeat, eventCount: revision)
            if isFinished { noteFinished() }
            return
        }
        let old = revision
        revision = snapshot.revision
        var next = snapshot.view
        // 방송을 놓치거나 화면이 잠겨 쓰기를 건너뛰었으면 그 사이 쓰기들의 사건을 최근 목록에서 이어 붙여 차례대로 재생하고,
        // 가장 새 쓰기가 목록에 없으면(여덟보다 많이 놓침) 그 view의 사건만 둔다.
        if old > 0, snapshot.revision > old + 1, var view = next, let recent = snapshot.recent {
            let missed = recent.filter { $0.revision > old }.sorted { $0.revision < $1.revision }
            if missed.last?.revision == snapshot.revision, missed.first?.revision == old + 1 {
                view.events = missed.flatMap(\.events)
                next = view
            }
        }
        // 처음 받은 판에 굴림이 없거나, 판을 연 쓰기(상태 번호 1)면 시작 팝업을 띄운다. 컴퓨터가 선이면 서버가 판을 연 쓰기에서
        // 사람 차례까지 굴리므로 굴림 수만으로는 처음인지 알 수 없다.
        if let next, !receivedView {
            receivedView = true
            introSeen = next.rolls > 0 && snapshot.revision > 1
        }
        if let state = next?.state(), view?.state()?.map != state.map { SnakesAssets.warm(state.map) }
        view = next
        if let next {
            if let state = next.state() {
                let ids = missionTracker.feed(state, seat: mySeat)
                if !ids.isEmpty { onMissions?(ids) }
            } else {
                // 읽지 못한 사건이 있으면 그 굴림을 놓친 것이다.
                missionTracker.breakChain()
            }
        }
        // 다시 연 판은 선이 이미 정해졌다.
        if view != nil {
            if let session = opening { session.stop(); opening = nil }
            if let session = multiOpening { session.stop(); multiOpening = nil }
        }
        clockSession.noteTurn(eventCount: revision, seat: currentSeat, turnID: revision)
        balances?.noteTurn(currentSeat)
        reactions?.noteTurn(currentSeat, eventCount: revision)
        if isFinished { noteFinished() }
    }

    private func noteFinished() {
        guard isFinished, !didFinish else { return }
        didFinish = true
        balances?.noteFinished()
        onFinished?()
    }

    /// 이모지를 보낸다. 판정·간격에 걸리거나 내가 판에서 나갔으면 거짓이다.
    @discardableResult
    func sendReaction(_ text: String) -> Bool {
        guard !(view?.left ?? []).contains(mySeat) else { return false }
        return reactions?.send(text, eventCount: revision) ?? false
    }

    /// 화면의 굴리기·팝업 닫기·나가기. 낡은 상태 번호로 거절되면 오류 없이 최신 상태를 다시 읽는다. 나가기는 서버 `leave_match`이고
    /// 판 화면에 남아 정산한 결과를 기다린다.
    func perform(_ action: SnakesTableAction) async {
        switch action {
        case .dismissIntro:
            introSeen = true
        case .leave:
            guard !isFinished else { return }
            try? await transport.leaveMatch()
            await backend.left(match: matchID)
            refresh()
        case .roll:
            guard !isSending, introSeen, !isFinished, currentSeat == mySeat, clockSession.acceptsInput else { return }
            isSending = true
            defer { isSending = false }
            do {
                apply(try await backend.roll(match: matchID, revision: revision))
                lastError = nil
            } catch {
                if let error = error as? SnakesBackendError, error == .staleRevision || error == .notYourTurn {
                    lastError = nil
                } else {
                    lastError = (error as? LocalizedError)?.errorDescription ?? "굴림을 보내지 못했다"
                }
                if let snapshot = try? await backend.state(match: matchID) { apply(snapshot) }
            }
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
