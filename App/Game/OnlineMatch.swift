import Foundation
import GameCore
import Observation

/// 요트가 아닌 게임의 세션. 로그·검증·전송·원격 재생·접속 상태를 맡고, 화면은 `onRemoteMove`로 상대 수를 그린다.
/// 로컬 2인은 전송이 nil인 같은 객체이며 수마다 좌석이 바뀐다. 전송과 컴퓨터가 함께 있으면 토너먼트의 컴퓨터 좌석 판이라
/// 사람 기기가 컴퓨터 수도 서버에 올리고, 관전 판(`spectating`)은 쓰기 없이 두 대국자의 수만 재생한다.
@MainActor
@Observable
final class OnlineMatch<G: Game> {
    let mode: GameMode
    let participants: [Participant]
    private(set) var log: MoveLog<G>
    var state: G.State { log.state }
    private(set) var opening: OpeningSession?
    var currentSeat: Int? { log.needsOpening || openingConflict || serverEnd != nil ? nil : G.currentSeat(state) }
    var outcome: Outcome? {
        if let end = serverEnd { return end.winnerSeat.map { .win(seat: $0) } ?? .draw }
        return G.outcome(state)
    }
    private let clockSession: MatchClockSession
    private let substitute: (@Sendable (G.State) -> G.Move)?
    var clock: MatchClock? { clockSession.clock }
    var serverEnd: ServerEnd? { clockSession.serverEnd }
    func turnCountdown(for seat: Int) -> OpeningSession.Countdown? { clockSession.turnCountdown(for: seat) }
    func awayCountdown(for seat: Int) -> OpeningSession.Countdown? { clockSession.awayCountdown(for: seat) }
    func setOnScreen(_ value: Bool) {
        clockSession.setOnScreen(value)
        opening?.setOnlineActive(value && clockSession.acceptsInput)
    }


    /// 원격 재생 중이면 참. 입력을 잠근다.
    private(set) var isReplaying = false
    private(set) var opponentPresent = false
    private(set) var isConnected = true
    private(set) var lastTransportError: String?

    struct RemoteMove: Equatable {
        let id = UUID()
        let seat: Int
        let move: G.Move
    }
    /// 상대가 방금 둔 수. 화면이 팝업으로 알린다.
    private(set) var lastRemoteMove: RemoteMove?
    /// 이모지 반응. 온라인이고 원격 좌석이 있을 때만 있다.
    let reactions: ReactionBoard?
    /// 이 판의 판돈. 판돈 없는 판과 로컬 판은 nil이다. 화면 머리의 글자는 `StakeRules.label(for:stake:)`가 만들고,
    /// 토너먼트 대진 판은 화면이 `TournamentMatchContext.pot`(모인 돈)을 대신 보인다.
    let stake: Int?
    /// 좌석 보유금을 읽는 저장소. 서버 판에만 있다(컴퓨터 대전·같은 기기 대전은 nil).
    private let balances: SeatMoney?
    /// 좌석 → 보유금(쓸 수 있는 돈 + 묶인 돈). 사람 좌석만 있고, 아직 읽지 못했거나 서버 판이 아니면 비어 있다.
    /// 화면은 이름 옆에 `🪙 금액`으로 보인다(내 좌석 포함).
    var seatMoney: [Int: Int] {
        (balances?.money ?? [:]).filter { participants.indices.contains($0.key) && !participants[$0.key].isBot }
    }

