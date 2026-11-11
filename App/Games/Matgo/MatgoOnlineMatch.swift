import Foundation
import Observation
import GameCore

/// 서버가 패를 쥐는 온라인 맞고 한 판. 앱은 공개 투영과 내 손패만 받아 그리고, 수는 본 상태 번호와 함께 `matgo_move`로 보낸다.
/// 선공 가위바위보·시계·자리 비움은 다른 온라인 판과 같은 세션을 쓰고, 시간 초과 대신 두기와 정산은 서버가 한다.
@MainActor @Observable
final class MatgoOnlineMatch {
    let matchID: UUID
    let mySeat: Int
    let players: [MatgoSession.Seat]
    /// 점당 금액.
    let pointValue: Int
    private(set) var view: MatgoWire.View?
    private(set) var hand: [HwatuCard] = []
    /// 서버 행의 event_count. 수를 보낼 때 함께 보내 늦은 수를 서버가 거절한다.
    private(set) var revision = 0
    private(set) var opening: OpeningSession?
    private(set) var isSending = false
    private(set) var lastError: String?
    /// 서버가 정산한 내 쪽 돈(+/-). 정산을 받기 전에는 nil.
    var settledMoney: Int?
    private(set) var opponentPresent = true
    var onFinished: (@MainActor () -> Void)?
    /// 판이 끝났을 때 이룬 미션 id를 한 번 알린다. 서버가 끝낸 판(시간 초과·자리 비움·나감)은 이겨야 하는 미션을 주지 않고,
    /// 내가 진 쪽이면 아무것도 알리지 않는다.
    var onMissions: (@MainActor (Set<String>) -> Void)?
    /// 이모지 반응. 상대 좌석(`1 − mySeat`)과 주고받는다.
    let reactions: ReactionBoard?

    let clockSession: MatchClockSession
    private let transport: any TurnTransport
    private let backend: any MatgoBackend
    /// 두 좌석의 보유금을 읽는 저장소.
    private let balances: SeatMoney?
    private var tasks: [Task<Void, Never>] = []
    private var refreshTask: Task<Void, Never>?
    private var refreshAgain = false
    private var didFinish = false
    private let pollInterval: Duration

    var serverEnd: ServerEnd? { clockSession.serverEnd }
    var clock: MatchClock? { clockSession.clock }

    /// 나가거나 시간 초과·자리 비움으로 진 사람이 내는 점수. 한 판 최대 금액(`StakeRules.maxHold`)과 같은 점당 × 100이다.
    static let leavePoints = 100

    /// 그리기 전용 엔진 상태(상대 손패·더미는 장수만 맞춘 자리표). 나누기 전이면 nil.
    var state: Matgo.State? { view.map { Matgo.State(view: $0, hand: hand, seat: mySeat) } }
    var currentSeat: Int? { serverEnd == nil ? state.flatMap(Matgo.currentSeat) : nil }
    var isFinished: Bool { view?.result != nil || serverEnd != nil }

    init(matchID: UUID, mySeat: Int, players: [MatgoSession.Seat], pointValue: Int, needsOpening: Bool,
         transport: any TurnTransport, backend: any MatgoBackend,
         openingTiming: OpeningTiming = .standard, clockTiming: ClockTiming = .init(), pollInterval: Duration = .seconds(3),
         balances: SeatMoney? = nil) {
        self.pollInterval = pollInterval
        self.balances = balances
        self.matchID = matchID
        self.mySeat = mySeat
        self.players = players
        self.pointValue = pointValue
        self.transport = transport
        self.backend = backend
        let other = 1 - mySeat
        reactions = players.indices.contains(other)
            ? ReactionBoard(localSeat: mySeat, remoteSeat: other, remoteName: players[other].name, transport: transport) : nil
        clockSession = MatchClockSession(transport: transport, localSeat: mySeat, timing: clockTiming)
        if needsOpening {
            let session = OpeningSession(seatNames: players.map(\.name), mode: .online(localSeat: mySeat, transport: transport),
                                         timing: openingTiming)
            session.onDecided = { [weak self] opening in self?.decided(opening) }
            session.onError = { [weak self] error in self?.lastError = error }
            opening = session
        }
        clockSession.onInputAvailability = { [weak self] value in self?.opening?.setOnlineActive(value) }
        clockSession.onEnd = { [weak self] in self?.noteFinished() }
        // 시계가 바뀌면(차례가 넘어가거나 서버가 대신 두면) 행 방송을 놓쳤어도 다시 읽는다.
        clockSession.onClock = { [weak self] in self?.refresh() }
    }

