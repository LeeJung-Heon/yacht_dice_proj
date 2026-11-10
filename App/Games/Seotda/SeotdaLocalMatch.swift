import Foundation
import Observation
import GameCore
import GameBots
import YachtBot

/// 컴퓨터 보상 표. 앱은 지갑(`WalletStore`)으로, 시험은 가짜로 넣는다.
@MainActor
protocol SeotdaRewards: AnyObject {
    func begin(level: BotDifficulty) async
    /// 경기가 끝나면 부른다. 이기면 청구해 받은 보상을, 지거나 받지 못하면 nil을 돌려준다.
    func finish(won: Bool) async -> BotReward?
    /// 받지 못한 이 판의 청구를 다시 한다. 받은 보상이나 nil을 돌려준다. `publish`가 거짓이면(판을 닫은 뒤)
    /// 받아도 지갑의 마지막 보상으로 올리지 않는다(다른 판의 결과 카드에 끼지 않는다).
    func retry(publish: Bool) async -> BotReward?
}

/// 기기 안 섯다 경기. 사람은 좌석 0이고 나머지는 컴퓨터다. 새 경기는 가위바위보로 선(과 3–4인의 방향)을 정한 뒤 판을 열고,
/// 그때부터 수마다 상태를 저장한다. 화면이 사건 재생을 마쳤다고 알리면(또는 `presentationTimeout`이 지나면) 컴퓨터가 둔다.
/// 사람이 일어나면 지고, 혼자 남으면 이겨 보상을 청구한다(사용자 결정).
@MainActor
@Observable
final class SeotdaLocalMatch {
    /// 판. 새 경기는 가위바위보로 선을 정하기 전까지 nil이다.
    private(set) var state: Seotda.State!
    /// 가위바위보: 컴퓨터가 하나면 두 사람 가위바위보(이긴 사람이 선·후), 둘·셋이면 여럿 가위바위보(이긴 사람이 선이고 방향을 고른다).
    private(set) var opening: OpeningSession?
    private(set) var multiOpening: MultiOpeningSession?
    let levels: [BotDifficulty?]
    private(set) var result: SeotdaTableModel.Result?
    var onFinished: ((Bool) -> Void)?
    /// 손에서 이룬 미션 id를 알린다(공개에서 이김, 땡으로 이김, 큰 판). 메뉴에서 연 판에만 잇고 방의 컴퓨터 판은 비워 둔다.
    /// 표 받기가 끝난 뒤, 컴퓨터 보상 청구가 표를 지우기 전에 부른다.
    @ObservationIgnored var onMissions: (@MainActor (Set<String>) -> Void)?
    var thinking: ClosedRange<Double> = 0.7...1.3
    var presentationTimeout: Duration = .seconds(8)
    /// 서버는 표를 받은 지 60초가 안 된 섯다 청구를 거절하고 표를 남긴다(20261109). 그보다 빨리 이기면 이 시간이 지난 뒤 다시 청구한다.
    var minimumClaimAge: TimeInterval = 61
    /// 재청구가 또 거절되면(표 받기가 늦어 서버의 60초가 아직이면) 이 간격으로 `retryCount`번까지 다시 청구한다.
    var retryGap: TimeInterval = 3
    var retryCount = 3
    let began: Date

    @ObservationIgnored private let store: SeotdaSaveStore
    @ObservationIgnored let rewards: SeotdaRewards
    @ObservationIgnored private var seed: UInt64 = 0
    @ObservationIgnored private var awaitingPresentation = false
    @ObservationIgnored private var computerTask: Task<Void, Never>?
    @ObservationIgnored private var finishTask: Task<Void, Never>?
    /// 판을 닫았다(`stop`). 이 판의 재청구는 끝까지 하되 결과를 바꾸거나 지갑의 마지막 보상으로 올리지 않는다.
    @ObservationIgnored private var detached = false
    @ObservationIgnored private var rewardTask: Task<Void, Never>?
    /// 표를 받기를 기다리는 미션과 그 기다림.
    @ObservationIgnored private var pendingMissions: Set<String> = []
    @ObservationIgnored private var missionTask: Task<Void, Never>?