    /// 컴퓨터 상대. 앉은 좌석, 생각하는 척하는 시간(초), 지금 상태에서 수를 고르는 함수를 든다.
    /// 수 고르기는 메인 액터 밖에서 돌므로 상태만 받아 수를 돌려주는 순수 함수여야 한다.
    struct Computer: Sendable {
        let seat: Int
        let thinking: ClosedRange<Double>
        /// 그 판에서 생각하기 전에 더 쉬는 초. 알까기 라운드 결과처럼 사람이 읽을 시간이 필요한 판에 쓴다.
        var pause: @Sendable (G.State) -> Double = { _ in 0 }
        let choose: @Sendable (G.State) -> G.Move
    }
    private let computer: Computer?
    /// 토너먼트에서 떨어진 사람이 남의 대진 판을 보는 중이다. 내 좌석이 없고, 수·반응·손놀림·접속 소식을 보내지 않는다.
    let isSpectating: Bool
    /// 컴퓨터 좌석이 있는 서버 판인가. 상대(컴퓨터)는 늘 자리에 있고, 컴퓨터 수도 사람 수와 같은 길로 올린다.
    private var isServerBotMatch: Bool { computer != nil && transport != nil }
    /// 컴퓨터가 생각하는 중이면 참. 화면은 "컴퓨터가 생각 중"을 보인다.
    private(set) var isComputerThinking = false
    /// 참이면 화면이 사람의 수를 연출한 뒤 `didFinishPresenting()`을 부르고, 컴퓨터는 그때부터 생각한다.
    /// 컵퐁 던지기와 알까기 튕김은 수가 먼저 기록되고 연출이 뒤따르기 때문이다.
    var archeryVenue: String?
    var presentsLocalMoves = false
    /// 연출 알림을 기다리는 가장 긴 시간. 화면이 알리지 못해도 컴퓨터가 멈춰 있지 않게 한다.
    var presentationTimeout: Duration = .seconds(8)
    private var awaitingPresentation = false
    private var computerTask: Task<Void, Never>?
    /// 상대가 지금 하고 있는 것(확정 전의 손놀림). 게임별 JSON이며, 내 로그와 같은 수 위의 것이고 재생 중이 아닐 때만 있다.
    /// 상대 수가 오면 그 전의 손놀림은 수가 맞지 않아 저절로 사라지고, 같은 좌석이 이어 두며 먼저 보낸 다음 수의 손놀림은
    /// 재생이 끝나 로그가 따라잡으면 그때 보인다.
    var remoteLive: Data? {
        guard let remoteFrame, remoteFrame.eventCount == log.moves.count, !isReplaying else { return nil }
        return remoteFrame.state
    }
    /// 받은 마지막 프레임. 내 로그보다 앞선 수의 것도 들고 있는다.
    private var remoteFrame: LiveFrame?

    /// 상대 수를 화면에서 재생한다. 끝날 때까지 다음 수를 넘기지 않는다.
    var onRemoteMove: (@MainActor (G.Move, ThrowHint?) async -> Void)?
    /// 로그가 바뀌었다. 로컬 판은 저장하고, 끝났으면 nil을 준다.
    var onLogChanged: (@MainActor (Data?) -> Void)?
    /// 판이 끝났다. 한 판에 한 번만 부른다 — 컨테이너가 전적을 다시 읽는다.
    var onFinished: (@MainActor () -> Void)?
    private var didNotifyFinished = false

    private let transport: (any TurnTransport)?
    private var openingConflict = false
    private var openingTask: Task<Void, Never>?
    private var listenTask: Task<Void, Never>?
    private var presenceTask: Task<Void, Never>?
    private var connectionTask: Task<Void, Never>?
    private var replayTask: Task<Void, Never>?
    private var liveTask: Task<Void, Never>?
    private var hints: [ThrowHint] = []

