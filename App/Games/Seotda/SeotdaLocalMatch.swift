import Foundation
import Observation
import GameCore
import GameBots
import YachtBot

/// 컴퓨터 보상 표. 앱은 지갑(`WalletStore`)으로, 시험은 가짜로 넣는다.
@MainActor
protocol SeotdaRewards: AnyObject {
    func begin(level: BotDifficulty) async
    /// 경기가 끝나면 부른다. 이기면 청구해 받은 금액을, 지거나 받지 못하면 nil을 돌려준다.
    func finish(won: Bool) async -> Int?
    /// 받지 못한 청구를 다시 한다. 받은 금액이나 nil을 돌려준다.
    func retry() async -> Int?
}

/// 기기 안 섯다 경기. 사람은 좌석 0이고 나머지는 컴퓨터다. 수마다 상태를 저장하고, 화면이 사건 재생을 마쳤다고 알리면
/// (또는 `presentationTimeout`이 지나면) 컴퓨터가 둔다. 사람이 일어나면 지고, 혼자 남으면 이겨 보상을 청구한다(사용자 결정).
@MainActor
@Observable
final class SeotdaLocalMatch {
    private(set) var state: Seotda.State
    let levels: [BotDifficulty?]
    private(set) var result: SeotdaTableModel.Result?
    var onFinished: ((Bool) -> Void)?
    var thinking: ClosedRange<Double> = 0.7...1.3
    var presentationTimeout: Duration = .seconds(8)
    /// 서버는 표를 받은 지 60초가 안 된 섯다 청구를 거절하고 표를 남긴다(20261109). 그보다 빨리 이기면 이 시간이 지난 뒤 다시 청구한다.
    var minimumClaimAge: TimeInterval = 61
    let began: Date

    @ObservationIgnored private let store: SeotdaSaveStore
    @ObservationIgnored private let rewards: SeotdaRewards
    @ObservationIgnored private var awaitingPresentation = false
    @ObservationIgnored private var computerTask: Task<Void, Never>?
    @ObservationIgnored private var finishTask: Task<Void, Never>?
    @ObservationIgnored private var rewardTask: Task<Void, Never>?

    static let ante = 10_000
    static let startingChips = 200_000

    var players: [SeotdaSession.Seat] {
        levels.indices.map { seat in
            seat == 0 ? SeotdaSession.Seat(name: "나", avatarStyle: 0, isComputer: false)
                : SeotdaSession.Seat(name: levels.count == 2 ? "컴퓨터" : "컴퓨터 \(seat)", avatarStyle: seat, isComputer: true)
        }
    }

    var model: SeotdaTableModel {
        var model = SeotdaSession.model(state, mySeat: 0, players: players, result: result)
        // 내가 일어나면 경기가 끝나므로, 엔진이 이어 연 컴퓨터들의 다음 판(앤티·나누기)은 화면에 넘기지 않는다.
        if let index = model.events.firstIndex(of: .stoodUp(seat: 0)) { model.events = Array(model.events.prefix(through: index)) }
        return model
    }

    /// 새 경기. 모두 판 칩 20만 원, 앤티 1만 원이고 선은 씨앗으로 정하며 시계 방향으로 돈다.
    convenience init(computers: [BotDifficulty], seed: UInt64, store: SeotdaSaveStore, rewards: SeotdaRewards) {
        let players = computers.count + 1
        let state = Seotda.start(chips: Array(repeating: Self.startingChips, count: players), ante: Self.ante,
                                 dealer: Int(seed % UInt64(players)), clockwise: true, seed: seed)
        self.init(state: state, levels: [nil] + computers, store: store, rewards: rewards)
        let level = computers.first ?? .normal
        rewardTask = Task { await rewards.begin(level: level) }
    }

    /// 저장된 경기를 이어 한다. 보상 표는 처음 받은 것을 지갑이 들고 있다.
    convenience init?(resume store: SeotdaSaveStore, rewards: SeotdaRewards) {
        guard let saved = store.load(), saved.levels.count == saved.state.players, Seotda.currentSeat(saved.state) != nil else { return nil }
        self.init(state: saved.state, levels: saved.levels, began: saved.began ?? .distantPast, store: store, rewards: rewards)
    }

    init(state: Seotda.State, levels: [BotDifficulty?], began: Date = Date(), store: SeotdaSaveStore, rewards: SeotdaRewards) {
        self.state = state
        self.levels = levels
        self.began = began
        self.store = store
        self.rewards = rewards
        store.save(SeotdaSave(state: state, levels: levels, began: began))
    }

    func start() { scheduleComputers() }

    func stop() { computerTask?.cancel() }

    func perform(_ action: SeotdaTableAction) {
        guard result == nil else { return }
        switch action {
        case .bet(let move):
            guard Seotda.currentSeat(state) == 0, Seotda.legalMoves(state).contains(move) else { return }
            state = Seotda.apply(move, to: state)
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
            if let task = computerTask { await task.value; if computerTask != nil { computerTask = nil }; continue }
            if let task = finishTask { await task.value; finishTask = nil; continue }
            return
        }
    }

    // MARK: 내부

    private func afterChange() {
        awaitingPresentation = true
        if !state.seated[0] { finish(won: false); return }
        if Seotda.winner(state) == 0 { finish(won: true); return }
        store.save(SeotdaSave(state: state, levels: levels, began: began))
    }

    private func finish(won: Bool) {
        guard result == nil else { return }
        result = .init(won: won, reward: nil)
        computerTask?.cancel()
        store.clear()
        let rewards = rewards
        let wait = began.addingTimeInterval(minimumClaimAge).timeIntervalSinceNow
        finishTask = Task { [weak self] in
            var paid = await rewards.finish(won: won)
            if won, paid == nil, wait > 0 {
                try? await Task.sleep(for: .seconds(wait))
                paid = await rewards.retry()
            }
            guard let self else { return }
            if won { self.result = .init(won: true, reward: paid) }
            self.onFinished?(won)
        }
    }

    private func scheduleComputers() {
        guard computerTask == nil, result == nil, let seat = Seotda.currentSeat(state), levels[seat] != nil else { return }
        computerTask = Task { [weak self] in
            await self?.runComputers()
            self?.computerTask = nil
        }
    }

    private func runComputers() async {
        while !Task.isCancelled, result == nil, let seat = Seotda.currentSeat(state), let level = levels[seat] {
            await waitForPresentation()
            let delay = Double.random(in: thinking)
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled, result == nil, Seotda.currentSeat(state) == seat else { return }
            let snapshot = state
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
    init(wallet: WalletStore) { self.wallet = wallet }

    func begin(level: BotDifficulty) async { await wallet.beginComputerGame(game: Seotda.id, level: level) }

    func finish(won: Bool) async -> Int? {
        await wallet.finishComputerGame(won: won)
        return won ? wallet.lastReward?.paid : nil
    }

    /// 남은 청구를 다시 한다(지갑 갱신이 남은 표를 청구한다).
    func retry() async -> Int? {
        await wallet.refresh()
        return wallet.lastReward?.paid
    }
}