    static let ante = 10_000
    static let startingChips = 200_000

    var players: [SeotdaSession.Seat] {
        levels.indices.map { seat in
            seat == 0 ? SeotdaSession.Seat(name: "나", avatarStyle: 0, isComputer: false)
                : SeotdaSession.Seat(name: levels.count == 2 ? "컴퓨터" : "컴퓨터 \(seat)", avatarStyle: seat, isComputer: true)
        }
    }

    var model: SeotdaTableModel? {
        guard let state else { return nil }
        var model = SeotdaSession.model(state, mySeat: 0, players: players, result: result)
        // 내가 일어나면 경기가 끝나므로, 엔진이 이어 연 컴퓨터들의 다음 판(앤티·나누기)은 화면에 넘기지 않는다.
        if let index = model.events.firstIndex(of: .stoodUp(seat: 0)) { model.events = Array(model.events.prefix(through: index)) }
        return model
    }

    /// 새 경기. 모두 판 칩 20만 원, 앤티 1만 원이고, 가위바위보로 선과 방향을 정하며 섞기는 `seed`로 한다.
    /// `hands`는 시험이 컴퓨터의 손을 정할 때만 쓴다(컴퓨터 하나면 첫 판의 손이 늘 그 손이다).
    convenience init(computers: [BotDifficulty], seed: UInt64, store: SeotdaSaveStore, rewards: SeotdaRewards,
                     hands: (@Sendable (_ round: Int, _ seat: Int) -> Hand)? = nil, openingTiming: OpeningTiming = .standard) {
        self.init(state: nil, levels: [nil] + computers, store: store, rewards: rewards)
        self.seed = seed
        let level = computers.first ?? .normal
        rewardTask = Task { await rewards.begin(level: level) }
        let names = players.map(\.name)
        if computers.count == 1 {
            let session = OpeningSession(seatNames: names, mode: .computer(seat: 1, forcedHand: hands?(1, 1), forcedChoice: nil),
                                         timing: openingTiming)
            session.onDecided = { [weak self] opening in self?.open(dealer: opening.firstSeat, clockwise: true) }
            opening = session
        } else {
            let transport = LocalGroupOpeningTransport(seats: levels.count, bots: Set(1..<levels.count),
                                                       hands: hands ?? { _, _ in Hand.allCases.randomElement()! })
            let seats = players.enumerated().map { seat, player in
                GroupSeat(seat: seat, uid: nil, name: player.name, avatarStyle: player.avatarStyle,
                          bot: levels[seat]?.rawValue, dropped: false, rank: nil)
            }
            multiOpening = MultiOpeningSession(seats: seats, localSeat: 0, transport: transport, initial: transport.current,
                                               revealDuration: openingTiming.reveal)
        }
    }

    /// 저장된 경기를 이어 한다. 보상 표는 처음 받은 것을 지갑이 들고 있다.
    convenience init?(resume store: SeotdaSaveStore, rewards: SeotdaRewards) {
        guard let saved = store.load(), saved.levels.count == saved.state.players, Seotda.currentSeat(saved.state) != nil else { return nil }
        self.init(state: saved.state, levels: saved.levels, began: saved.began ?? .distantPast, store: store, rewards: rewards)
        // 화면은 저장된 마지막 수의 사건을 다시 재생하므로, 그 재생을 마칠 때까지 컴퓨터가 기다린다(소리가 겹치지 않는다).
        awaitingPresentation = !saved.state.events.isEmpty
    }

    init(state: Seotda.State?, levels: [BotDifficulty?], began: Date = Date(), store: SeotdaSaveStore, rewards: SeotdaRewards) {
        self.state = state
        self.levels = levels
        self.began = began
        self.store = store
        self.rewards = rewards
        if let state { store.save(SeotdaSave(state: state, levels: levels, began: began)) }
    }