    /// 순간 상태를 묶는 간격. 이보다 자주 바뀌면 간격이 찰 때 가장 최근 값만 보낸다.
    static var liveInterval: Duration { .milliseconds(100) }
    /// 키 순서를 고정한다. 같은 값이 인코딩마다 다른 바이트가 되면 "같은 값은 다시 보내지 않는다"가 깨진다.
    private static var liveEncoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }
    /// 마지막으로 보낸 프레임과 그 시각. 같은 프레임은 다시 보내지 않는다.
    private var liveLastSent: LiveFrame?
    private var liveLastSentAt: ContinuousClock.Instant?
    /// 간격이 차기를 기다리는 가장 최근 값.
    private var livePending: LiveFrame?
    private var liveFlushTask: Task<Void, Never>?
    /// 보내기 사슬의 끝. 앞의 보내기가 끝난 뒤 이어 보내야 손을 뗀 nil이 앞선 당김보다 먼저 닿지 않는다.
    private var liveSendChain: Task<Void, Never>?

    init(game: G.Type, mode: GameMode, participants: [Participant], log: MoveLog<G>, transport: (any TurnTransport)?,
         computer: Computer? = nil, openingTiming: OpeningTiming = .standard,
         forcedHand: Hand? = nil, forcedChoice: Bool? = nil,
         substitute: (@Sendable (G.State) -> G.Move)? = nil, clockTiming: ClockTiming = .init(),
         spectating: Bool = false, stake: Int? = nil, balances: SeatMoney? = nil) {
        precondition(participants.count == G.seatCount)
        self.mode = mode
        self.stake = stake
        self.balances = transport == nil ? nil : balances
        self.participants = participants
        self.log = log
        self.transport = transport
        self.isSpectating = spectating
        self.computer = spectating ? nil : computer
        self.substitute = spectating ? nil : substitute
        clockSession = MatchClockSession(transport: transport, localSeat: spectating ? nil : participants.firstIndex(where: \.isHuman),
                                         timing: clockTiming)
        if !spectating, let transport, let mine = participants.firstIndex(where: \.isHuman),
           let theirs = participants.firstIndex(where: { if case .remote = $0 { true } else { false } }) {
            reactions = ReactionBoard(localSeat: mine, remoteSeat: theirs, remoteName: participants[theirs].displayName,
                                      transport: transport)
        } else {
            reactions = nil
        }
        // 관전자는 가위바위보에 손을 내지 않는다. 선공은 서버 결정(`openingStatus`)이나 대국자의 로그로만 연다.
        if log.needsOpening, !spectating {
            let mode: OpeningSession.Mode
            if let transport, let seat = participants.firstIndex(where: \.isHuman) {
                mode = .online(localSeat: seat, transport: transport)
            } else {
                mode = computer.map { .computer(seat: $0.seat, forcedHand: forcedHand, forcedChoice: forcedChoice) } ?? .passAndPlay
            }
            let session = OpeningSession(seatNames: participants.map(\.displayName), mode: mode, timing: openingTiming)
            opening = session
            session.onDecided = { [weak self] opening in _ = self?.applyOpening(opening) }
            session.onError = { [weak self] error in self?.lastTransportError = error }
        }
        if isServerBotMatch {
            opponentPresent = true
            opening?.opponentPresent = true
        }
        clockSession.onSubstitute = { [weak self] turn in await self?.substituteTurn(turn) }
        clockSession.onInputAvailability = { [weak self] value in self?.opening?.setOnlineActive(value) }
        clockSession.onEnd = { [weak self] in self?.receiveServerEnd() }
        clockSession.onRowFinished = { [weak self] in self?.receiveRowFinished() }
        noteTurn()
    }

    /// 행은 앱이 끝냈다는데 이 기기 판이 아직이면, 늦게 온 마지막 수를 잠시 기다린 뒤에도 그대로일 때
    /// 끝났다고 알린다. 컨테이너는 결과가 없는 이 알림을 "끝나지 않았다"는 판돈 결과 보고로 바꾼다.
    private func receiveRowFinished() {
        Task { [weak self] in
            guard let grace = self?.clockSession.rowFinishedGrace else { return }
            try? await Task.sleep(for: grace)
            await self?.transport?.refresh()
            try? await Task.sleep(for: grace)
            guard let self, self.outcome == nil, !self.didNotifyFinished else { return }
            self.didNotifyFinished = true
            self.balances?.noteFinished()
            self.onFinished?()
        }
    }

    private func receiveServerEnd() {
        opening?.stop(); opening = nil
        computerTask?.cancel(); computerTask = nil
        replayTask?.cancel(); replayTask = nil
        isComputerThinking = false; remoteFrame = nil
        withdrawLive(); noteTurn(); notifyFinishedIfNeeded()
    }

    private func substituteTurn(_ turn: Int) async {
        guard let substitute, isLocalTurn, turn == log.moves.count, clockSession.isOnScreen else { return }
        let snapshot = state
        let move = await Task.detached { substitute(snapshot) }.value
        guard serverEnd == nil, isLocalTurn, turn == log.moves.count, clockSession.isOnScreen, G.canApply(move, to: state) else { return }
        // 컴퓨터 좌석 판이면 대신 둔 수 뒤는 컴퓨터 차례다. 이 기기가 두지 않으면 아무도 두지 않아 판이 끝없이 늘어난다.
        // 재생 중 표시를 내린 뒤에 부르도록 먼저 선언한다(defer는 선언의 역순으로 실행된다).
        defer { scheduleComputer() }
        isReplaying = true
        defer { isReplaying = false }
        await onRemoteMove?(move, nil)
        guard serverEnd == nil, turn == log.moves.count, clockSession.acceptsInput else { return }
        withdrawLive(); log.append(move); noteTurn(); notifyLogChanged()
        await publish()
        notifyFinishedIfNeeded()
    }

    @discardableResult
    private func applyOpening(_ value: Opening) -> Bool {
        guard !openingConflict, serverEnd == nil else { return false }
        if let existing = log.opening {
            guard existing == value else { return rejectOpening() }
            return true
        }
        guard log.open(value) else { return rejectOpening() }
        opening?.resolve(value); opening?.stop(); opening = nil
        noteTurn()
        notifyLogChanged()
        scheduleComputer()
        return true
    }

    private func rejectOpening() -> Bool {
        openingConflict = true
        lastTransportError = "상대의 선공이 내 기록과 어긋난다"
        opening?.stop()
        return false
    }

    /// 이모지를 보낸다. 로컬 대전이거나 판정·간격에 걸리면 거짓.
    @discardableResult
    func sendReaction(_ text: String) -> Bool {
        guard !isSpectating else { return false }
        return reactions?.send(text, eventCount: log.moves.count) ?? false
    }

    /// 반응 배지가 차례를 따라 사라지도록 지금 차례와 수를 알린다. 로그가 바뀔 때마다 부른다.
    private func noteTurn() {
        reactions?.noteTurn(currentSeat, eventCount: log.moves.count)
        balances?.noteTurn(currentSeat)
        clockSession.noteTurn(eventCount: log.moves.count, seat: currentSeat, turnID: log.moves.count)
    }

    /// 온라인이면 내 좌석, 로컬이면 지금 둘 좌석, 관전이면 없다.
    var localSeat: Int? {
        if isSpectating { return nil }
        if computer != nil { return participants.firstIndex(where: \.isHuman) }
        if transport == nil { return currentSeat }
        return participants.firstIndex(where: \.isHuman)
    }

    var isLocalTurn: Bool {
        guard clockSession.acceptsInput, !isReplaying, let seat = currentSeat, let mine = localSeat else { return false }
        return seat == mine
    }

    /// 수를 둔다. 내 차례가 아니거나 규칙에 어긋나면 거짓.
    @discardableResult
    func play(_ move: G.Move, hint: ThrowHint? = nil) async -> Bool {
        guard !isSpectating, isLocalTurn, G.canApply(move, to: state) else { return false }
        // 둔 수 전의 손놀림은 끝났다. 들고 있던 값이 수 뒤에 나가지 않게 먼저 거둔다.
        withdrawLive()
        if let hint { hints.append(ThrowHint(event: log.moves.count, trajectory: hint.trajectory, direction: hint.direction, yaws: hint.yaws)) }
        log.append(move)
        noteTurn()
        notifyLogChanged()
        await publish()
        notifyFinishedIfNeeded()
        if computer != nil {
            if presentsLocalMoves { awaitingPresentation = true }
            scheduleComputer()
        }
        return true
    }

    // MARK: 컴퓨터

    /// 판을 열거나 이어할 때 부른다. 컴퓨터 차례면 바로 생각을 시작한다.
    func startComputer() { opening?.start(); scheduleComputer() }

    /// 화면이 사람의 수 연출을 마쳤다. 컴퓨터는 이때부터 생각한다.
    func didFinishPresenting() { awaitingPresentation = false }

    private func scheduleComputer() {
        guard let computer, computerTask == nil, outcome == nil, currentSeat == computer.seat else { return }
        // 사람의 수를 그리는 동안은 아직 생각하지 않으므로, 연출을 기다릴 때는 그 뒤에 표시한다.
        isComputerThinking = !awaitingPresentation
        computerTask = Task { [weak self] in await self?.runComputer(computer) }
    }

    /// 컴퓨터 차례가 이어지는 동안(컵퐁 명중, 알까기 라운드 진행) 생각하고 둔다. 접히면 고른 수를 버린다.
    private func runComputer(_ computer: Computer) async {
        defer { computerTask = nil; isComputerThinking = false }
        while !Task.isCancelled, outcome == nil, currentSeat == computer.seat {
            let deadline = ContinuousClock.now + presentationTimeout
            while awaitingPresentation, ContinuousClock.now < deadline, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(20))
            }
            awaitingPresentation = false
            isComputerThinking = true
            let snapshot = state
            let choosing = Task.detached(priority: .userInitiated) { computer.choose(snapshot) }
            try? await Task.sleep(for: .seconds(computer.pause(snapshot) + Double.random(in: computer.thinking)))
            let move = await choosing.value
            guard !Task.isCancelled, currentSeat == computer.seat, G.canApply(move, to: state) else { return }
            isComputerThinking = false
            await playComputer(move, seat: computer.seat)
        }
    }

    /// 컴퓨터의 수를 원격 수와 같은 길로 그린 뒤 판에 넣는다. 그리는 동안은 입력을 잠근다.
    /// 그리는 중에 접히면(화면을 떠나면) 수를 버린다 — 메뉴가 이미 읽어 간 저장본과 판이 어긋나지 않게 한다.
    /// 서버 판이면 사람 수와 같은 `publish()`로 올린다. 컴퓨터 수를 둘 기기는 이 사람의 기기뿐이다.
    private func playComputer(_ move: G.Move, seat: Int) async {
        isReplaying = true
        await onRemoteMove?(move, nil)
        guard !Task.isCancelled, serverEnd == nil else { isReplaying = false; return }
        log.append(move)
        noteTurn()
        lastRemoteMove = RemoteMove(seat: seat, move: move)
        // 재생 중 상태로 저장을 보도록 isReplaying을 내리기 전에 알린다.
        notifyLogChanged()
        isReplaying = false
        await publish()
        notifyFinishedIfNeeded()
    }

    /// 판이 끝났다고 한 번만 알린다. 서버에 결과를 올린 뒤에 부른다.
    private func notifyFinishedIfNeeded() {
        guard outcome != nil, !didNotifyFinished else { return }
        didNotifyFinished = true
        balances?.noteFinished()
        onFinished?()
    }

    func encodedLog() throws -> Data { try log.encoded() }

    // MARK: 순간 상태

    /// 내 손놀림을 상대에게 흘린다. 로컬 2인이거나 내 차례가 아니면 보내지 않는다.
    /// nil은 손을 뗐다는 뜻이라, 앞서 보낸 것이 있으면 차례와 무관하게 들고 있던 값을 버리고 바로 보낸다.
    func publishLive<L: Encodable>(_ state: L?) {
        guard transport != nil, !isSpectating else { return }
        guard let state else { return withdrawLive() }
        guard isLocalTurn, let data = try? Self.liveEncoder.encode(state) else { return }
        let frame = LiveFrame(eventCount: log.moves.count, state: data)
        guard frame != liveLastSent else {
            // 들고 있던 값이 무엇이든 지금 보이는 것은 이미 보낸 그것이다.
            livePending = nil
            return
        }
        if let last = liveLastSentAt, ContinuousClock.now - last < Self.liveInterval {
            livePending = frame
            guard liveFlushTask == nil else { return }
            let wait = Self.liveInterval - (ContinuousClock.now - last)
            liveFlushTask = Task { [weak self] in
                try? await Task.sleep(for: wait)
                guard !Task.isCancelled, let self else { return }
                self.liveFlushTask = nil
                guard let pending = self.livePending else { return }
                self.livePending = nil
                // 기다리는 사이 수가 바뀌었거나 차례가 넘어갔으면 지난 손놀림이다.
                guard pending.eventCount == self.log.moves.count, self.isLocalTurn else { return }
                self.sendLiveNow(pending)
            }
            return
        }
        sendLiveNow(frame)
    }

    /// 상대의 순간 상태를 게임의 타입으로 읽는다. 읽을 수 없으면 nil.
    func remoteLive<L: Decodable>(as type: L.Type) -> L? {
        remoteLive.flatMap { try? JSONDecoder().decode(L.self, from: $0) }
    }

    /// 들고 있던 값을 버리고, 앞서 보낸 손놀림이 있으면 nil로 거둔다.
    private func withdrawLive() {
        livePending = nil
        liveFlushTask?.cancel(); liveFlushTask = nil
        guard liveLastSent?.state != nil else { return }
        sendLiveNow(LiveFrame(eventCount: log.moves.count, state: nil))
    }

    private func sendLiveNow(_ frame: LiveFrame) {
        guard let transport, !isSpectating else { return }
        liveLastSent = frame
        liveLastSentAt = .now
        let previous = liveSendChain
        liveSendChain = Task {
            await previous?.value
            await transport.sendLive(frame)
        }
    }

    /// 로그가 바뀌었다고 화면·저장소에 알린다. 끝났으면 nil(지우라는 뜻)을 준다.
    /// 인코딩이 실패하면 — 끝나지 않았는데도 — 알리지 않는다. 알리면 저장소가 그 nil을 "지워라"로 읽어
    /// 진행 중인 판을 잃기 때문이다. 대신 오류를 남긴다.
    private func notifyLogChanged() {
        guard outcome == nil else {
            onLogChanged?(nil)
            return
        }
        guard let encoded = try? log.encoded() else {
            lastTransportError = "기록을 저장하지 못했다"
            return
        }
        onLogChanged?(encoded)
    }

    private func publish() async {
        guard let transport, serverEnd == nil, !isSpectating else { return }
        do {
            let finished = outcome != nil
            var winner: Int? = nil
            if case .win(let seat) = outcome { winner = seat }
            try await transport.publish(TurnPayload(log: try log.encoded(), eventCount: log.moves.count, hints: hints,
                                                    turnSeat: currentSeat, winnerSeat: winner, finished: finished))
            if serverEnd == nil { lastTransportError = nil }
        } catch {
            if serverEnd == nil { lastTransportError = "서버에 보내지 못해 다시 시도하는 중이다" }
        }
    }

    /// 스트림에 이미 쌓여 있던 값은 취소된 Task에도 그대로 배달되므로, 루프마다 취소를 먼저 본다.
    func startListening() {
        guard let transport, listenTask == nil else { return }
        clockSession.start()
        reactions?.start()
        balances?.start()
        opening?.start()
        openingTask = Task { [weak self] in
            for await status in transport.openingStatus {
                guard !Task.isCancelled, let self else { return }
                if let value = status.decision { self.applyOpening(value) }
            }
        }
        listenTask = Task { [weak self] in
            for await update in transport.incoming {
                if Task.isCancelled { return }
                guard let self else { return }
                let previous = replayTask
                replayTask = Task { @MainActor in
                    await previous?.value
                    if Task.isCancelled { return }
                    await self.replay(update)
                }
            }
        }
        let remoteID = participants.compactMap { if case .remote(let id, _) = $0 { id } else { nil } }.first
        presenceTask = Task { [weak self] in
            for await present in transport.presence {
                if Task.isCancelled { return }
                guard let self else { return }
                // 컴퓨터 좌석 판의 상대는 채널에 없어도 늘 자리에 있다.
                self.opponentPresent = self.isServerBotMatch || (remoteID.map { present.contains($0) } ?? !present.isEmpty)
                self.opening?.opponentPresent = self.opponentPresent && self.isConnected
                // 떠난 상대의 손놀림은 그대로 멈춰 남지 않게 거둔다.
                if !self.opponentPresent { self.remoteFrame = nil }
            }
        }
        connectionTask = Task { [weak self] in
            for await connected in transport.connection {
                if Task.isCancelled { return }
                guard let self else { return }
                self.isConnected = connected
                self.opening?.opponentPresent = self.opponentPresent && connected
                if !connected { self.remoteFrame = nil }
            }
        }
        liveTask = Task { [weak self] in
            for await frame in transport.live {
                if Task.isCancelled { return }
                guard let self else { return }
                // 내 로그보다 뒤처진 수 위의 것은 늦게 온 지난 차례의 손놀림이다. 앞선 것은 재생이 따라잡을 때까지 들고 있는다.
                guard frame.eventCount >= self.log.moves.count else { continue }
                self.remoteFrame = frame
            }
        }
    }

    /// 이 판을 접는다. 화면을 떠난 세션이 계속 수신·재생하며 살아 있지 않도록 컨테이너가 부른다.
    /// 다시 `startListening()`을 부르면 처음처럼 새 루프가 뜬다.
    func stop() {
        clockSession.stop()
        opening?.stop()
        openingTask?.cancel(); openingTask = nil
        // 끌던 손놀림이 상대 화면에 멈춰 남지 않게 먼저 거둔다. 보내기 사슬은 끊지 않는다.
        withdrawLive()
        reactions?.stop()
        balances?.stop()
        computerTask?.cancel(); computerTask = nil
        isComputerThinking = false
        listenTask?.cancel(); listenTask = nil
        presenceTask?.cancel(); presenceTask = nil
        connectionTask?.cancel(); connectionTask = nil
        replayTask?.cancel(); replayTask = nil
        liveTask?.cancel(); liveTask = nil
        remoteFrame = nil
    }

    func resync() async { await transport?.refresh() }

    /// 토너먼트 대진 판을 스스로 나간다(`leave_match`). 서버는 첫 수 뒤면 상대 승리, 첫 수 전이면 무효로 끝낸다.
    func leave() async { try? await transport?.leaveMatch() }

    /// 상대 로그에서 내가 모르는 수만 검증하며 하나씩 재생한다.
    private func replay(_ update: RemoteUpdate) async {
        for hint in update.hints where !hints.contains(where: { $0.event == hint.event }) { hints.append(hint) }
        guard let theirs = try? MoveLog<G>.decoded(from: update.log) else {
            lastTransportError = "상대의 기록을 읽을 수 없다"
            return
        }
        guard !openingConflict, serverEnd == nil else { return }
        guard theirs.rulesVersion == log.rulesVersion else { _ = rejectOpening(); return }
        if let value = theirs.opening, !applyOpening(value) { return }
        guard !log.needsOpening else { return }
        let mine = log.moves
        guard theirs.moves.count > mine.count, Array(theirs.moves.prefix(mine.count)) == mine else {
            if theirs.moves.count > mine.count { lastTransportError = "상대의 기록이 내 기록과 어긋난다" }
            return
        }
        // 컴퓨터 좌석 판에서 재생한 수 뒤가 컴퓨터 차례면(활쏘기 라운드가 바뀌어 같은 쪽이 이어 쏠 때처럼) 이 기기가 이어 둔다.
        // 재생 중 표시를 내린 뒤에 부르도록 가장 먼저 선언한다(defer는 선언의 역순으로 실행된다).
        defer { scheduleComputer() }
        isReplaying = true
        defer { isReplaying = false }
        // 상대의 마지막 수로 판이 끝났을 수 있다. 로그를 알린 뒤에 부르려고 먼저 선언한다.
        defer { notifyFinishedIfNeeded() }
        // 배치 일부만 받아들여도(뒤엣것이 조작이라 거부돼도) 그때까지 둔 수는 잃지 않는다.
        // isReplaying을 내리기 전에 알려야 화면이 재생 중 상태로 저장을 보므로, 이 defer를 나중에 선언해
        // "알림 → isReplaying = false" 순서를 만든다(defer는 선언의 역순으로 실행된다).
        var appended = false
        defer { if appended { notifyLogChanged() } }
        for (offset, move) in theirs.moves.dropFirst(mine.count).enumerated() {
            // 상대가 보낸 수는 상대 좌석의 것이어야 한다. 내 좌석 차례의 수가 오면 조작이다.
            guard let seat = currentSeat, seat != localSeat, G.canApply(move, to: state) else {
                lastTransportError = "상대가 보낸 수가 규칙에 맞지 않는다"
                return
            }
            let hint = hints.first { $0.event == mine.count + offset }
            await onRemoteMove?(move, hint)
            guard !openingConflict, serverEnd == nil else { return }
            log.append(move)
            noteTurn()
            appended = true
            lastRemoteMove = RemoteMove(seat: seat, move: move)
        }
        if serverEnd == nil { lastTransportError = nil }
    }

    /// 테스트용: 도착한 로그를 전부 재생할 때까지 기다린다(최대 2초).
    func waitForIncoming() async {
        let before = log.moves.count
        let deadline = ContinuousClock.now + .seconds(2)
        while replayTask == nil || log.moves.count == before {
            if ContinuousClock.now > deadline || lastTransportError != nil { break }
            try? await Task.sleep(for: .milliseconds(5))
        }
        await replayTask?.value
    }
}
