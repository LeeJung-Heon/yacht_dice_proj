import Foundation
import Observation
import YachtCore
import GameCore
import YachtBot
import DiceTrajectory
import simd

/// 코어·드라이버·3D 연출을 잇는 유일한 오케스트레이터.
///
/// 핵심: 상태는 이벤트 발생 즉시 전이하지만, 화면에 노출되는 visibleState는
/// 주사위가 착지한 뒤에야 갱신된다. 점수판 미리보기가 주사위보다 먼저 뜨면
/// 게임이 망가진다 (스펙 §8.2).
///
/// 봇과 사람은 같은 `perform(_:)` 경로를 탄다. 사람의 `send(_:)`는 그 앞에 "지금 내 차례인가"만 더한다.
@MainActor
@Observable
final class GameSession {
    private let driver: any MatchDriver
    private let stage: DiceStage
    private(set) var record: MatchRecord
    private(set) var opening: OpeningSession?
    private let openingTiming: OpeningTiming
    private let forcedHand: Hand?
    private let forcedChoice: Bool?
    var currentSeat: Int? { record.log.needsOpening || openingConflict || serverEnd != nil || visibleState.phase == .finished ? nil : visibleState.currentPlayer }

    private let clockSession: MatchClockSession
    var clock: MatchClock? { clockSession.clock }
    var serverEnd: ServerEnd? { clockSession.serverEnd }
    private var clockTurnID: Int { visibleState.turnIndex * participants.count + visibleState.currentPlayer }
    func turnCountdown(for seat: Int) -> OpeningSession.Countdown? { clockSession.turnCountdown(for: seat) }
    func awayCountdown(for seat: Int) -> OpeningSession.Countdown? { clockSession.awayCountdown(for: seat) }
    func setOnScreen(_ value: Bool) {
        clockSession.setOnScreen(value)
        opening?.setOnlineActive(value && clockSession.acceptsInput)
    }

    /// 뷰가 보는 상태. 연출이 끝난 뒤에만 갱신된다.
    private(set) var visibleState: GameState
    /// 연출 중이거나 드라이버를 기다리는 중이면 참. 입력을 잠그는 데 쓴다.
    private(set) var isBusy = false
    /// 패스앤플레이에서 기기를 넘기는 동안 참.
    private(set) var pendingHandoff = false
    var assistEnabled = true
    var reduceMotion = false
    /// 다음 굴림에 쓸 던지는 방향. 제스처가 설정하고 performRoll이 소비한다.
    /// nil이면 무작위로 고른다 (버튼으로 굴린 경우).
    var nextThrowDirection: ThrowDirection?

    var onLogChanged: (@Sendable (MatchRecord) -> Void)?
    var onCollisionCues: (@MainActor ([CollisionCue]) -> Void)?
    /// 연출 중 주사위가 부딪히는 그 순간. 햅틱·사운드용.
    var onCollisionCue: (@MainActor (CollisionCue) -> Void)?
    /// 고정을 바꿨다.
    var onHoldToggled: (@MainActor () -> Void)?
    /// 기록했다: 카테고리, 점수, 이번 기록으로 상단 보너스를 달성했는가.
    var onCommitted: (@MainActor (ScoreCategory, Int, Bool) -> Void)?
    /// 판이 끝났다. 한 판에 한 번만 부른다 — 컨테이너가 전적을 다시 읽는다.
    var onFinished: (@MainActor () -> Void)?
    private var didNotifyFinished = false

    private var botTask: Task<Void, Never>?

    /// 남(원격 상대나 봇)이 방금 기록한 것. 화면이 팝업으로 알린다. id가 바뀔 때마다 새 기록이다.
    struct OpponentCommit: Equatable {
        let id = UUID()
        let seat: Int
        let category: ScoreCategory
        let points: Int
    }
    private(set) var lastOpponentCommit: OpponentCommit?
    /// 이모지 반응. 온라인이고 원격 좌석이 있을 때만 있다.
    let reactions: ReactionBoard?
    /// 이 판의 판돈(2인 판과 3–4인 판 모두). 판돈 없는 판과 로컬 판은 nil이다.
    let stake: Int?
    /// 좌석 보유금을 읽는 저장소. 서버 판에만 있다(컴퓨터 대전·같은 기기 대전·혼자 연습은 nil).
    private let balances: SeatMoney?
    /// 좌석 → 보유금(쓸 수 있는 돈 + 묶인 돈). 사람 좌석만 있고, 아직 읽지 못했거나 서버 판이 아니면 비어 있다.
    var seatMoney: [Int: Int] {
        (balances?.money ?? [:]).filter { participants.indices.contains($0.key) && !participants[$0.key].isBot }
    }

    // MARK: 온라인
    private let transport: (any TurnTransport)?
    private var openingConflict = false
    private var openingTask: Task<Void, Never>?
    private var listenTask: Task<Void, Never>?
    private var presenceTask: Task<Void, Never>?
    private var connectionTask: Task<Void, Never>?
    /// 도착한 로그를 재생 중인 Task. 재생은 굴림마다 3D를 기다리므로 순서를 지켜야 한다.
    private var replayTask: Task<Void, Never>?
    /// 상대가 보낸 로그를 받아들일 수 없었을 때의 이유. 화면에 배너로 보인다.
    private(set) var lastTransportError: String?
    /// 이 판의 굴림마다 고른 궤적·회전. 상대에게 보내 같은 던지기를 보여 준다.
    private(set) var throwHints: [ThrowHint] = []
    /// 원격 상대가 같은 채널에 있는가.
    private(set) var opponentPresent = false
    /// 전송 채널이 살아 있는가. 온라인이 아니면 항상 참.
    private(set) var isConnected = true

    // MARK: 3–4좌석 온라인
    /// 3–4좌석 온라인 판의 좌석 표시 정보(서버 `seats`). 2좌석이나 로컬 판은 비어 있다.
    let groupSeats: [GroupSeat]
    private let groupOpening: OpeningStatus?
    private let clockTiming: ClockTiming
    /// 3–4좌석 판의 선공 가위바위보. 2좌석 판은 `opening`을 쓴다.
    private(set) var multiOpening: MultiOpeningSession?
    /// 방금 빠진 좌석. 화면이 알림을 띄우는 데 쓴다. id가 바뀔 때마다 새 빠짐이다.
    struct SeatDrop: Equatable {
        let id = UUID()
        let seat: Int
        var reason: String?
    }
    private(set) var lastDrop: SeatDrop?
    /// 이 기기가 두고 있는 컴퓨터 차례(`clockTurnID`).
    private var drivingTurn: Int?
    /// 마지막으로 본 운전 좌석. 운전 기기가 바뀐 뒤 처음 두는 컴퓨터 차례는 앞 기기가 막 올린 수를 먼저 받는다.
    private var knownDriver: Int?
    private var lastInputAvailability: Bool?
    /// 서버 행이 가진 것으로 확인한 내 기록의 사건 수. 3–4좌석 판의 쓰기는 서버 행의 사건 수가 정확히 이 값일 때만 걸린다.
    private var confirmedCount: Int
    /// 빠짐으로 끝난 판의 끝을 서버에 올리는 중이다. 다 올린 뒤에 끝났다고 알린다.
    private var finishingAfterDrop = false
    private var postedDropFinish = false