    func start() {
        opening?.start()
        multiOpening?.start()
        scheduleComputers()
    }

    func stop() {
        computerTask?.cancel()
        detached = true
        opening?.stop()
        multiOpening?.stop()
    }

    /// 여럿 가위바위보에서 내 손을 낸다. 선과 방향이 정해지면 판을 연다.
    func throwHand(_ hand: Hand) async {
        guard let multiOpening, state == nil, result == nil else { return }
        await multiOpening.throwHand(hand)
        openIfDecided()
    }

    /// 여럿 가위바위보에서 마지막에 남은 내가 방향을 고른다.
    func chooseDirection(clockwise: Bool) async {
        guard let multiOpening, state == nil, result == nil else { return }
        await multiOpening.choose(clockwise: clockwise)
        openIfDecided()
    }

    private func openIfDecided() {
        guard let status = multiOpening?.status, let first = status.firstSeat else { return }
        open(dealer: first, clockwise: status.direction != -1)
    }

    /// 가위바위보로 정한 선과 방향으로 첫 판을 열고 그때부터 저장한다.
    private func open(dealer: Int, clockwise: Bool) {
        guard state == nil, result == nil else { return }
        state = Seotda.start(chips: Array(repeating: Self.startingChips, count: levels.count), ante: Self.ante,
                             dealer: dealer, clockwise: clockwise, seed: seed)
        store.save(SeotdaSave(state: state, levels: levels, began: began))
        awaitingPresentation = true
        scheduleComputers()
    }

    func perform(_ action: SeotdaTableAction) {
        guard result == nil else { return }
        switch action {
        case .bet(let move):
            guard let state, Seotda.currentSeat(state) == 0, Seotda.legalMoves(state).contains(move) else { return }
            self.state = Seotda.apply(move, to: state)
            afterChange()
            scheduleComputers()
        case .leave:
            finish(won: false)
        }
    }

    /// 화면이 지금 사건의 재생을 마쳤다.
    func didFinishPresenting() { awaitingPresentation = false }

    /// 컴퓨터 차례·보상 청구가 모두 끝날 때까지 기다린다(시험용).
    func waitForComputers() async {
        while true {
            if let task = rewardTask { await task.value; rewardTask = nil; continue }
            // 기다린 과제가 끝난 뒤 새로 생긴 과제는 지우지 않고 이어서 기다린다(지우면 두 컴퓨터 과제가 함께 돌 수 있다).
            if let task = computerTask { await task.value; if computerTask == task { computerTask = nil }; continue }
            if let task = finishTask { await task.value; finishTask = nil; continue }
            if let task = missionTask { await task.value; if missionTask == task { missionTask = nil }; continue }
            return
        }
    }

    // MARK: 내부

    /// 이번 수의 사건에서 이룬 미션을 모아, 표를 받은 뒤 알린다(이어 한 판은 표가 이미 있어 바로 알린다).
    private func noteMissions() {
        guard onMissions != nil else { return }
        pendingMissions.formUnion(MissionJudge.seotda(events: state.events, seat: 0, ante: state.ante))
        guard !pendingMissions.isEmpty else { return }
        guard let ticketTask = rewardTask else { flushMissions(); return }
        missionTask = Task { [weak self] in
            await ticketTask.value
            self?.flushMissions()
        }
    }

    private func flushMissions() {
        guard !pendingMissions.isEmpty else { return }
        let ids = pendingMissions
        pendingMissions = []
        onMissions?(ids)
    }

    private func afterChange() {
        awaitingPresentation = true
        noteMissions()
        if !state.seated[0] { finish(won: false); return }
        if Seotda.winner(state) == 0 { finish(won: true); return }
        store.save(SeotdaSave(state: state, levels: levels, began: began))
    }

