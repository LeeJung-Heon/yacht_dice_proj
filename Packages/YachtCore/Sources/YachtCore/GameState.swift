import Foundation

/// 게임의 전체 상태. applying(_:)은 순수 함수여야 한다 —
/// 랜덤이나 시간이 새어들면 P3의 재접속 리플레이가 깨진다.
public struct GameState: Equatable, Codable, Sendable {
    public private(set) var playerCount: Int
    public private(set) var scorecards: [ScoreCard]
    public private(set) var firstPlayer: Int
    public private(set) var currentPlayer: Int
    public private(set) var turnIndex: Int
    public private(set) var dice: [Int]
    public private(set) var held: Set<Int>
    public private(set) var rollsUsed: Int
    public private(set) var phase: Phase
    /// 차례가 도는 방향(1 좌석 번호가 커지는 쪽, -1 거꾸로). 2인 판은 늘 1이다.
    public private(set) var direction: Int
    /// 빠진 좌석. 빠진 순서대로다.
    public private(set) var dropped: [Int]

    public init(playerCount: Int = 1, firstPlayer: Int = 0, direction: Int = 1) {
        precondition((1...YachtCore.maxPlayers).contains(playerCount),
                     "플레이어는 1...\(YachtCore.maxPlayers)명이다: \(playerCount)")
        precondition((0..<playerCount).contains(firstPlayer))
        self.firstPlayer = firstPlayer
        self.playerCount = playerCount
        self.scorecards = Array(repeating: ScoreCard(), count: playerCount)
        self.currentPlayer = firstPlayer
        self.turnIndex = 1
        self.dice = Array(repeating: 0, count: YachtCore.diceCount)
        self.held = []
        self.rollsUsed = 0
        self.phase = .awaitingFirstRoll
        self.direction = direction == -1 ? -1 : 1
        self.dropped = []
    }

    /// 방향대로 다음의 빠지지 않은 좌석. 모두 빠졌으면 그 자리다.
    public func nextSeat(after seat: Int) -> Int {
        for step in 1...playerCount {
            let candidate = ((seat + direction * step) % playerCount + playerCount) % playerCount
            if !dropped.contains(candidate) { return candidate }
        }
        return seat
    }

    /// 한 바퀴를 여는 좌석. 선공이 빠졌으면 방향대로 다음 남은 좌석이다.
    private var leadSeat: Int { dropped.contains(firstPlayer) ? nextSeat(after: firstPlayer) : firstPlayer }

    /// `opensRound`가 거짓이면 한 바퀴를 연 좌석이 빠져 다음 좌석이 같은 바퀴를 여는 경우라 턴 번호를 올리지 않는다.
    private mutating func advance(from seat: Int, opensRound: Bool = true) {
        dice = Array(repeating: 0, count: YachtCore.diceCount)
        held = []
        rollsUsed = 0
        phase = .awaitingFirstRoll
        currentPlayer = nextSeat(after: seat)
        // 남은 모두가 이번 턴을 마쳐야 턴 번호가 오른다.
        if opensRound, currentPlayer == leadSeat {
            turnIndex = min(turnIndex + 1, YachtCore.turnCount)
        }
    }

    /// 서버가 빠뜨린 좌석을 뺀다. 그 좌석 차례였으면 방향대로 다음 남은 좌석으로 넘긴다.
    /// 빠진 뒤 남은 좌석의 점수판이 모두 찼으면(마지막 바퀴의 마지막 차례가 빠졌으면) 그 자리에서 판이 끝난다 —
    /// 둘 사람이 없어 `.gameEnded`를 쓸 차례가 오지 않으므로, 빠짐으로 끝난 판은 그 사건 없이 끝난 것으로 본다.
    public func dropping(_ seat: Int) -> GameState {
        guard (0..<playerCount).contains(seat), !dropped.contains(seat) else { return self }
        var next = self
        let wasLead = seat == leadSeat
        next.dropped.append(seat)
        if next.phase != .finished, next.currentPlayer == seat { next.advance(from: seat, opensRound: !wasLead) }
        if next.phase != .finished, next.isAllScored { next.phase = .finished }
        return next
    }

    /// `at`이 `index` 이하인 아직 빼지 않은 좌석을 로그 순서대로 뺀다.
    func applyingDrops(_ drops: [MatchLog.Drop], through index: Int) -> GameState {
        drops.filter { $0.at <= index }.reduce(self) { $0.dropping($1.seat) }
    }

    /// 좌석별 순위(1부터). 남은 좌석은 점수 큰 순이고 같으면 같은 순위, 빠진 좌석은 그 아래이며 늦게 빠진 사람이 위다.
    public var standings: [Int] {
        var ranks = Array(repeating: 0, count: playerCount)
        let alive = (0..<playerCount).filter { !dropped.contains($0) }
        let totals = scorecards.map(\.total)
        for seat in alive { ranks[seat] = 1 + alive.filter { totals[$0] > totals[seat] }.count }
        for (order, seat) in dropped.reversed().enumerated() { ranks[seat] = alive.count + order + 1 }
        return ranks
    }

    public var rollsRemaining: Int { YachtCore.maxRollsPerTurn - rollsUsed }

