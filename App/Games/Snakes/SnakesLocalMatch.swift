import Foundation
import Observation
import GameCore

/// 뱀주사위 컴퓨터 보상 표. 앱은 지갑(`WalletStore`)으로, 시험은 가짜로 넣는다. 보상은 단계 대신 컴퓨터 수로 정한다.
@MainActor
protocol SnakesRewards: AnyObject {
    func begin(computers: Int) async
    /// 경기가 끝나면 부른다. 이기면 청구해 받은 보상을, 지거나 받지 못하면 nil을 돌려준다.
    func finish(won: Bool) async -> BotReward?
    /// 받지 못한 이 판의 청구를 다시 한다. 받은 보상이나 nil을 돌려준다. `publish`가 거짓이면(판을 닫은 뒤)
    /// 받아도 지갑의 마지막 보상으로 올리지 않는다(다른 판의 결과 카드에 끼지 않는다).
    func retry(publish: Bool) async -> BotReward?
    /// 보상을 청구하는 판인가. 거짓이면(방의 컴퓨터 판) 이겨도 최소 시간을 기다려 다시 청구하지 않는다.
    var claims: Bool { get }
}

extension SnakesRewards {
    var claims: Bool { true }
}

/// 방의 컴퓨터 판(사람 하나와 컴퓨터): 대기실에 매인 판이라 보상이 없다.
@MainActor
final class NoSnakesRewards: SnakesRewards {
    func begin(computers: Int) async {}
    func finish(won: Bool) async -> BotReward? { nil }
    func retry(publish: Bool) async -> BotReward? { nil }
    var claims: Bool { false }
}

/// 기기 안 뱀주사위 경기. 사람은 좌석 0이고 나머지는 컴퓨터다. 새 경기는 가위바위보로 선(과 3–4인의 방향)을 정한 뒤 판을 열고,
/// 그때부터 굴림마다 상태를 저장한다. 시작 팝업을 닫기 전에는 아무도 굴리지 않고, 화면이 사건 재생을 마쳤다고 알리면
/// (또는 `presentationTimeout`이 지나면) 컴퓨터가 굴린다. 내가 100칸에 먼저 닿으면 이겨 보상을 청구하고, 컴퓨터가 닿거나 나가면 진다.
@MainActor
@Observable
final class SnakesLocalMatch {
    /// 판. 새 경기는 가위바위보로 선을 정하기 전까지 nil이다.
    private(set) var state: Snakes.State?
    /// 가위바위보: 컴퓨터가 하나면 두 사람 가위바위보(이긴 사람이 선·후), 둘·셋이면 여럿 가위바위보(이긴 사람이 선이고 방향을 고른다).
    private(set) var opening: OpeningSession?
    private(set) var multiOpening: MultiOpeningSession?
    let computers: Int
    let map: Snakes.MapID
    private(set) var introSeen: Bool
    private(set) var result: SnakesTableModel.Result?
    var onFinished: ((Bool) -> Void)?
    /// 굴림에서 이룬 미션 id를 알린다(오르는 길, 더블 둘, 내려가는 길 없이 이김). 메뉴에서 연 판에만 잇고 방의 컴퓨터 판은 비워 둔다.
    /// 표 받기가 끝난 뒤, 컴퓨터 보상 청구가 표를 지우기 전에 부른다.
    @ObservationIgnored var onMissions: (@MainActor (Set<String>) -> Void)?
    var rollDelay: ClosedRange<Double> = 0.4...0.8
    var presentationTimeout: Duration = .seconds(12)
    /// 서버는 표를 받은 지 30초가 안 된 뱀주사위 청구를 거절하고 표를 남긴다(20261112). 그보다 빨리 이기면 이 시간이 지난 뒤 다시 청구한다.
    var minimumClaimAge: TimeInterval = 31
    /// 재청구가 또 거절되면(표 받기가 늦어 서버의 30초가 아직이면) 이 간격으로 `retryCount`번까지 다시 청구한다.
    var retryGap: TimeInterval = 3
    var retryCount = 3
    let began: Date