    init(driver: any MatchDriver, stage: DiceStage, record: MatchRecord,
         transport: (any TurnTransport)? = nil, openingTiming: OpeningTiming = .standard,
         forcedHand: Hand? = nil, forcedChoice: Bool? = nil, clockTiming: ClockTiming = .init(),
         groupSeats: [GroupSeat] = [], groupOpening: OpeningStatus? = nil, stake: Int? = nil, balances: SeatMoney? = nil) {
        precondition(record.participants.count == record.log.playerCount,
                     "참가자 \(record.participants.count)명과 로그의 \(record.log.playerCount)명이 다르다")
        self.openingTiming = openingTiming; self.forcedHand = forcedHand; self.forcedChoice = forcedChoice
        self.driver = driver
        self.stage = stage
        self.record = record
        self.transport = transport
        self.stake = stake
        self.balances = transport == nil ? nil : balances
        self.clockTiming = clockTiming
        let participants = record.participants
        let group = transport != nil && participants.count > 2
        self.groupSeats = !group ? [] : groupSeats.count == participants.count ? groupSeats : Self.seats(for: participants)
        self.groupOpening = group ? groupOpening : nil
        clockSession = MatchClockSession(transport: transport, localSeat: participants.firstIndex(where: \.isHuman), timing: clockTiming)
        self.visibleState = record.log.state
        // 온라인 판은 서버 행의 기록으로 연다.
        self.confirmedCount = record.log.events.count
        // 원격 좌석마다 반응 배지를 단다. 2좌석 판은 상대 하나다.
        let remotes = Dictionary(uniqueKeysWithValues: participants.indices.compactMap { seat -> (Int, String)? in
            if case .remote = participants[seat] { return (seat, participants[seat].displayName) }
            return nil
        })
        if let transport, let mine = participants.firstIndex(where: \.isHuman), !remotes.isEmpty {
            reactions = ReactionBoard(localSeat: mine, remoteSeats: remotes, transport: transport)
        } else {
            reactions = nil
        }
        clockSession.onSubstitute = { [weak self] turn in await self?.substituteTurn(turn) }
        clockSession.onInputAvailability = { [weak self] value in
            guard let self else { return }
            self.opening?.setOnlineActive(value)
            if self.lastInputAvailability != value { self.lastInputAvailability = value; self.driveIfNeeded() }
        }
        clockSession.onEnd = { [weak self] in self?.receiveServerEnd() }
        clockSession.onRowFinished = { [weak self] in self?.receiveRowFinished() }
        if group {
            clockSession.onClock = { [weak self] in
                self?.refreshDropReason()
                self?.driveIfNeeded()
            }
            clockSession.substitutesFor = { [weak self] seat in self?.substitutes(seat) ?? false }
        }
        prepareOpening()
        noteTurn()
    }

    /// 서버 좌석 정보 없이 연 3–4좌석 판의 좌석. 이름과 컴퓨터 단계만 참가자에서 옮긴다.
    private static func seats(for participants: [Participant]) -> [GroupSeat] {
        participants.indices.map { seat in
            let bot: String? = if case .bot(let difficulty) = participants[seat] { difficulty.rawValue } else { nil }
            return GroupSeat(seat: seat, uid: nil, name: participants[seat].displayName, avatarStyle: nil, bot: bot,
                             dropped: false, rank: nil)
        }
    }

    /// 3–4좌석 온라인 판인가. 운전 기기·여럿 가위바위보·빠짐을 따른다.
    var isGroup: Bool { !groupSeats.isEmpty }
    /// 이 기기의 사람 좌석.
    var localSeat: Int? { participants.firstIndex(where: \.isHuman) }
    /// 내가 빠졌는가.
    var isLocalDropped: Bool { localSeat.map { visibleState.dropped.contains($0) } ?? false }
    /// 3–4좌석 판이 아직 끝나지 않았고 내가 빠지지 않았다. 판 도중 나가기는 이때 그 판에서 빠지는 것이다.
    var isGroupInProgress: Bool { isGroup && serverEnd == nil && visibleState.phase != .finished && !isLocalDropped }

    /// 3–4좌석 판에서 컴퓨터 차례와 놓친 사람의 대신 두기를 쓰는 좌석: 접속 중이고 빠지지 않은 사람 가운데 가장 낮은 좌석.
    /// 서버 시계가 아직 없으면 모두 접속 중으로 본다.
    var driverSeat: Int? {
        guard isGroup else { return nil }
        let clock = clockSession.clock
        return participants.indices.first { seat in
            if participants[seat].isBot || visibleState.dropped.contains(seat) { return false }
            if let dropped = clock?.dropped, dropped.indices.contains(seat), dropped[seat] { return false }
            guard let clock else { return true }
            return clock.present.indices.contains(seat) && clock.present[seat]
        }
    }

    /// 이 기기가 지금 운전 기기인가. 화면에 있고 서버 시각을 맞춘 뒤에만 참이다.
    var isDriver: Bool { isGroup && driverSeat != nil && driverSeat == localSeat && clockSession.acceptsInput }

    /// 운전 기기가 그 좌석의 놓친 차례를 대신 둔다. 컴퓨터 좌석은 따로 둔다.
    private func substitutes(_ seat: Int) -> Bool {
        guard isDriver, participants.indices.contains(seat), !participants[seat].isBot,
              !visibleState.dropped.contains(seat) else { return false }
        return true
    }

    /// 3–4좌석 판에 첫 수가 놓였는가. 내 기록에 사건이 있거나 서버 시계가 첫 수를 보았으면 참이다 — 첫 수 전에 나가면 판 전체가
    /// 무효이고, 뒤면 꼴찌로 빠져 판돈을 잃으므로 둘 가운데 하나라도 보았으면 시작한 것으로 알린다.
    var groupMatchStarted: Bool { !record.log.events.isEmpty || clock?.started == true }