    /// keep되지 않은 슬롯. rolled(_:)의 값이 이 순서대로 채워진다.
    public var rollableIndices: [Int] {
        (0..<YachtCore.diceCount).filter { !held.contains($0) }
    }

    /// 빠지지 않은 좌석의 점수판이 모두 찼는가. 빠진 사람의 빈 칸은 끝을 막지 않는다.
    public var isAllScored: Bool {
        scorecards.indices.allSatisfy { dropped.contains($0) || scorecards[$0].isComplete }
    }

    public func applying(_ event: Event) -> GameState {
        var next = self
        switch event {
        case .rolled(let values):
            let slots = next.rollableIndices
            precondition(values.count == slots.count,
                         "rolled(_:) 길이 \(values.count)가 굴릴 수 있는 주사위 \(slots.count)개와 다르다")
            precondition(values.allSatisfy { (1...6).contains($0) }, "주사위 눈은 1...6이어야 한다")
            for (slot, value) in zip(slots, values) { next.dice[slot] = value }
            next.rollsUsed += 1
            next.phase = .rolling

        case .holdToggled(let index):
            precondition((0..<YachtCore.diceCount).contains(index), "주사위 인덱스는 0...4다")
            if next.held.contains(index) { next.held.remove(index) } else { next.held.insert(index) }

        case .committed(let category, let points):
            next.scorecards[next.currentPlayer].record(category, points)

        case .turnAdvanced:
            next.advance(from: next.currentPlayer)

        case .gameEnded:
            next.phase = .finished
        }
        return next
    }

    /// 부작용이 없다. 뷰가 버튼 활성화를 판단할 때 매 렌더마다 불러도 안전하다.
    public func validate(_ intent: Intent) -> Result<Void, RuleError> {
        guard phase != .finished else { return .failure(.gameFinished) }

        switch intent {
        case .roll:
            guard rollsRemaining > 0 else { return .failure(.noRollsRemaining) }
            guard !rollableIndices.isEmpty else { return .failure(.allDiceHeld) }
            return .success(())

        case .toggleHold(let index):
            guard (0..<YachtCore.diceCount).contains(index) else { return .failure(.indexOutOfRange(index)) }
            guard phase == .rolling else { return .failure(.mustRollFirst) }
            return .success(())

        case .commit(let category):
            guard phase == .rolling else { return .failure(.mustRollFirst) }
            guard !scorecards[currentPlayer].isFilled(category) else {
                return .failure(.categoryAlreadyUsed(category))
            }
            return .success(())
        }
    }

    public func allows(_ intent: Intent) -> Bool {
        if case .success = validate(intent) { return true }
        return false
    }

    /// 신뢰할 수 없는 출처(저장 파일, 나중에는 네트워크)에서 온 이벤트가 적용 가능한지 검사한다.
    ///
    /// `applying(_:)`의 precondition들은 신뢰하는 호출자를 위한 불변식이라 위반하면 트랩을 낸다.
    /// 트랩은 잡을 수 없으므로, 손상된 저장 파일이 앱을 실행 즉시 죽이는 것을 막으려면
    /// 신뢰 경계에서 먼저 이 검사를 통과시켜야 한다. 부작용은 없다.
    ///
    /// 여기가 P3 온라인의 신뢰 경계이기도 하다. 그래서 "트랩만 막는" 수준이 아니라
    /// validate(_:)와 같은 규칙 — phase, 남은 굴림 수, 그리고 committed의 점수까지 —
    /// 를 전부 확인한다. points를 안 보면 조작된 로그의
    /// `.committed(.yacht, 999999)`가 그대로 총점이 되고, rollsRemaining을 안 보면
    /// 한 턴에 굴림을 무한히 넣을 수 있다. 로컬 전용인 지금은 사고에 그치지만
    /// 온라인에서는 그대로 익스플로잇이다.
    public func canApply(_ event: Event) -> Bool {
        guard phase != .finished else { return false }

        switch event {
        case .rolled(let values):
            return rollsRemaining > 0
                && !rollableIndices.isEmpty
                && values.count == rollableIndices.count
                && values.allSatisfy { (1...6).contains($0) }

        case .holdToggled(let index):
            return phase == .rolling && (0..<YachtCore.diceCount).contains(index)

        case .committed(let category, let points):
            return phase == .rolling
                && !scorecards[currentPlayer].isFilled(category)
                && points == category.score(dice)

        case .turnAdvanced:
            // 턴 넘김은 기록 직후에만 나온다. 기록은 phase == .rolling을 요구하고
            // committed는 phase를 바꾸지 않으므로, 여기서도 .rolling이어야 한다.
            return phase == .rolling

        case .gameEnded:
            // 모든 칸이 찬 뒤에만. 그렇지 않으면 조작된 로그가 아무 때나
            // 게임을 끝내 점수판을 얼려버릴 수 있다.
            return phase == .rolling && isAllScored
        }
    }

    public static func replaying(_ events: [Event], playerCount: Int, firstPlayer: Int = 0, direction: Int = 1,
                                 drops: [MatchLog.Drop] = []) -> GameState {
        var state = GameState(playerCount: playerCount, firstPlayer: firstPlayer, direction: direction)
        for (index, event) in events.enumerated() {
            state = state.applyingDrops(drops, through: index).applying(event)
        }
        return state.applyingDrops(drops, through: events.count)
    }
}
