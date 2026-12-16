import Foundation
import Observation
import GameCore
import GameBots
import YachtBot

/// 기기 안 사과 게임 경기. 사람은 좌석 0이고 나머지는 컴퓨터(0–3명, 0명이면 혼자 하는 판)다. 모든 좌석이 같은 씨앗의 판을 각자 풀고,
/// 제한 시간이 다 되거나 모든 좌석이 더 둘 수 없으면 끝나 점수로 순위를 정한다. 상대의 판은 보이지 않고 점수만 보이며, 동시에 진행하므로
/// 선을 정하지 않는다. 남은 시간은 끝나는 시각(`endsAt`)을 기준으로 계산해 앱이 잠깐 멈췄다 돌아와도 틀어지지 않는다.
@MainActor
@Observable
final class AppleLocalMatch {
    enum Phase: Equatable, Sendable {
        /// 시작 전. 시간이 흐르지 않고 아무도 두지 못한다.
        case ready
        case playing
        case finished(Ending)
    }

    enum Ending: Equatable, Sendable {
        /// 제한 시간이 다 됐다.
        case timeUp
        /// 모든 좌석이 더 둘 수 없다.
        case noMoves
    }

    /// 좌석별 컴퓨터 세기. 좌석 0(사람)은 nil이다.
    let levels: [BotDifficulty?]
    /// 모든 좌석이 받은 판의 씨앗.
    let seed: UInt64
    /// 제한 시간(초).
    let seconds: TimeInterval
    private(set) var phase: Phase = .ready
    /// 좌석별 판. 화면은 내 판(`boards[0]`)만 그리고 다른 좌석은 점수만 보인다.
    private(set) var boards: [AppleGame.State]
    /// 끝나는 시각. 시작 전에는 nil이다.
    private(set) var endsAt: Date?
    /// 내가 한 번에 지운 가장 많은 사과 수. 미션 판정이 읽는다.
    private(set) var bestClear = 0
    /// 판이 끝나면(시간이 다 됐거나 모두 더 둘 수 없으면) 한 번 부른다. 판을 닫아(`stop`) 도중에 나간 판은 부르지 않는다.
    @ObservationIgnored var onFinish: (@MainActor () -> Void)?
    /// 끝난 혼자 하기 판의 최고 기록. `AppContainer`가 끝날 때 채우고 결과 화면이 읽는다. 컴퓨터 대전과 0점 첫 판은 nil이다.
    var bestRecord: AppleBestRecord?

    private let now: @MainActor () -> Date
    private let computerDelay: @MainActor (BotLevel) -> Duration
    /// 끝난 시각. 일찍 끝난 판의 남은 시간을 그때로 멈춘다.
    @ObservationIgnored private var endedAt: Date?
    /// 좌석별 판이 더 둘 수 없는가. 막힌 판은 더 바뀌지 않으므로 바뀐 좌석만 다시 센다.
    @ObservationIgnored private var stuck: [Bool]
    /// 컴퓨터 좌석별 수 선택 난수. 같은 씨앗이면 같은 수를 둔다.
    @ObservationIgnored private var randoms: [SplitMix]
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var closed = false

    /// 새 경기. 컴퓨터는 앞의 셋까지 쓴다. 씨앗을 주지 않으면 무작위로 정한다. 판 크기와 제한 시간의 기본값은 `AppleGame`을 따른다.
    /// `now`와 `computerDelay`는 테스트가 시계와 컴퓨터의 수 사이 간격을 바꿀 때만 넘긴다.
    init(computers: [BotDifficulty], seed: UInt64? = nil,
         columns: Int = AppleGame.defaultColumns, rows: Int = AppleGame.defaultRows,
         seconds: TimeInterval = TimeInterval(AppleGame.defaultSeconds),
         now: @escaping @MainActor () -> Date = { Date() },
         computerDelay: @escaping @MainActor (BotLevel) -> Duration = AppleLocalMatch.thinking) {
        let seed = seed ?? UInt64.random(in: .min ... .max)
        let board = AppleGame.initial(seed: seed, columns: columns, rows: rows)
        levels = [nil] + computers.prefix(3).map(Optional.some)
        self.seed = seed
        self.seconds = seconds
        boards = Array(repeating: board, count: levels.count)
        stuck = Array(repeating: !AppleGame.hasMove(in: board), count: levels.count)
        randoms = levels.indices.map { SplitMix(seed: seed &+ UInt64($0)) }
        self.now = now
        self.computerDelay = computerDelay
    }

    /// 좌석 이름: 나, 컴퓨터(하나면) 또는 컴퓨터 1–3.
    var names: [String] {
        levels.indices.map { $0 == 0 ? "나" : levels.count == 2 ? "컴퓨터" : "컴퓨터 \($0)" }
    }

    var scores: [Int] { boards.map(\.score) }