    @ObservationIgnored private let store: SnakesSaveStore
    @ObservationIgnored let rewards: SnakesRewards
    @ObservationIgnored private var seed: UInt64
    @ObservationIgnored private var awaitingPresentation = false
    @ObservationIgnored private var computerTask: Task<Void, Never>?
    @ObservationIgnored private var finishTask: Task<Void, Never>?
    /// 판을 닫았다(`stop`). 이 판의 재청구는 끝까지 하되 결과를 바꾸거나 지갑의 마지막 보상으로 올리지 않는다.
    @ObservationIgnored private var detached = false
    @ObservationIgnored private var rewardTask: Task<Void, Never>?
    /// 미션 기록기. 이어 하기 저장에 함께 두어 직전 더블과 내려감을 잃지 않는다.
    @ObservationIgnored private var missionTracker = SnakesMissionTracker()
    /// 표를 받기를 기다리는 미션과 그 기다림.
    @ObservationIgnored private var pendingMissions: Set<String> = []
    @ObservationIgnored private var missionTask: Task<Void, Never>?

    var players: [SnakesSession.Seat] {
        (0...computers).map { seat in
            seat == 0 ? SnakesSession.Seat(name: "나", isComputer: false)
                : SnakesSession.Seat(name: computers == 1 ? "컴퓨터" : "컴퓨터 \(seat)", isComputer: true)
        }
    }

    var model: SnakesTableModel? {
        state.map { SnakesSession.model($0, mySeat: 0, players: players, introSeen: introSeen, result: result) }
    }

    /// 새 경기. 컴퓨터 1–3명과 고른 맵으로, 가위바위보로 선과 방향을 정하며 주사위 수열은 `seed`로 한다.
    /// `hands`는 시험이 컴퓨터의 손을 정할 때만 쓴다.
    convenience init(computers: Int, map: Snakes.MapID, seed: UInt64, store: SnakesSaveStore, rewards: SnakesRewards,
                     hands: (@Sendable (_ round: Int, _ seat: Int) -> Hand)? = nil, openingTiming: OpeningTiming = .standard) {
        self.init(state: nil, computers: max(1, min(3, computers)), map: map, introSeen: false, seed: seed, store: store, rewards: rewards)
        let count = self.computers
        rewardTask = Task { await rewards.begin(computers: count) }
        let names = players.map(\.name)
        if count == 1 {
            let session = OpeningSession(seatNames: names, mode: .computer(seat: 1, forcedHand: hands?(1, 1), forcedChoice: nil),
                                         timing: openingTiming)
            session.onDecided = { [weak self] opening in self?.open(first: opening.firstSeat, clockwise: true) }
            opening = session
        } else {
            let transport = LocalGroupOpeningTransport(seats: count + 1, bots: Set(1...count),
                                                       hands: hands ?? { _, _ in Hand.allCases.randomElement()! })
            let seats = players.enumerated().map { seat, player in
                GroupSeat(seat: seat, uid: nil, name: player.name, avatarStyle: seat,
                          bot: player.isComputer ? "normal" : nil, dropped: false, rank: nil)
            }
            multiOpening = MultiOpeningSession(seats: seats, localSeat: 0, transport: transport, initial: transport.current,
                                               revealDuration: openingTiming.reveal)
        }
    }

    /// 저장된 경기를 이어 한다. 보상 표는 처음 받은 것을 지갑이 들고 있다.
    convenience init?(resume store: SnakesSaveStore, rewards: SnakesRewards) {
        guard let saved = store.load(), Self.canResume(saved.state) else { return nil }
        self.init(state: saved.state, computers: saved.state.players - 1, map: saved.state.map, introSeen: saved.introSeen,
                  began: saved.began ?? .distantPast, missions: saved.missions, store: store, rewards: rewards)
        // 화면은 저장된 마지막 굴림의 사건을 다시 재생하므로, 그 재생을 마칠 때까지 컴퓨터가 기다린다(소리가 겹치지 않는다).
        awaitingPresentation = !saved.state.events.isEmpty
    }

    /// 이어 할 수 있는 저장인가: 좌석 2–4에 이긴 사람이 없고, 차례·선·나간 좌석이 좌석 안이며, 칸이 좌석 수만큼 있고 모두 1...100이다.
    /// 깨진 저장으로 판을 열면 좌석이나 칸을 읽다 앱이 죽으므로 열지 않는다(메뉴가 저장을 지운다).
    static func canResume(_ s: Snakes.State) -> Bool {
        let seats = 0..<s.players
        guard (2...4).contains(s.players), s.winner == nil, let turn = s.turn, seats.contains(turn), seats.contains(s.first),
              s.positions.count == s.players else { return false }
        return s.positions.allSatisfy { (1...100).contains($0) } && (s.left ?? []).allSatisfy(seats.contains)
    }