    /// 3–4좌석 판 도중 스스로 나간다(`leave_match`). 서버가 나를 빠짐으로 두고 나머지가 이어 둔다.
    func leave() async {
        guard isGroupInProgress, let transport else { return }
        try? await transport.leaveMatch()
    }

    /// `OnlineMatch.receiveRowFinished`와 같다. 요트는 점수판이 끝나지 않은 채면 결과 없이 알린다.
    private func receiveRowFinished() {
        Task { [weak self] in
            guard let grace = self?.clockSession.rowFinishedGrace else { return }
            try? await Task.sleep(for: grace)
            await self?.transport?.refresh()
            try? await Task.sleep(for: grace)
            guard let self, self.serverEnd == nil, self.visibleState.phase != .finished, !self.didNotifyFinished else { return }
            self.didNotifyFinished = true
            self.balances?.noteFinished()
            self.onFinished?()
        }
    }

    /// 끝난 요트의 승자 좌석. 총점이 같으면 nil(무승부)이다. 빠진 좌석은 세지 않는다.
    var winnerSeat: Int? {
        let totals = visibleState.scorecards.map(\.total)
        let alive = totals.indices.filter { !visibleState.dropped.contains($0) }
        guard let best = alive.map({ totals[$0] }).max(), alive.filter({ totals[$0] == best }).count == 1 else { return nil }
        return alive.first { totals[$0] == best }
    }

    /// 3–4좌석 판의 돈 승자: 빠지지 않은 사람 가운데 총점이 가장 높은 좌석들 중 가장 낮은 좌석. 컴퓨터는 세지 않는다
    /// (서버가 끝난 판의 `winner_seat`을 같은 규칙으로 고쳐 쓰고 결과 보고도 이 좌석이다).
    var groupWinnerSeat: Int? {
        if case .win(let seat) = LocalOutcome.yacht(visibleState, people: participants.indices.filter { !participants[$0].isBot }) {
            return seat
        }
        return nil
    }

    private func receiveServerEnd() {
        // 판을 끝내는 마지막 시계도 이미 보인 빠짐 알림의 이유를 보완한다.
        refreshDropReason()
        opening?.stop(); opening = nil
        multiOpening?.stop(); multiOpening = nil
        drivingTurn = nil
        botTask?.cancel(); botTask = nil
        replayTask?.cancel(); replayTask = nil
        pendingHandoff = false
        noteTurn(); notifyFinishedIfNeeded()
    }

    private func substituteTurn(_ turn: Int) async {
        while isBusy, serverEnd == nil, clockSession.isOnScreen, clockTurnID == turn {
            try? await Task.sleep(for: .milliseconds(5))
        }
        let bot = BotPlayer(difficulty: .easy)
        var random = SystemRandomNumberGenerator()
        var count = 0
        while serverEnd == nil, clockSession.isOnScreen, canSubstitute, clockTurnID == turn, count < 40 {
            let plan = bot.plan(visibleState, using: &random)
            guard !plan.isEmpty else { return }
            for intent in plan {
                guard serverEnd == nil, clockSession.acceptsInput, clockTurnID == turn, visibleState.allows(intent) else { return }
                await perform(intent)
                count += 1
            }
        }
    }

    /// 지금 차례를 이 기기가 대신 둘 수 있는가. 2좌석은 내 차례만, 3–4좌석은 운전 기기가 사람 좌석의 차례를 둔다.
    private var canSubstitute: Bool {
        guard clockSession.acceptsInput, currentSeat != nil, visibleState.phase != .finished, !pendingHandoff else { return false }
        return isGroup ? substitutes(visibleState.currentPlayer) : currentParticipant.isHuman
    }

    private func prepareOpening() {
        opening?.stop(); opening = nil
        multiOpening?.stop(); multiOpening = nil
        guard record.log.needsOpening, serverEnd == nil else { return }
        // 3–4좌석 판은 서버가 모두의 손을 판정하고 마지막 한 사람이 방향을 고른다.
        if isGroup, let transport {
            var initial = OpeningStatus(round: 1, thrown: Array(repeating: false, count: participants.count))
            initial.active = Array(participants.indices)
            let session = MultiOpeningSession(seats: groupSeats, localSeat: localSeat, transport: transport,
                                              initial: groupOpening ?? initial, revealDuration: openingTiming.reveal)
            session.deadline = { [weak self] in self?.clockSession.openingDeadline() }
            multiOpening = session
            return
        }
        let mode: OpeningSession.Mode
        if let transport, let seat = participants.firstIndex(where: \.isHuman) {
            mode = .online(localSeat: seat, transport: transport)
        } else if let seat = participants.firstIndex(where: { if case .bot = $0 { true } else { false } }) {
            mode = .computer(seat: seat, forcedHand: forcedHand, forcedChoice: forcedChoice)
        } else { mode = .passAndPlay }
        let session = OpeningSession(seatNames: participants.map(\.displayName), mode: mode, timing: openingTiming)
        opening = session
        session.onDecided = { [weak self] value in _ = self?.applyOpening(.init(firstSeat: value.firstSeat, seed: value.seed)) }
        session.onError = { [weak self] error in self?.lastTransportError = error }
    }

    /// 선공을 로그에 연다. 3–4좌석 판은 서버가 정한 방향까지 받은 그대로 둔다.
    @discardableResult
    private func applyOpening(_ header: MatchLog.Opening) -> Bool {
        guard !openingConflict, serverEnd == nil else { return false }
        if let existing = record.log.opening {
            guard existing == header else { return rejectOpening() }
            return true
        }
        guard record.log.open(header) else { return rejectOpening() }
        opening?.resolve(.init(firstSeat: header.firstSeat, seed: header.seed)); opening?.stop(); opening = nil
        closeMultiOpening()
        visibleState = record.log.state
        noteTurn()
        onLogChanged?(record)
        scheduleTurnOwner(announceHandoff: false)
        return true
    }

    private func rejectOpening() -> Bool {
        openingConflict = true
        lastTransportError = "상대의 선공이 내 기록과 어긋난다"
        opening?.stop()
        multiOpening?.stop()
        return false
    }