    /// 남은 초. 시작 전에는 제한 시간 그대로이고, 일찍 끝나면 끝난 때로 멈춘다. 화면은 `TimelineView` 안에서 읽는다.
    var remaining: TimeInterval {
        guard let endsAt else { return seconds }
        return max(0, endsAt.timeIntervalSince(endedAt ?? now()))
    }

    /// 좌석별 점수와 순위를 순위·좌석 순으로. 결과 화면은 `GroupResultPresentation.standings(_:money:isOnline:)`에 그대로 넘긴다.
    var standings: [GroupStanding] {
        let ranks = Self.ranks(scores)
        return levels.indices.map { seat in
            GroupStanding(seat: seat, name: names[seat], total: scores[seat], rank: ranks[seat], dropped: false,
                          isBot: levels[seat] != nil, isMe: seat == 0)
        }
        .sorted { ($0.rank ?? 0, $0.seat) < ($1.rank ?? 0, $1.seat) }
    }

    /// 끝난 컴퓨터 대전에서 내가 단독 1등인가. 공동 1등, 혼자 하는 판, 끝나지 않은 판(나간 판 포함)은 거짓이다.
    var wonAlone: Bool {
        guard case .finished = phase, let best = scores.dropFirst().max() else { return false }
        return scores[0] > best
    }

    /// 1부터. 나보다 점수가 높은 좌석 수 + 1이라 동점은 같은 순위다(1·2·2·4).
    static func ranks(_ scores: [Int]) -> [Int] {
        scores.map { score in 1 + scores.filter { $0 > score }.count }
    }

    /// 컴퓨터의 수 사이 기본 간격(`AppleBot.thinkMillis`).
    nonisolated static func thinking(_ level: BotLevel) -> Duration {
        var random = SystemRandomNumberGenerator()
        return .milliseconds(AppleBot.thinkMillis(level: level, using: &random))
    }

    /// 시계를 켜고 컴퓨터를 움직인다. 처음부터 아무도 둘 수 없는 판이면 바로 끝난다.
    func start() {
        guard phase == .ready, !closed else { return }
        endsAt = now().addingTimeInterval(seconds)
        phase = .playing
        guard !stuck.allSatisfy({ $0 }) else { finish(.noMoves); return }
        tasks.append(Task { [weak self] in
            while let left = self?.timeLeft {
                if left <= 0 { self?.finish(.timeUp); return }
                try? await Task.sleep(for: .seconds(left))
                if Task.isCancelled { return }
            }
        })
        for (seat, difficulty) in levels.enumerated() {
            guard let difficulty else { continue }
            let level = BotLevel(rawValue: difficulty.rawValue) ?? .normal
            tasks.append(Task { [weak self] in
                while let delay = self?.delay(level) {
                    try? await Task.sleep(for: delay)
                    guard !Task.isCancelled, self?.computerMove(seat: seat, level: level) == true else { return }
                }
            })
        }
    }

    /// 내 수. 진행 중이고 시간이 남았으며 성립할 때만 적용하고, 적용했는지 돌려준다.
    @discardableResult
    func play(_ rect: AppleGame.Rect) -> Bool {
        guard accepting(), AppleGame.canApply(rect, to: boards[0]) else { return false }
        let before = boards[0].score
        boards[0] = AppleGame.apply(rect, to: boards[0])
        bestClear = max(bestClear, boards[0].score - before)
        changed(seat: 0)
        return true
    }

    /// 판을 닫는다. 시계와 컴퓨터를 모두 멈추고 이후의 수를 받지 않는다.
    func stop() {
        closed = true
        tasks.forEach { $0.cancel() }
        tasks = []
    }

    // MARK: 내부

    private var timeLeft: TimeInterval? { phase == .playing ? remaining : nil }

    private func delay(_ level: BotLevel) -> Duration? { phase == .playing ? computerDelay(level) : nil }

    /// 수를 받을 수 있는가. 시간이 다 됐으면 여기서 판을 끝낸다.
    private func accepting() -> Bool {
        guard phase == .playing, !closed, let endsAt else { return false }
        guard now() < endsAt else { finish(.timeUp); return false }
        return true
    }

    /// 컴퓨터가 한 수 둔다. 계속 둘 수 있으면 참이다.
    private func computerMove(seat: Int, level: BotLevel) -> Bool {
        guard accepting(), let move = AppleBot.move(for: boards[seat], level: level, using: &randoms[seat]) else { return false }
        boards[seat] = AppleGame.apply(move, to: boards[seat])
        changed(seat: seat)
        return phase == .playing && !stuck[seat]
    }

    private func changed(seat: Int) {
        stuck[seat] = !AppleGame.hasMove(in: boards[seat])
        if stuck.allSatisfy({ $0 }) { finish(.noMoves) }
    }

    private func finish(_ ending: Ending) {
        guard phase == .playing else { return }
        phase = .finished(ending)
        endedAt = now()
        tasks.forEach { $0.cancel() }
        tasks = []
        onFinish?()
    }
}