    /// `missions`는 이어 하는 판의 미션 기록이다. 기록이 없는 예전 저장은 굴림이 있었으면 처음부터 받지 못한 판으로 본다.
    init(state: Snakes.State?, computers: Int, map: Snakes.MapID, introSeen: Bool, began: Date = Date(), seed: UInt64 = 0,
         missions: SnakesMissionTracker? = nil, store: SnakesSaveStore, rewards: SnakesRewards) {
        if let missions { missionTracker = missions }
        self.state = state
        self.computers = computers
        self.map = map
        SnakesAssets.warm(map)
        self.introSeen = introSeen
        self.began = began
        self.seed = seed
        self.store = store
        self.rewards = rewards
        save()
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
        open(first: first, clockwise: status.direction != -1)
    }

    /// 가위바위보로 정한 선과 방향으로 판을 열고 그때부터 저장한다. 모든 말은 1칸에서 출발한다.
    private func open(first: Int, clockwise: Bool) {
        guard state == nil, result == nil else { return }
        state = Snakes.start(map: map, players: computers + 1, first: first, clockwise: clockwise, seed: seed)
        save()
        awaitingPresentation = true
        scheduleComputers()
    }

    func perform(_ action: SnakesTableAction) {
        guard result == nil else { return }
        switch action {
        case .dismissIntro:
            guard !introSeen else { return }
            introSeen = true
            save()
            scheduleComputers()
        case .roll:
            guard let state, introSeen, state.winner == nil, Snakes.currentSeat(state) == 0 else { return }
            self.state = Snakes.roll(state)
            afterChange()
            scheduleComputers()
        case .leave:
            finish(won: false)
        }
    }

    /// 화면이 지금 사건의 재생을 마쳤다.
    func didFinishPresenting() { awaitingPresentation = false }

    /// 컴퓨터 굴림·보상 청구가 모두 끝날 때까지 기다린다(시험용).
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

    private func save() {
        guard let state, result == nil else { return }
        store.save(SnakesSave(state: state, introSeen: introSeen, began: began, missions: missionTracker))
    }

    /// 이번 굴림을 기록기에 먹이고, 이룬 미션을 표를 받은 뒤 알린다(이어 한 판은 표가 이미 있어 바로 알린다).
    /// 미션을 잇지 않은 판도 기록은 남긴다.
    private func noteMissions() {
        guard let state else { return }
        let ids = missionTracker.feed(state, seat: 0)
        guard onMissions != nil else { return }
        pendingMissions.formUnion(ids)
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
        guard let winner = state?.winner else { save(); return }
        finish(won: winner == 0)
    }

    private func finish(won: Bool) {
        guard result == nil else { return }
        result = .init(won: won, reward: nil, ranking: state.map(SnakesSession.ranking) ?? [])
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
            if won, reward == nil, wait > 0, rewards.claims {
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
        guard computerTask == nil, result == nil, introSeen, let state, state.winner == nil,
              let seat = Snakes.currentSeat(state), seat != 0 else { return }
        computerTask = Task { [weak self] in
            await self?.runComputers()
            self?.computerTask = nil
        }
    }

    private func runComputers() async {
        while !Task.isCancelled, result == nil, let current = state, let seat = Snakes.currentSeat(current), seat != 0 {
            await waitForPresentation()
            let delay = Double.random(in: rollDelay)
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled, result == nil, let now = state, now == current else { return }
            state = Snakes.roll(now)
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

/// 지갑의 컴퓨터 보상 표로 뱀주사위 보상을 받는다(컴퓨터 수 × 5,000원).
@MainActor
final class WalletSnakesRewards: SnakesRewards {
    private let wallet: WalletStore
    /// 이 판이 청구한 표. 재청구는 이 표가 남아 있을 때만 한다.
    private var ticket: UUID?
    init(wallet: WalletStore) { self.wallet = wallet }

    func begin(computers: Int) async { await wallet.beginComputerGame(game: Snakes.id, computers: computers) }

    /// 이번 청구로 받은 금액만 돌려준다(지갑에 남은 앞선 경기의 보상을 쓰지 않는다).
    func finish(won: Bool) async -> BotReward? {
        ticket = wallet.computerTicket
        return await wallet.finishComputerGame(won: won)
    }

    func retry(publish: Bool) async -> BotReward? {
        guard let ticket else { return nil }
        return await wallet.retryPendingReward(ticket: ticket, publish: publish)
    }
}
