import Foundation
import Observation
import GameCore

/// 서버가 패를 쥐는 온라인 섯다 한 판. 앱은 공개 view와 이번 판의 내 패만 받아 그리고, 수는 본 상태 번호와 함께 `seotda_move`로
/// 보낸다. 2좌석은 두 사람 가위바위보(이긴 사람이 선·후), 3–4좌석은 여럿 가위바위보(이긴 사람이 선이고 방향을 고른다)로 시작하고,
/// 시계·자리 비움은 다른 온라인 판과 같은 세션을 쓰며, 30초 대신 고르기·정산·서버 컴퓨터의 수는 서버가 한다.
@MainActor @Observable
final class SeotdaOnlineMatch {
    let matchID: UUID
    let mySeat: Int
    let players: [SeotdaSession.Seat]
    /// 판돈(앤티)과 내가 묶은 돈(시작할 때의 판 칩).
    let stake: Int
    let held: Int
    private(set) var view: SeotdaWire.View?
    private(set) var hand: [HwatuCard] = []
    /// 서버 행의 event_count. 수를 보낼 때 함께 보내 늦은 수를 서버가 거절한다.
    private(set) var revision = 0
    private(set) var opening: OpeningSession?
    private(set) var multiOpening: MultiOpeningSession?
    private(set) var isSending = false
    private(set) var lastError: String?
    /// 서버가 정산한 내 손익(돌려받은 돈 − 묶은 돈). 정산을 받기 전에는 nil.
    var settledNet: Int?
    private(set) var present: [Int: Bool] = [:]
    var onFinished: (@MainActor () -> Void)?
    /// 새 상태의 사건에서 이룬 미션 id를 알린다(공개에서 이김, 땡으로 이김, 큰 판). 같은 상태를 다시 읽을 때는 부르지 않는다.
    var onMissions: (@MainActor (Set<String>) -> Void)?
    /// 이모지 반응. 컴퓨터가 아닌 다른 좌석이 하나라도 있을 때만 있다. 베팅마다 차례가 바뀌므로 배지는 손이 바뀔 때 지운다.
    let reactions: ReactionBoard?

    let clockSession: MatchClockSession
    private let transport: any TurnTransport
    private let backend: any SeotdaBackend
    /// 사람 좌석의 보유금을 읽는 저장소.
    private let balances: SeatMoney?
    private var tasks: [Task<Void, Never>] = []
    private var refreshTask: Task<Void, Never>?
    private var refreshAgain = false
    private var didFinish = false
    private let pollInterval: Duration

    var serverEnd: ServerEnd? { clockSession.serverEnd }
    var currentSeat: Int? { serverEnd == nil ? view?.turn : nil }
    /// 경기가 끝났거나(서버 끝·혼자 남음) 내가 일어났다.
    var isFinished: Bool {
        if serverEnd != nil { return true }
        guard let view else { return false }
        return view.turn == nil || !(view.seated.indices.contains(mySeat) && view.seated[mySeat])
    }

    var clock: SeotdaClockReading {
        SeotdaClockReading(turn: { [clockSession] in clockSession.turnCountdown(for: $0) },
                           away: { [clockSession] in clockSession.awayCountdown(for: $0) })
    }