    /// 정해진 차례 순서를 잠깐 보인 뒤 여럿 가위바위보를 닫는다.
    private func closeMultiOpening() {
        guard let session = multiOpening else { return }
        guard !reduceMotion else { session.stop(); multiOpening = nil; return }
        let delay = openingTiming.reveal
        Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, self.multiOpening === session else { return }
            session.stop(); self.multiOpening = nil
        }
    }

    /// 이모지를 보낸다. 온라인이 아니거나 판정·간격에 걸리면 거짓. 3–4좌석 판에서 빠진 좌석은 채널에 보낼 수 없어 보내지 않는다.
    @discardableResult
    func sendReaction(_ text: String) -> Bool {
        guard !isLocalDropped else { return false }
        return reactions?.send(text, eventCount: record.log.events.count) ?? false
    }

    /// 반응 배지가 차례를 따라 사라지도록 지금 차례와 이벤트 수를 알린다. 보이는 상태가 바뀔 때마다 부른다.
    private func noteTurn() {
        balances?.noteTurn(currentSeat)
        reactions?.noteTurn(currentSeat,
                            eventCount: record.log.events.count)
        clockSession.noteTurn(eventCount: record.log.events.count, seat: currentSeat, turnID: clockTurnID)
    }

    /// 테스트 호환. 혼자 연습 기록으로 감싼다.
    convenience init(driver: any MatchDriver, stage: DiceStage, log: MatchLog) {
        self.init(driver: driver, stage: stage,
                  record: MatchRecord(mode: .solo, participants: GameMode.solo.participants, log: log))
    }

    var participants: [Participant] { record.participants }
    var currentParticipant: Participant { participants[visibleState.currentPlayer] }

    /// 이 기기의 사람이 지금 입력할 수 있는가. 3–4좌석 판에서 마감이 지나 운전 기기에 넘긴 차례는 닫는다.
    var isLocalTurn: Bool {
        guard clockSession.acceptsInput, currentSeat != nil, visibleState.phase != .finished, !pendingHandoff else { return false }
        guard clockSession.handedOverTurn != clockTurnID else { return false }
        return currentParticipant.isHuman
    }

    /// 사람의 입력. 내 차례가 아니면 버린다.
    func send(_ intent: Intent) async {
        guard isLocalTurn else {
            if case .roll = intent { nextThrowDirection = nil }
            return
        }
        await perform(intent)
    }

    func acknowledgeHandoff() {
        pendingHandoff = false
    }

    /// 복원 직후 현재 차례의 주인에게 진행을 넘긴다. 봇이면 바로 둔다.
    func resumeTurnOwner() {
        opening?.start()
        scheduleTurnOwner(announceHandoff: false)
    }

    func waitForBotTurn() async {
        await botTask?.value
    }

    /// 원격 로그를 받아 재생하는 루프를 시작한다. transport가 있을 때 AppContainer가 부른다.
    /// 스트림에 이미 쌓여 있던 값은 취소된 Task에도 그대로 배달되므로, 루프마다 취소를 먼저 본다.
    func startListening() {
        guard let transport, listenTask == nil else { return }
        clockSession.start()
        reactions?.start()
        balances?.start()
        opening?.start()
        multiOpening?.start()
        openingTask = Task { [weak self] in
            for await status in transport.openingStatus {
                guard !Task.isCancelled, let self else { return }
                if let value = status.decision {
                    self.applyOpening(.init(firstSeat: value.firstSeat, seed: value.seed, direction: status.direction))
                }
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
                    await self.replay(remote: update)
                }
            }
        }
        let remoteID = remotePlayerID
        presenceTask = Task { [weak self] in
            for await present in transport.presence {
                if Task.isCancelled { return }
                guard let self else { return }
                self.opponentPresent = remoteID.map { present.contains($0) } ?? !present.isEmpty
                self.opening?.opponentPresent = self.opponentPresent && self.isConnected
            }
        }
        connectionTask = Task { [weak self] in
            for await connected in transport.connection {
                if Task.isCancelled { return }
                guard let self else { return }
                self.isConnected = connected
                self.opening?.opponentPresent = self.opponentPresent && connected
            }
        }
    }

    /// 원격 좌석의 플레이어 ID. 온라인이 아니면 nil.
    private var remotePlayerID: String? {
        for participant in participants {
            if case .remote(let playerID, _) = participant { return playerID }
        }
        return nil
    }

    /// 테스트용: 무대의 주사위 자세.
    func stageOrientation(slot: Int) -> simd_quatf? { stage.orientation(slot: slot) }

    /// 테스트용: 도착한 로그를 전부 재생할 때까지 기다린다.
    /// 로그가 아직 도착하지 않았을 수 있으므로 잠깐(최대 2초) 기다린 뒤,
    /// 실시간 갱신은 여러 로그가 잇따라 오므로 50ms 동안 새 이벤트가 없을 때까지 더 기다린다.
    func waitForIncoming() async {
        let before = record.log.events.count
        let deadline = ContinuousClock.now + .seconds(2)
        while replayTask == nil || record.log.events.count == before {
            if ContinuousClock.now > deadline || lastTransportError != nil { break }
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(5))
        }
        var settled = -1
        while true {
            await replayTask?.value
            let count = record.log.events.count
            if count == settled { break }
            settled = count
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// 끝난 판을 접고 같은 모드로 새 판을 시작한다.
    /// 저장 파일은 MatchStore.save가 게임 종료 시점에 이미 지웠으므로 기록만 갈아끼우면 된다.
    func startNewGame() {
        guard !isBusy, visibleState.phase == .finished else { return }
        var participants = record.participants
        var mode = record.mode
        // 이전 3–4인 기록은 끝까지 두고, 그다음 새 판만 앞의 두 사람으로 연다.
        if case .passAndPlay = mode, participants.count > 2 {
            participants = Array(participants.prefix(2))
            mode = .passAndPlay(names: participants.map(\.displayName))
        }
        record = MatchRecord(mode: mode, participants: participants,
                             log: participants.count > 1 ? .awaitingOpening(playerCount: participants.count) : MatchLog(playerCount: 1))
        visibleState = record.log.state
        prepareOpening()
        opening?.start()
        noteTurn()
        nextThrowDirection = nil
        pendingHandoff = false
        throwHints = []
        didNotifyFinished = false
        stage.reset()
        onLogChanged?(record)
        scheduleTurnOwner(announceHandoff: false)
    }

    /// Assist가 켜져 있고 아직 비어 있는 칸에 대해서만 예상 점수를 준다.
    func previewScore(_ category: ScoreCategory) -> Int? {
        guard assistEnabled,
              visibleState.phase == .rolling,
              !visibleState.scorecards[visibleState.currentPlayer].isFilled(category)
        else { return nil }
        return category.score(visibleState.dice)
    }

    // MARK: - 내부

    /// 출처를 가리지 않는 실제 실행 경로. 봇도 여기로 들어온다.
    private func perform(_ intent: Intent) async {
        guard currentSeat != nil, !isBusy, visibleState.allows(intent) else {
            // 굴리지 못하고 되돌아가면 이번 스와이프의 방향은 버린다.
            // 제스처는 조건 없이 방향을 설정하는데, 여기서 소비하지 않고 반려하면
            // 연출 중에 왼쪽으로 쓸어넘긴 방향이 "다음" 굴림에 뒤늦게 적용된다.
            if case .roll = intent { nextThrowDirection = nil }
            return
        }
        isBusy = true
        defer { isBusy = false }

        switch intent {
        case .roll:
            // 굴림은 performRoll이 착지를 기다리지 않고 이미 올렸다.
            await performRoll()
        case .toggleHold(let index):
            await commitEvents([.holdToggled(index)])
            guard serverEnd == nil else { return }
            stage.placeHeld(visibleState.held.sorted(), values: visibleState.dice)
            onHoldToggled?()
            await publishProgressIfOnline()
        case .commit(let category):
            let points = category.score(visibleState.dice)
            let bonusBefore = visibleState.scorecards[visibleState.currentPlayer].upperBonus
            let seat = visibleState.currentPlayer
            var events: [Event] = [.committed(category, points)]
            let afterCommit = visibleState.applying(events[0])
            events.append(afterCommit.isAllScored ? .gameEnded : .turnAdvanced)
            await commitEvents(events)
            guard serverEnd == nil else { return }
            let bonusReached = bonusBefore == 0 && visibleState.scorecards[seat].upperBonus > 0
            onCommitted?(category, points, bonusReached)
            if !participants[seat].isHuman {
                lastOpponentCommit = OpponentCommit(seat: seat, category: category, points: points)
            }
            if !visibleState.isAllScored {
                stage.reset()
                scheduleTurnOwner(announceHandoff: true)
            }
            await publishTurnIfNeeded()
        }
        notifyFinishedIfNeeded()
    }

    /// 판이 끝났다고 한 번만 알린다. 서버에 결과를 올린 뒤에 부른다.
    private func notifyFinishedIfNeeded() {
        guard serverEnd != nil || visibleState.phase == .finished, !didNotifyFinished, !finishingAfterDrop else { return }
        didNotifyFinished = true
        balances?.noteFinished()
        onFinished?()
    }

    /// 이 판을 접는다. 화면을 떠난 세션이 계속 수신·재생하며 살아 있지 않도록 컨테이너가 부른다.
    /// 다시 `startListening()`을 부르면 처음처럼 새 루프가 뜬다.
    func stop() {
        clockSession.stop()
        opening?.stop()
        multiOpening?.stop()
        openingTask?.cancel(); openingTask = nil
        reactions?.stop()
        balances?.stop()
        listenTask?.cancel(); listenTask = nil
        presenceTask?.cancel(); presenceTask = nil
        connectionTask?.cancel(); connectionTask = nil
        replayTask?.cancel(); replayTask = nil
        botTask?.cancel(); botTask = nil
        drivingTurn = nil
    }

    /// 앱이 앞으로 돌아왔을 때 등, 서버 상태를 즉시 다시 읽는다.
    func resync() async {
        await transport?.refresh()
    }

    /// 턴 도중의 굴림·고정을 바로 올린다. 상대 화면이 내 플레이를 실시간으로 따라오게 하기 위해서다.
    private func publishProgressIfOnline() async {
        guard transport != nil, serverEnd == nil else { return }
        await publish(try? payload(finished: false, turnSeat: visibleState.currentPlayer))
    }

    /// 내 턴이 끝나 원격 좌석에게 넘어갔거나 게임이 끝났으면 로그를 올린다.
    private func publishTurnIfNeeded() async {
        guard transport != nil, serverEnd == nil else { return }
        if visibleState.phase == .finished {
            await publish(try? payload(finished: true, turnSeat: nil))
        } else if isGroup || isRemote(currentParticipant) {
            // 3–4좌석 판은 다음 차례가 나나 내가 두는 컴퓨터여도 다른 기기가 따라오도록 늘 올린다.
            await publish(try? payload(finished: false, turnSeat: visibleState.currentPlayer))
        }
    }

    /// 보내지 못했다. 3–4좌석 판에서 서버가 아직 모르는 빠짐으로 거절한 쓰기는 오류로 보이지 않고 행을 다시 읽는다 —
    /// 받은 빠짐을 내 기록에 더한 뒤 내 수를 다시 올린다.
    private func noteSendFailure(_ error: any Error) {
        guard serverEnd == nil else { return }
        // 경합에 진 쓰기도 같다. 다시 읽은 서버 기록이 내 것과 다르면 서버를 따르고, 내 기록의 앞부분이면 내 수를 다시 올린다.
        if error is GroupWriteRejection, let transport {
            Task { await transport.refresh() }
            return
        }
        lastTransportError = "서버에 보내지 못해 다시 시도하는 중이다"
    }

    private func isRemote(_ participant: Participant) -> Bool {
        if case .remote = participant { true } else { false }
    }

    /// 요트 로그를 전송용 JSON으로 싼다. 총점 동점이면 승자 없음(무승부). 3–4좌석 판은 확인된 서버 사건 수 위에만 쓴다.
    private func payload(finished: Bool, turnSeat: Int?) throws -> TurnPayload {
        let winner = finished ? (isGroup ? groupWinnerSeat : winnerSeat) : nil
        return TurnPayload(log: try record.log.encoded(), eventCount: record.log.events.count, hints: throwHints,
                           turnSeat: turnSeat, winnerSeat: winner, finished: finished,
                           totals: visibleState.scorecards.map(\.total), baseCount: isGroup ? confirmedCount : nil)
    }

    /// 굴림을 담은 payload. 아직 착지하지 않아 `record`에 없는 굴림과 힌트를 덧붙여 싼다. 온라인이 아니면 nil.
    private func rollPayload(values: [Int], hint: ThrowHint) -> TurnPayload? {
        guard transport != nil else { return nil }
        var log = record.log
        log.append(.rolled(values))
        guard let encoded = try? log.encoded() else {
            lastTransportError = "서버에 보내지 못해 다시 시도하는 중이다"
            return nil
        }
        return TurnPayload(log: encoded, eventCount: log.events.count, hints: throwHints + [hint],
                           turnSeat: visibleState.currentPlayer, winnerSeat: nil, finished: false,
                           totals: visibleState.scorecards.map(\.total), baseCount: isGroup ? confirmedCount : nil)
    }

    /// 미리 싼 payload를 올린다. 싸는 일은 부르기 전에 끝나 있어 연출과 동시에 돌려도 상태를 읽지 않는다.
    /// 3–4좌석 판에서 걸린 쓰기는 서버 행이 그 사건 수가 되었다는 뜻이라 확인된 사건 수로 삼는다.
    private func publish(_ payload: TurnPayload?) async {
        guard let transport, serverEnd == nil else { return }
        guard let payload else { lastTransportError = "서버에 보내지 못해 다시 시도하는 중이다"; return }
        do {
            try await transport.publish(payload)
            if payload.baseCount != nil { confirmedCount = payload.eventCount }
            if serverEnd == nil { lastTransportError = nil }
        } catch {
            noteSendFailure(error)
        }
    }

    /// 상대 플레이를 재생할 때 이벤트 사이에 두는 뜸. 실제 상대의 손놀림보다 빨리 지나가면 뭘 했는지 읽을 수 없다.
    static let remotePauseAfterRoll: Duration = .milliseconds(700)
    static let remotePauseAfterHold: Duration = .milliseconds(600)
    static let remotePauseAfterCommit: Duration = .milliseconds(1500)

    private func remotePause(_ duration: Duration) async {
        guard !reduceMotion else { return }
        try? await Task.sleep(for: duration)
    }

    /// 상대가 보낸 로그에서 내가 모르는 이벤트만 검증하며 재생한다.
    /// 굴림은 3D로 보여주고, 고정·기록은 적용한 뒤 잠깐 멈춰 눈으로 따라올 시간을 준다.
    /// 뜸은 한 번에 받은 이벤트 사이에만 둔다. 상대가 고정을 빠르게 바꾸면 이벤트가 하나씩 따로 오는데,
    /// 그 끝마다 쉬면 다음 갱신이 그만큼 밀려 내 화면이 점점 뒤처진다.
    private func replay(remote update: RemoteUpdate) async {
        guard let log = try? MatchLog.decoded(from: update.log) else {
            lastTransportError = "상대의 기록을 읽을 수 없다"
            return
        }
        guard !openingConflict, serverEnd == nil else { return }
        guard log.rulesVersion == record.log.rulesVersion else { _ = rejectOpening(); return }
        if let value = log.opening, !applyOpening(value) { return }
        guard !record.log.needsOpening else { return }
        // 상대의 힌트를 합친다 (같은 이벤트 번호는 하나만)
        for hint in update.hints where !throwHints.contains(where: { $0.event == hint.event }) {
            throwHints.append(hint)
        }
        if isGroup {
            guard log.playerCount == record.log.playerCount, await reconcileGroup(with: log, confirmed: update.confirmed) else { return }
        }
        let mine = record.log.events
        guard log.playerCount == record.log.playerCount,
              log.events.count > mine.count,
              Array(log.events.prefix(mine.count)) == mine
        else {
            if log.events.count > mine.count { lastTransportError = "상대의 기록이 내 기록과 어긋난다" }
            return
        }
        let arrived = log.events.count - mine.count
        defer { isBusy = false }
        for (offset, event) in log.events.dropFirst(mine.count).enumerated() {
            guard !openingConflict, serverEnd == nil else { return }
            let eventIndex = mine.count + offset
            let isLast = offset == arrived - 1
            if isGroup { applyArrivedDrops(log.drops, through: eventIndex) }
            guard visibleState.canApply(event) else {
                lastTransportError = "상대가 보낸 이벤트가 규칙에 맞지 않는다: \(event)"
                return
            }
            isBusy = true
            switch event {
            case .rolled(let values):
                let slots = visibleState.rollableIndices
                let hint = throwHints.first { $0.event == eventIndex }
                _ = await stage.roll(values: values, slots: slots,
                                     direction: ThrowDirection.allCases.randomElement() ?? .center,
                                     skipAnimation: reduceMotion, hint: hint,
                                     onCue: { [weak self] cue in self?.onCollisionCue?(cue) })
                guard !openingConflict, serverEnd == nil else { return }
                record.log.append(event)
                visibleState = visibleState.applying(event)
                if !isLast { await remotePause(Self.remotePauseAfterRoll) }
            case .holdToggled:
                record.log.append(event)
                visibleState = visibleState.applying(event)
                stage.placeHeld(visibleState.held.sorted(), values: visibleState.dice)
                onHoldToggled?()
                if !isLast { await remotePause(Self.remotePauseAfterHold) }
            case .committed(let category, let points):
                let seat = visibleState.currentPlayer
                record.log.append(event)
                visibleState = visibleState.applying(event)
                onCommitted?(category, points, false)
                lastOpponentCommit = OpponentCommit(seat: seat, category: category, points: points)
                if !isLast { await remotePause(Self.remotePauseAfterCommit) }
            case .gameEnded:
                record.log.append(event)
                visibleState = visibleState.applying(event)
            case .turnAdvanced:
                record.log.append(event)
                visibleState = visibleState.applying(event)
                stage.reset()
            }
            noteTurn()
            isBusy = false
        }
        guard !openingConflict, serverEnd == nil else { return }
        if isGroup {
            applyArrivedDrops(log.drops, through: log.events.count)
            if update.confirmed { confirmedCount = max(confirmedCount, log.events.count) }
        }
        lastTransportError = nil
        scheduleTurnOwner(announceHandoff: false)
        onLogChanged?(record)
        notifyFinishedIfNeeded()
    }

    // MARK: - 3–4좌석: 빠짐과 서버 기록 맞추기

    /// 받은 서버 기록을 내 기록과 맞춘다. 서버 행에서 읽은 기록이 내 것과 다르면 서버를 따르고, 내가 둔 수 안쪽에 새 빠짐이
    /// 있으면 내 기록에 더해 다시 맞춘다. 서버 행이 내 기록의 앞부분까지만 가졌으면 걸리지 않은 내 수를 다시 올린다.
    /// 채널 브로드캐스트로 먼저 받은 기록(`confirmed` 거짓)은 서버가 거절했거나 경합에 진 쓰기일 수 있어 내 기록을 버리지 않는다.
    /// 이어서 새 사건을 재생해야 하면 참이다.
    private func reconcileGroup(with log: MatchLog, confirmed: Bool) async -> Bool {
        let mine = record.log.events
        let common = min(mine.count, log.events.count)
        guard Array(mine.prefix(common)) == Array(log.events.prefix(common)) else {
            if confirmed { await adoptServerLog(log) }
            return false
        }
        if confirmed { confirmedCount = max(confirmedCount, common) }
        let known = record.log.drops
        if log.drops.contains(where: { $0.at <= mine.count && !known.contains($0) }) {
            guard await adoptDrops(log, confirmed: confirmed) else { return false }
        } else if confirmed, log.events.count < mine.count {
            await republishUnconfirmed()
        }
        return log.events.count > record.log.events.count
    }

    /// 서버 행이 내 기록의 앞부분까지만 가졌다. 내가 앞서 둔 수가 경합에 졌거나 보내지 못한 것이라 확인된 사건 수 위에 다시 올린다.
    /// 올리던 쓰기가 그 사이 걸렸으면 아무것도 하지 않는다.
    private func republishUnconfirmed() async {
        while isBusy, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
        guard !Task.isCancelled, serverEnd == nil, !isLocalDropped, record.log.events.count > confirmedCount else { return }
        await republish()
    }

    /// 서버가 내가 둔 수 안쪽에 적은 빠짐을 받는다. 서버보다 앞서 둔 내 수가 빠짐을 더해도 같은 좌석의 수이면 다시 맞춘 기록을
    /// 빠짐과 함께 다시 올리고(서버는 빠짐을 지우는 쓰기를 거절한다), 아니면 서버 기록을 따른다. 서버를 따랐으면 거짓이다.
    private func adoptDrops(_ log: MatchLog, confirmed: Bool) async -> Bool {
        while isBusy, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
        guard !Task.isCancelled, serverEnd == nil else { return false }
        var candidate = record.log
        let applicable = Array(log.drops.prefix { $0.at <= candidate.events.count })
        // 서버보다 앞서 둔 내 수. 서버 기록이 더 길면 없다.
        let unconfirmed = min(log.events.count, candidate.events.count)..<candidate.events.count
        guard candidate.adoptDrops(applicable), let data = try? candidate.encoded(),
              (try? MatchLog.decoded(from: data)) != nil,
              unconfirmed.isEmpty || (!candidate.state.dropped.contains(localSeat ?? -1)
                                      && Self.movers(record.log, unconfirmed) == Self.movers(candidate, unconfirmed)) else {
            if confirmed { await adoptServerLog(log) }
            return false
        }
        let fresh = applicable.dropFirst(record.log.drops.count).map(\.seat)
        let before = visibleState
        record.log = candidate
        visibleState = candidate.state
        if visibleState.currentPlayer != before.currentPlayer || visibleState.turnIndex != before.turnIndex { stage.reset() }
        if let seat = fresh.last { noteDrop(seat: seat) }
        noteTurn()
        onLogChanged?(record)
        // 빠짐으로 끝났으면 끝난 기록을 올리는 것이 곧 다시 올리기다.
        if !finishAfterDropIfNeeded(before: before), candidate.events.count > log.events.count { await republish() }
        scheduleTurnOwner(announceHandoff: false)
        return true
    }

    /// 그 사건들을 둔 좌석. 빠짐을 더하기 전과 뒤가 같아야 내가 앞서 둔 수를 그대로 둘 수 있다.
    private static func movers(_ log: MatchLog, _ range: Range<Int>) -> [Int] {
        range.map { index in
            GameState.replaying(Array(log.events.prefix(index)), playerCount: log.playerCount, firstPlayer: log.firstPlayer,
                                direction: log.opening?.turnDirection ?? 1, drops: log.drops).currentPlayer
        }
    }

    /// 서버 기록에 있는 빠짐 가운데 `index` 사건 앞까지의 것을 내 기록과 보이는 상태에 더한다. 재생 중에 사건마다 부른다.
    private func applyArrivedDrops(_ drops: [MatchLog.Drop], through index: Int) {
        let arrived = Array(drops.prefix { $0.at <= index })
        let known = record.log.drops.count
        guard arrived.count > known, record.log.adoptDrops(arrived) else { return }
        let start = visibleState
        for drop in arrived.dropFirst(known) {
            let before = visibleState.currentPlayer
            visibleState = visibleState.dropping(drop.seat)
            if visibleState.currentPlayer != before { stage.reset() }
            noteDrop(seat: drop.seat)
        }
        noteTurn()
        _ = finishAfterDropIfNeeded(before: start)
    }

    /// 서버 기록이 내 것과 달라 서버를 따른다. 내가 앞서 두었지만 서버가 받지 않은 수는 버린다.
    private func adoptServerLog(_ log: MatchLog) async {
        while isBusy, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
        guard !Task.isCancelled, serverEnd == nil, log.playerCount == record.log.playerCount else { return }
        isBusy = true
        defer { isBusy = false }
        botTask?.cancel(); botTask = nil; drivingTurn = nil
        let known = Set(record.log.drops.map(\.seat))
        let before = visibleState
        record.log = log
        visibleState = log.state
        confirmedCount = log.events.count
        if let drop = log.drops.last(where: { !known.contains($0.seat) }) { noteDrop(seat: drop.seat) }
        stage.reset()
        if visibleState.phase == .rolling {
            _ = await stage.roll(values: visibleState.dice, slots: Array(0..<YachtCore.diceCount), direction: .center, skipAnimation: true)
            stage.placeHeld(visibleState.held.sorted(), values: visibleState.dice)
        }
        lastTransportError = nil
        noteTurn()
        onLogChanged?(record)
        isBusy = false
        _ = finishAfterDropIfNeeded(before: before)
        scheduleTurnOwner(announceHandoff: false)
        notifyFinishedIfNeeded()
    }

    /// 빠짐으로 판이 끝났다(마지막 바퀴의 마지막 차례가 빠졌다). 둘 사람이 없어 아무도 `.gameEnded`를 쓰지 않으므로 남은 사람의
    /// 기기가 끝난 기록을 올리고, 다 올린 뒤에 끝났다고 알린다. 여럿이 함께 올려도 사건 수가 같은 조건 쓰기라 먼저 쓴 쪽만 걸리고
    /// 진 쪽은 다시 읽어 같은 기록을 받는다. 올리기 시작했으면 참이다.
    private func finishAfterDropIfNeeded(before: GameState) -> Bool {
        guard isGroup, before.phase != .finished, visibleState.phase == .finished, !isLocalDropped, serverEnd == nil,
              !postedDropFinish else { return false }
        postedDropFinish = true
        finishingAfterDrop = true
        botTask?.cancel(); botTask = nil; drivingTurn = nil
        Task { [weak self] in
            guard let self else { return }
            await self.republish()
            self.finishingAfterDrop = false
            self.notifyFinishedIfNeeded()
        }
        return true
    }

    private func noteDrop(seat: Int) {
        lastDrop = SeatDrop(seat: seat, reason: nil)
        refreshDropReason()
    }

    /// 시계와 기록은 서로 다른 구독으로 오므로 어느 쪽이 먼저 와도 이유를 맞춘다.
    private func refreshDropReason() {
        guard var drop = lastDrop, let reasons = clock?.dropReasons, reasons.indices.contains(drop.seat),
              let reason = reasons[drop.seat], reason != drop.reason else { return }
        drop.reason = reason
        lastDrop = drop
    }

    /// 지금 기록을 다시 올린다. 빠짐을 모른 채 올렸다가 거절된 수를 빠짐과 함께 다시 보내고, 빠짐으로 끝난 판의 끝도 올린다.
    private func republish() async {
        guard transport != nil, serverEnd == nil else { return }
        let finished = visibleState.phase == .finished
        await publish(try? payload(finished: finished, turnSeat: finished ? nil : visibleState.currentPlayer))
    }

    // MARK: - 3–4좌석: 운전 기기

    /// 운전 기기면 컴퓨터 차례를 두고, 아니면 두던 것을 멈춘다. 차례·시계·입력 가능 여부가 바뀔 때마다 부른다.
    private func driveIfNeeded() {
        guard isGroup else { return }
        let driving = isDriver
        let takeover = driving && knownDriver != localSeat
        knownDriver = driving ? localSeat : driverSeat
        guard driving, !record.log.needsOpening, serverEnd == nil, visibleState.phase != .finished, currentSeat != nil,
              case .bot(let difficulty) = currentParticipant else {
            if !driving, drivingTurn != nil { botTask?.cancel(); botTask = nil; drivingTurn = nil }
            return
        }
        let turn = clockTurnID
        guard drivingTurn != turn else { return }
        drivingTurn = turn
        botTask = Task { [weak self] in
            if takeover { await self?.catchUp() }
            await self?.runBotTurn(difficulty, turn: turn)
            if let self, self.drivingTurn == turn { self.drivingTurn = nil }
        }
    }

    /// 운전 기기를 막 이어 받았다. 앞 기기가 올린 수를 먼저 읽어 같은 사건을 두 번 쓰지 않는다.
    private func catchUp() async {
        await transport?.refresh()
        try? await Task.sleep(for: clockTiming.takeoverGrace)
        await replayTask?.value
    }

    /// 새 차례의 주인에 따라 다음 일을 정한다.
    /// - 봇: 자기 턴을 Task로 둔다.
    /// - 사람 (2인 이상): 기기를 넘기도록 핸드오프를 띄운다.
    /// - 원격: P3에서 채운다.
    private func scheduleTurnOwner(announceHandoff: Bool) {
        guard !record.log.needsOpening, serverEnd == nil, visibleState.phase != .finished else { return }
        switch currentParticipant {
        case .bot(let difficulty):
            // 3–4좌석 판의 컴퓨터는 운전 기기 하나만 둔다. 나머지 기기는 원격 차례처럼 들어오는 수를 기다린다.
            if isGroup { driveIfNeeded(); return }
            botTask = Task { [weak self] in await self?.runBotTurn(difficulty) }
        case .human:
            // 기기를 넘길 사람이 둘 이상일 때만. 봇 상대 한 판에서는 넘길 사람이 없다.
            if announceHandoff && participants.filter(\.isHuman).count > 1 { pendingHandoff = true }
        case .remote:
            break
        }
    }

    private func runBotTurn(_ difficulty: BotDifficulty, turn: Int? = nil) async {
        // perform 안에서 예약된 Task다. isBusy가 풀린 뒤에 시작해야 첫 Intent가 거부되지 않는다.
        await Task.yield()
        let bot = BotPlayer(difficulty: difficulty)
        var rng = SystemRandomNumberGenerator()
        let owner = visibleState.currentPlayer
        let turn = turn ?? clockTurnID
        var guardCounter = 0
        while visibleState.currentPlayer == owner, clockTurnID == turn, visibleState.phase != .finished, guardCounter < 40 {
            let plan = bot.plan(visibleState, using: &rng)
            guard !plan.isEmpty else { break }
            for intent in plan {
                guard visibleState.allows(intent) else { return }
                await think()
                // 3–4좌석 판은 생각하는 사이 들어온 빠짐·수를 먼저 재생하고, 운전 기기가 바뀌었으면 멈춘다.
                while isBusy, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
                guard !Task.isCancelled, !isGroup || isDriver, clockTurnID == turn, visibleState.allows(intent) else { return }
                await perform(intent)
                guardCounter += 1
            }
        }
    }

    /// 사람처럼 잠깐 뜸을 들인다. 다인 판은 동작을 줄여도 각 컴퓨터의 차례를 읽을 시간을 둔다.
    private func think() async {
        let delay: Duration = reduceMotion && participants.count <= 2 ? .milliseconds(10) : .milliseconds(Int.random(in: 350...700))
        try? await Task.sleep(for: delay)
    }

    private func performRoll() async {
        let slots = visibleState.rollableIndices
        guard let values = try? await driver.requestRoll(count: slots.count), serverEnd == nil else { return }

        // 상태는 즉시 전이시키되 화면에는 아직 노출하지 않는다
        let pending = visibleState.applying(.rolled(values))

        let direction = nextThrowDirection ?? ThrowDirection.allCases.randomElement() ?? .center
        nextThrowDirection = nil
        let plan = stage.planRoll(values: values, slots: slots, direction: direction)
        // 이 굴림의 이벤트 번호에 힌트를 매긴다.
        let hint = ThrowHint(event: record.log.events.count, trajectory: plan.trajectoryID,
                             direction: plan.direction.rawValue, yaws: plan.yaws)
        // 착지를 기다리지 않고 올린다 — 상대 화면이 같은 던지기를 거의 함께 시작한다.
        // 내 화면은 지금처럼 착지한 뒤에 드러내고, 전송은 드러낸 다음에야 기다려 느린 망이 착지를 붙잡지 않는다.
        let payload = rollPayload(values: values, hint: hint)
        async let published: Void = publish(payload)
        let outcome = await stage.play(plan, skipAnimation: reduceMotion,
                                       onCue: { [weak self] cue in self?.onCollisionCue?(cue) })
        guard serverEnd == nil else { return }
        onCollisionCues?(outcome.cues)

        // 착지한 뒤에 노출한다.
        throwHints.append(hint)
        record.log.append(.rolled(values))
        visibleState = pending
        noteTurn()
        try? await driver.submit(.rolled(values))
        guard serverEnd == nil else { return }
        onLogChanged?(record)
        await published
    }

    private func commitEvents(_ events: [Event]) async {
        var state = visibleState
        var log = record.log
        for event in events {
            guard serverEnd == nil else { return }
            log.append(event)
            state = state.applying(event)
            try? await driver.submit(event)
        }
        guard serverEnd == nil else { return }
        record.log = log
        visibleState = state
        noteTurn()
        onLogChanged?(record)
    }
}