    /// 화면 모형. 서버가 끝낸 판(시간 초과·자리 비움·나감)은 엔진 결과가 없으므로 이긴 좌석과 그 판의 최대 금액(100점)으로 결과를 만든다.
    var model: MatgoTableModel? {
        guard let state else { return nil }
        var model = MatgoSession.model(state, mySeat: mySeat, players: players, pointValue: pointValue)
        // 두 좌석의 보유금(쓸 수 있는 돈 + 묶인 돈)은 서버에서 읽은 값으로 채운다. 아직 읽지 못한 좌석은 받은 값 그대로다.
        if let money = balances?.money {
            model.me.money = money[mySeat] ?? model.me.money
            model.opponent.money = money[1 - mySeat] ?? model.opponent.money
        }
        if currentSeat != mySeat || isSending || !clockSession.acceptsInput { model.isMyTurn = false }
        if let end = serverEnd, end.reason != .void, model.result == nil {
            // 진 사람은 쌓인 나가리와 상관없이 점당 × 100을 낸다.
            model.result = MatgoTableModel.Result(winner: end.winnerSeat, points: Self.leavePoints, multipliers: [],
                                                  totalMultiplier: 1, money: nil, isChongtong: false, goFactor: 1, nagariFactor: 1)
            model.prompt = .none
        }
        // 서버는 진 사람 묶음(최대 점당 × 100)까지만 옮기므로 받을 돈을 그 한도로 자르고, 결과 돈은 정산을 받은 뒤에만 보인다.
        if case .goStop(let score, let points, let amount?, let goCount) = model.prompt {
            model.prompt = .goStop(score: score, stopPoints: points, stopAmount: min(amount, pointValue * 100), goCount: goCount)
        }
        model.result?.money = settledMoney
        // 나가면(시간 초과·자리 비움 포함) 남은 사람이 이기고 나는 그 판의 최대 금액인 점당 × 100을 낸다.
        let other = 1 - mySeat
        let present = clock.flatMap { $0.present.indices.contains(other) ? $0.present[other] : nil } ?? opponentPresent
        model.online = MatgoTableModel.Online(leavePenalty: pointValue * Self.leavePoints, opponentPresent: present, pointValue: pointValue)
        return model
    }

    func start() {
        clockSession.start()
        opening?.start()
        balances?.start()
        reactions?.start()
        let transport = transport
        tasks.append(Task { [weak self] in
            for await status in transport.openingStatus {
                guard !Task.isCancelled, let self else { return }
                if let value = status.decision { self.decided(value) }
            }
        })
        tasks.append(Task { [weak self] in
            for await update in transport.incoming {
                guard !Task.isCancelled, let self else { return }
                if update.eventCount > self.revision { self.refresh() }
            }
        })
        tasks.append(Task { [weak self] in
            for await present in transport.presence {
                guard !Task.isCancelled, let self else { return }
                self.opponentPresent = !present.isEmpty
                self.opening?.opponentPresent = self.opponentPresent
            }
        })
        // 행 방송은 참가자가 보낸 위조 방송으로 거르기가 막힐 수 있으므로, 끝날 때까지 주기적으로도 읽는다.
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
        balances?.stop()
        reactions?.stop()
    }

    func setOnScreen(_ value: Bool) { clockSession.setOnScreen(value) }

    /// 선이 정해지면 서버는 그 자리에서 섞어 나눴으므로 내 손패를 읽는다.
    private func decided(_ value: Opening) {
        guard let session = opening else { return }
        session.resolve(value)
        session.stop()
        opening = nil
        Task { [weak self, backend, matchID] in
            await backend.openingDecided(value, match: matchID)
            self?.refresh()
        }
    }

    /// 서버의 공개 투영과 내 손패를 다시 읽는다. 겹친 요청은 하나로 모은다.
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
                    // 일시적인 망 오류는 짧게 쉬었다 다시 읽는다. 그 뒤로는 주기적 읽기가 잇는다.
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

    private func apply(_ snapshot: MatgoSnapshot) {
        guard snapshot.revision >= revision else { return }
        revision = snapshot.revision
        view = snapshot.view
        hand = snapshot.hand
        // 다시 연 판은 선공이 이미 정해졌다.
        if view != nil, let session = opening { session.stop(); opening = nil }
        clockSession.noteTurn(eventCount: revision, seat: currentSeat, turnID: revision)
        balances?.noteTurn(currentSeat)
        reactions?.noteTurn(currentSeat, eventCount: revision)
        if view?.result != nil { noteFinished() }
    }

    private func noteFinished() {
        guard isFinished, !didFinish else { return }
        didFinish = true
        balances?.noteFinished()
        reportMissions()
        onFinished?()
    }

    /// 끝난 판의 공개 투영으로 미션을 판정한다. 화면 모형은 서버가 끝낸 판에 100점짜리 결과를 싣지만, 판정은 엔진 결과(`view.result`)만
    /// 보고 서버가 끝낸 판에서는 그것도 보지 않는다. 온라인 맞고의 상대는 늘 사람이다.
    private func reportMissions() {
        guard let view, MissionReport.serverEndCounts(serverEnd, mySeat: mySeat) else { return }
        let ids = MissionJudge.matgo(view: view, seat: mySeat, rivals: [.person], engineEnded: serverEnd == nil)
        if !ids.isEmpty { onMissions?(ids) }
    }

    /// 내 수를 보낸다. 낡은 상태 번호로 거절되면 오류 없이 최신 상태를 다시 읽는다.
    func send(_ move: Matgo.Move) async {
        guard !isSending, currentSeat == mySeat else { return }
        isSending = true
        defer { isSending = false }
        do {
            apply(try await backend.move(match: matchID, revision: revision, move: MatgoWire.Move(move)))
            lastError = nil
        } catch {
            if let error = error as? MatgoBackendError, error == .staleRevision || error == .notYourTurn {
                lastError = nil
            } else {
                lastError = (error as? LocalizedError)?.errorDescription ?? "수를 보내지 못했다"
            }
            if let snapshot = try? await backend.hand(match: matchID) { apply(snapshot) }
        }
    }

    /// 이모지를 보낸다. 판정·간격에 걸리면 거짓이다. 차례 기준 수는 서버 상태 번호다.
    @discardableResult
    func sendReaction(_ text: String) -> Bool {
        reactions?.send(text, eventCount: revision) ?? false
    }

    /// 판을 나간다. 첫 수 전이면 무효, 그 뒤면 남은 사람이 이긴다(서버 `leave_match`).
    func leave() async {
        try? await transport.leaveMatch()
    }
}