    init(matchID: UUID, mySeat: Int, players: [SeotdaSession.Seat], stake: Int, held: Int,
         transport: any TurnTransport, backend: any SeotdaBackend, groupSeats: [GroupSeat]?, needsOpening: Bool,
         groupOpening: OpeningStatus? = nil, openingTiming: OpeningTiming = .standard, clockTiming: ClockTiming = .init(),
         pollInterval: Duration = .seconds(3), balances: SeatMoney? = nil) {
        self.balances = balances
        self.matchID = matchID
        self.mySeat = mySeat
        self.players = players
        self.stake = stake
        self.held = held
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
                session.onDecided = { [weak self] opening in self?.decided(dealer: opening.firstSeat, clockwise: true) }
                session.onError = { [weak self] error in self?.lastError = error }
                opening = session
            }
        }
        clockSession.onInputAvailability = { [weak self] value in self?.opening?.setOnlineActive(value) }
        clockSession.onEnd = { [weak self] in self?.noteFinished() }
        // 시계가 바뀌면(차례가 넘어가거나 서버가 대신 고르면) 행 방송을 놓쳤어도 다시 읽는다.
        clockSession.onClock = { [weak self] in self?.refresh() }
    }

    /// 화면 모형. 나누기 전이면 nil이다. 끝났거나 내가 일어났으면 결과(정산한 손익)를 싣는다.
    var model: SeotdaTableModel? {
        guard let view else { return nil }
        // 결과는 서버가 정산한 손익을 받은 뒤에만 보인다(그 전에 "짐"·"한 판 더"를 보이지 않는다). 이김은 손익의 부호다.
        let result: SeotdaTableModel.Result? = isFinished ? settledNet.map { .init(won: $0 > 0, reward: nil, net: $0) } : nil
        let leave = SeotdaSession.leaveTerms(view, seat: mySeat)
        var online = SeotdaTableModel.Online(stake: stake, present: [:], held: held, leaveCost: leave.cost, leaveReturn: leave.returned)
        for (seat, player) in players.enumerated() where !player.isComputer {
            online.present[seat] = seat == mySeat ? true : (matchClock?.present[safe: seat] ?? present[seat] ?? true)
        }
        var model = SeotdaSession.model(view: view, hand: hand, mySeat: mySeat, players: players, result: result, online: online)
        // 사람 좌석의 보유금(판 칩과 따로 보인다). 컴퓨터 좌석과 아직 읽지 못한 좌석은 비어 있다.
        if let money = balances?.money {
            for index in model.seats.indices where !model.seats[index].isComputer { model.seats[index].money = money[model.seats[index].seat] }
        }
        if currentSeat != mySeat || isSending || !clockSession.acceptsInput {
            model.buttons = model.buttons.map { var b = $0; b.isEnabled = false; return b }
        }
        return model
    }

    private var matchClock: MatchClock? { clockSession.clock }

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
                if let first = status.firstSeat {
                    self.decided(dealer: first, clockwise: (status.direction ?? 1) != -1)
                }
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

    /// 화면이 사건 재생을 마쳤다. 서버가 컴퓨터를 두므로 할 일은 없다(기기 안 판과 같은 입구를 둔다).
    func didFinishPresenting() {}

    /// 선이 정해지면 서버는 그 자리에서 섞어 나눴으므로 내 패를 읽는다.
    private func decided(dealer: Int, clockwise: Bool) {
        if let session = opening { session.stop(); opening = nil }
        Task { [weak self, backend, matchID] in
            await backend.openingDecided(dealer: dealer, clockwise: clockwise, match: matchID)
            self?.refresh()
        }
    }

    /// 서버의 공개 view와 내 패를 다시 읽는다. 겹친 요청은 하나로 모은다.
    func refresh() {
        if refreshTask != nil { refreshAgain = true; return }
        refreshTask = Task { [weak self] in
            var failures = 0
            while let self, !Task.isCancelled {
                self.refreshAgain = false
                do {
                    self.apply(try await self.backend.hand(match: self.matchID))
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

    private func apply(_ snapshot: SeotdaSnapshot) {
        guard snapshot.revision >= revision else { return }
        // 같은 상태 번호를 다시 읽으면(주기 읽기·시계·수 응답) 판은 그대로 두어, 이어 붙여 재생한 사건을 마지막 쓰기의 사건으로
        // 덮어 한 번 더 재생하지 않게 한다.
        if view != nil, snapshot.revision == revision {
            clockSession.noteTurn(eventCount: revision, seat: currentSeat, turnID: revision)
            balances?.noteTurn(currentSeat)
            reactions?.noteHand(view?.handNumber, eventCount: revision)
            if isFinished { noteFinished() }
            return
        }
        let old = revision
        revision = snapshot.revision
        var next = snapshot.view
        // 방송을 놓치거나 화면이 잠겨 쓰기를 건너뛰었으면, 그 사이 쓰기들의 사건을 최근 목록에서 이어 붙여 차례대로 재생한다.
        if old > 0, snapshot.revision > old + 1, var view = next, let recent = snapshot.recent {
            let missed = recent.filter { $0.revision > old }.sorted { $0.revision < $1.revision }
            if missed.last?.revision == snapshot.revision {
                view.events = missed.flatMap(\.events)
                next = view
            }
        }
        view = next
        hand = snapshot.hand
        // 이 쓰기(이어 붙였으면 놓친 쓰기들)의 사건만 훑으므로 같은 손을 두 번 세지 않는다.
        if let next {
            let ids = MissionJudge.seotda(events: next.events.compactMap(\.event), seat: mySeat, ante: next.ante)
            if !ids.isEmpty { onMissions?(ids) }
        }
        // 다시 연 판은 선이 이미 정해졌다.
        if view != nil {
            if let session = opening { session.stop(); opening = nil }
            if let session = multiOpening { session.stop(); multiOpening = nil }
        }
        clockSession.noteTurn(eventCount: revision, seat: currentSeat, turnID: revision)
        balances?.noteTurn(currentSeat)
        reactions?.noteHand(view?.handNumber, eventCount: revision)
        if isFinished { noteFinished() }
    }

    private func noteFinished() {
        guard isFinished, !didFinish else { return }
        didFinish = true
        balances?.noteFinished()
        onFinished?()
    }

    /// 이모지를 보낸다. 판정·간격에 걸리거나 내가 자리에서 일어났으면(나갔거나 판 칩이 떨어졌으면) 거짓이다.
    @discardableResult
    func sendReaction(_ text: String) -> Bool {
        if let view, !(view.seated.indices.contains(mySeat) && view.seated[mySeat]) { return false }
        return reactions?.send(text, eventCount: revision) ?? false
    }

    /// 화면의 고르기. 낡은 상태 번호로 거절되면 오류 없이 최신 상태를 다시 읽는다. 나가기는 서버 `leave_match`다.
    func perform(_ action: SeotdaTableAction) async {
        switch action {
        case .leave:
            try? await transport.leaveMatch()
            await backend.left(match: matchID)
            refresh()
        case .bet(let move):
            guard !isSending, currentSeat == mySeat else { return }
            isSending = true
            defer { isSending = false }
            do {
                apply(try await backend.move(match: matchID, revision: revision, move: move))
                lastError = nil
            } catch {
                if let error = error as? SeotdaBackendError, error == .staleRevision || error == .notYourTurn {
                    lastError = nil
                } else {
                    lastError = (error as? LocalizedError)?.errorDescription ?? "수를 보내지 못했다"
                }
                if let snapshot = try? await backend.hand(match: matchID) { apply(snapshot) }
            }
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