    private func finish(won: Bool) {
        guard result == nil else { return }
        result = .init(won: won, reward: nil)
        computerTask?.cancel()
        store.clear()
        // 표 받기가 끝난 뒤 청구하고, 서버의 최소 시간 전에 이겼으면 그 시간 뒤 이 판의 표로 다시 청구한다.
        // 표 받기가 늦어 또 거절되면 `retryGap` 간격으로 더 청구한다. 판을 닫아도(`stop`) 청구는 끝까지 하되(다음 판의 청구가 덮지 않는다)
        // 받은 보상을 다른 판의 결과 카드에 올리지 않고 이 판의 결과도 바꾸지 않는다.
        let rewards = rewards, ticketTask = rewardTask, gap = retryGap, count = retryCount
        let wait = began.addingTimeInterval(minimumClaimAge).timeIntervalSinceNow
        finishTask = Task { [weak self] in
            await ticketTask?.value
            // 청구가 표를 지우기 전에 남은 미션을 그 표로 알린다.
            self?.flushMissions()
            var reward = await rewards.finish(won: won)
            if won, reward == nil, wait > 0 {
                try? await Task.sleep(for: .seconds(wait))
                for attempt in 0..<count where reward == nil {
                    if attempt > 0 { try? await Task.sleep(for: .seconds(gap)) }
                    reward = await rewards.retry(publish: self.map { !$0.detached } ?? false)
                }
            }
            guard let self, !self.detached else { return }
            if won {
                self.result?.reward = reward?.paid
                self.result?.rewardLimit = reward?.limit
            }
            self.onFinished?(won)
        }
    }

    private func scheduleComputers() {
        guard computerTask == nil, result == nil, let state, let seat = Seotda.currentSeat(state), levels[seat] != nil else { return }
        computerTask = Task { [weak self] in
            await self?.runComputers()
            self?.computerTask = nil
        }
    }

    private func runComputers() async {
        while !Task.isCancelled, result == nil, let current = state, let seat = Seotda.currentSeat(current), let level = levels[seat] {
            await waitForPresentation()
            let delay = Double.random(in: thinking)
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled, result == nil, Seotda.currentSeat(state) == seat else { return }
            let snapshot: Seotda.State = state
            let botLevel = BotLevel(rawValue: level.rawValue) ?? .normal
            let move = await Task.detached {
                var random = SystemRandomNumberGenerator()
                return SeotdaBot.move(for: snapshot, level: botLevel, using: &random)
            }.value
            guard !Task.isCancelled, state == snapshot else { return }
            state = Seotda.apply(move, to: state)
            afterChange()
        }
    }

    private func waitForPresentation() async {
        let deadline = ContinuousClock.now + presentationTimeout
        while awaitingPresentation, ContinuousClock.now < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(20))
        }
        awaitingPresentation = false
    }
}

/// 지갑의 컴퓨터 보상 표로 섯다 보상을 받는다.
@MainActor
final class WalletSeotdaRewards: SeotdaRewards {
    private let wallet: WalletStore
    /// 이 판이 청구한 표. 재청구는 이 표가 남아 있을 때만 한다.
    private var ticket: UUID?
    init(wallet: WalletStore) { self.wallet = wallet }

    func begin(level: BotDifficulty) async { await wallet.beginComputerGame(game: Seotda.id, level: level) }

    /// 이번 청구로 받은 금액만 돌려준다(지갑에 남은 앞선 경기의 보상을 쓰지 않는다).
    func finish(won: Bool) async -> BotReward? {
        ticket = wallet.computerTicket
        return await wallet.finishComputerGame(won: won)
    }

    /// 남은 청구를 다시 한다.
    func retry(publish: Bool) async -> BotReward? {
        guard let ticket else { return nil }
        return await wallet.retryPendingReward(ticket: ticket, publish: publish)
    }
}

/// 방의 컴퓨터 판(사람 하나와 컴퓨터): 대기실에 매인 판이라 보상이 없다.
@MainActor
final class NoSeotdaRewards: SeotdaRewards {
    func begin(level: BotDifficulty) async {}
    func finish(won: Bool) async -> BotReward? { nil }
    func retry(publish: Bool) async -> BotReward? { nil }
}
