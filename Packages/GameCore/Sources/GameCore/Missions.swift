import Foundation

/// 오늘의 미션 단계. 서버 `mission_catalog()`의 `tier`와 같은 문자열이다.
public enum MissionTier: String, Codable, CaseIterable, Sendable {
    case easy, medium, hard
}

/// 미션 판정이 보는 상대. "보통 이상"은 보통·어려움 컴퓨터나 온라인 사람이고, "어려움 상대"는 어려움 컴퓨터나 온라인 사람이다.
public enum MissionRival: Equatable, Sendable {
    case easyComputer, normalComputer, hardComputer
    /// 온라인에서 만난 사람.
    case person

    /// 컴퓨터 단계 이름(`"easy"`·`"normal"`·`"hard"`)으로 만든다. 모르는 이름이면 nil이다.
    public init?(computerLevel: String) {
        switch computerLevel {
        case "easy": self = .easyComputer
        case "normal": self = .normalComputer
        case "hard": self = .hardComputer
        default: return nil
        }
    }

    public var isNormalOrAbove: Bool { self != .easyComputer }
    public var isHard: Bool { self == .hardComputer || self == .person }
}

/// 미션의 문턱. 사람이 해 본 뒤 고칠 수 있게 이름 있는 값으로 둔다(설계 P22 7절).
public enum MissionRules {
    /// 요트 어려움: 내 총점.
    public static let yachtTotal = 200
    /// 요트 쉬움·보통: 스트레이트와 요트 칸에 기록한 점수.
    public static let yachtSmallStraight = 15
    public static let yachtLargeStraight = 30
    public static let yachtYacht = 50
    /// 컵퐁 쉬움·보통: 한 차례의 연속 명중.
    public static let cupPongEasyStreak = 2
    public static let cupPongMediumStreak = 4
    /// 컵퐁 어려움: 이겼을 때 남은 내 컵.
    public static let cupPongCupsLeft = 6
    /// 알까기 쉬움: 한 번 튕겨 떨어뜨린 상대 돌.
    public static let alkkagiStonesAtOnce = 2
    /// 알까기 보통: 라운드를 이긴 순간 남은 내 돌.
    public static let alkkagiStonesLeft = 3
    /// 활쏘기 쉬움: 정규 아홉 발 가운데 한 발의 점수.
    public static let archeryBullseye = 10
    /// 활쏘기 보통·어려움: 정규 아홉 발 합계.
    public static let archeryMediumTotal = 70
    public static let archeryHardTotal = 80
    /// 맞고 쉬움: 끝난 판의 내 피(쌍피는 두 장).
    public static let matgoPi = 10
    /// 맞고 보통: 내가 부른 고.
    public static let matgoGo = 1
    /// 맞고 어려움: 최종 점수.
    public static let matgoPoints = 30
    /// 섯다 보통: 족보 사다리에서 땡(1땡)까지의 단계.
    public static let seotdaTtaengStep = 12
    /// 섯다 어려움: 한 손에서 딴 돈이 앤티의 몇 배인가.
    public static let seotdaPotAntes = 20
    /// 사과 쉬움: 한 번에 지운 사과.
    public static let appleAtOnce = 4
    /// 사과 보통: 끝난 판의 내 점수.
    public static let appleScore = 60

    /// 미션 id. `<게임>.<easy|medium|hard>` 꼴이고 서버 `mission_catalog()`의 id와 같다.
    public static func id(_ game: String, _ tier: MissionTier) -> String { "\(game).\(tier.rawValue)" }
}

/// 게임마다의 미션 판정. 끝난 상태(또는 수 목록)와 내 좌석, 상대 단계를 받아 이룬 미션 id를 돌려주는 순수 함수다.
/// 이김은 엔진 결과로만 본다(서버가 끝낸 판은 엔진 결과가 없어 이김으로 세지 않는다). 상대가 여럿이면 모두가 조건을 채워야 한다.
public enum MissionJudge {
    static func allNormalOrAbove(_ rivals: [MissionRival]) -> Bool { !rivals.isEmpty && rivals.allSatisfy(\.isNormalOrAbove) }
    static func allHard(_ rivals: [MissionRival]) -> Bool { !rivals.isEmpty && rivals.allSatisfy(\.isHard) }

    // MARK: 오목

    public static func omok(_ state: Omok.State, seat: Int, rivals: [MissionRival]) -> Set<String> {
        guard Omok.outcome(state) == .win(seat: seat) else { return [] }
        var ids: Set<String> = [MissionRules.id(Omok.id, .easy)]
        if allNormalOrAbove(rivals) { ids.insert(MissionRules.id(Omok.id, .medium)) }
        if allHard(rivals) { ids.insert(MissionRules.id(Omok.id, .hard)) }
        return ids
    }

    // MARK: 컵퐁

    /// 수 기록을 처음부터 다시 적용한다. 선공을 정하지 않은 기록은 아무것도 없다.
    public static func cupPong(_ log: MoveLog<CupPong>, seat: Int, rivals: [MissionRival]) -> Set<String> {
        guard !log.needsOpening else { return [] }
        return cupPong(from: CupPong.initial(log.opening ?? .standard), moves: log.moves, seat: seat, rivals: rivals)
    }

    /// 명중하면 차례가 유지되므로 내 연속 명중은 한 차례 안의 일이다.
    static func cupPong(from start: CupPong.State, moves: [CupPong.Shot], seat: Int, rivals: [MissionRival]) -> Set<String> {
        var state = start
        var streak = 0, best = 0
        for move in moves {
            guard let thrower = state.nextSeat, CupPong.canApply(move, to: state) else { break }
            state = CupPong.apply(move, to: state)
            guard thrower == seat else { continue }
            streak = state.lastShot?.cup != nil ? streak + 1 : 0
            best = max(best, streak)
        }
        var ids: Set<String> = []
        if best >= MissionRules.cupPongEasyStreak { ids.insert(MissionRules.id(CupPong.id, .easy)) }
        if best >= MissionRules.cupPongMediumStreak { ids.insert(MissionRules.id(CupPong.id, .medium)) }
        if CupPong.outcome(state) == .win(seat: seat), state.remaining(seat: seat) >= MissionRules.cupPongCupsLeft,
           allNormalOrAbove(rivals) {
            ids.insert(MissionRules.id(CupPong.id, .hard))
        }
        return ids
    }

    // MARK: 알까기

    /// 수 기록을 처음부터 다시 적용한다. 선공을 정하지 않은 기록은 아무것도 없다.
    public static func alkkagi(_ log: MoveLog<Alkkagi>, seat: Int, rivals: [MissionRival]) -> Set<String> {
        guard !log.needsOpening else { return [] }
        return alkkagi(from: Alkkagi.initial(log.opening ?? .standard), moves: log.moves, seat: seat, rivals: rivals)
    }

    /// 쉬움은 내가 튕긴 한 번에 줄어든 상대 돌, 보통은 (누가 튕겼든) 내가 라운드를 이긴 순간의 내 돌, 어려움은 끝난 판의 라운드 승이다.
    static func alkkagi(from start: Alkkagi.State, moves: [Alkkagi.Move], seat: Int, rivals: [MissionRival]) -> Set<String> {
        var state = start
        var ids: Set<String> = []
        let other = 1 - seat
        for move in moves {
            guard let mover = state.nextSeat, Alkkagi.canApply(move, to: state) else { break }
            let next = Alkkagi.apply(move, to: state)
            if case .flick = move {
                if mover == seat, state.remaining(seat: other) - next.remaining(seat: other) >= MissionRules.alkkagiStonesAtOnce {
                    ids.insert(MissionRules.id(Alkkagi.id, .easy))
                }
                if next.roundOutcome == .win(seat: seat), next.remaining(seat: seat) >= MissionRules.alkkagiStonesLeft,
                   allNormalOrAbove(rivals) {
                    ids.insert(MissionRules.id(Alkkagi.id, .medium))
                }
            }
            state = next
        }
        if Alkkagi.outcome(state) == .win(seat: seat), state.roundWins.indices.contains(other), state.roundWins[other] == 0,
           allHard(rivals) {
            ids.insert(MissionRules.id(Alkkagi.id, .hard))
        }
        return ids
    }

    // MARK: 활쏘기

    /// 정규 아홉 발(`roundScores`)만 본다. 연장의 점수는 세지 않고, 져도 된다.
    public static func archery(_ state: Archery.State, seat: Int) -> Set<String> {
        guard (0..<Archery.seatCount).contains(seat) else { return [] }
        let shots = state.roundScores.flatMap { $0.indices.contains(seat) ? $0[seat] : [] }
        let total = shots.reduce(0, +)
        var ids: Set<String> = []
        if shots.contains(where: { $0 >= MissionRules.archeryBullseye }) { ids.insert(MissionRules.id(Archery.id, .easy)) }
        if total >= MissionRules.archeryMediumTotal { ids.insert(MissionRules.id(Archery.id, .medium)) }
        if total >= MissionRules.archeryHardTotal { ids.insert(MissionRules.id(Archery.id, .hard)) }
        return ids
    }

    // MARK: 맞고

    /// 컴퓨터 대전의 엔진 상태로 판정한다.
    public static func matgo(_ state: Matgo.State, seat: Int, rivals: [MissionRival]) -> Set<String> {
        guard (0..<Matgo.seatCount).contains(seat) else { return [] }
        return matgo(captured: state.captured[seat], gukjinAsPi: state.gukjinAsPi[seat], goCount: state.goCount[seat],
                     result: Matgo.result(state), seat: seat, rivals: rivals)
    }

    /// 온라인 판의 공개 투영으로 같은 판정을 한다. `engineEnded`가 거짓이면(서버가 시간 초과·자리 비움·나감으로 끝낸 판) 결과를 보지 않아
    /// 이겨야 하는 미션을 주지 않는다.
    public static func matgo(view: MatgoWire.View, seat: Int, rivals: [MissionRival], engineEnded: Bool) -> Set<String> {
        guard (0..<Matgo.seatCount).contains(seat), view.captured.indices.contains(seat), view.gukjinAsPi.indices.contains(seat),
              view.goCount.indices.contains(seat) else { return [] }
        return matgo(captured: view.captured[seat], gukjinAsPi: view.gukjinAsPi[seat], goCount: view.goCount[seat],
                     result: engineEnded ? view.result?.result : nil, seat: seat, rivals: rivals)
    }

    static func matgo(captured: [HwatuCard], gukjinAsPi: Bool, goCount: Int, result: MatgoResult?, seat: Int,
                      rivals: [MissionRival]) -> Set<String> {
        var ids: Set<String> = []
        if MatgoScore.score(captured, gukjinAsPi: gukjinAsPi).piCount >= MissionRules.matgoPi {
            ids.insert(MissionRules.id(Matgo.id, .easy))
        }
        guard let result, result.winner == seat, allNormalOrAbove(rivals) else { return ids }
        if goCount >= MissionRules.matgoGo { ids.insert(MissionRules.id(Matgo.id, .medium)) }
        if result.points >= MissionRules.matgoPoints { ids.insert(MissionRules.id(Matgo.id, .hard)) }
        return ids
    }

    // MARK: 섯다

    /// 마지막 수(온라인은 이어 붙인 여러 쓰기)가 낳은 사건을 훑는다. 쉬움·보통은 공개에서 이긴 손, 어려움은 한 손에서 딴 돈이다.
    /// 상대가 나가서(`stoodUp` 바로 뒤의 `uncontested`) 혼자 남아 딴 돈은 세지 않는다.
    public static func seotda(events: [Seotda.Event], seat: Int, ante: Int) -> Set<String> {
        var ids: Set<String> = []
        for (index, event) in events.enumerated() {
            switch event {
            case .showdown(let hands, .win(let winner, _)) where winner == seat:
                ids.insert(MissionRules.id(Seotda.id, .easy))
                if let cards = hands[seat], cards.count == 2,
                   SeotdaHand.evaluate(cards[0], cards[1]).step <= MissionRules.seotdaTtaengStep {
                    ids.insert(MissionRules.id(Seotda.id, .medium))
                }
            case .won(let winner, let pot) where winner == seat && ante > 0 && pot >= MissionRules.seotdaPotAntes * ante:
                if !wonByLeaving(events, wonAt: index) { ids.insert(MissionRules.id(Seotda.id, .hard)) }
            default:
                break
            }
        }
        return ids
    }

    /// 딴 사건 바로 앞이 `stoodUp` → `uncontested`면 남이 손 도중에 나가 혼자 남은 것이다. 판 칩이 떨어져 일어나는 것은 다음 판을 열 때라
    /// 딴 사건 뒤에 온다.
    private static func wonByLeaving(_ events: [Seotda.Event], wonAt index: Int) -> Bool {
        guard index >= 2, case .uncontested = events[index - 1], case .stoodUp = events[index - 2] else { return false }
        return true
    }
}

extension MissionJudge {
    // MARK: 사과 게임

    /// 끝난 대전의 내 기록으로 판정한다. 쉬움은 내가 한 번에 지운 가장 많은 사과(`bestClear`), 보통은 내 점수이고 둘 다 져도 된다.
    /// 어려움은 상대가 모두 어려움이고 내가 단독 1등인 판이다(공동 1등은 이긴 것이 아니다). 상대가 없는 판(혼자 하기)은 아무것도 없다.
    public static func apple(bestClear: Int, scores: [Int], seat: Int, rivals: [MissionRival]) -> Set<String> {
        guard !rivals.isEmpty, scores.indices.contains(seat) else { return [] }
        var ids: Set<String> = []
        if bestClear >= MissionRules.appleAtOnce { ids.insert(MissionRules.id(AppleGame.id, .easy)) }
        if scores[seat] >= MissionRules.appleScore { ids.insert(MissionRules.id(AppleGame.id, .medium)) }
        let others = scores.indices.filter { $0 != seat }.map { scores[$0] }
        if allHard(rivals), !others.isEmpty, others.allSatisfy({ scores[seat] > $0 }) {
            ids.insert(MissionRules.id(AppleGame.id, .hard))
        }
        return ids
    }
}

/// 뱀주사위 미션 기록기. 굴림마다(온라인은 받은 view마다) 상태를 먹이면 사건을 굴림 단위로 훑어 이룬 미션 id를 돌려준다.
/// 기기 판은 이어 하기 저장에 함께 두고, 온라인 판은 굴림 0부터 끊김 없이 받았는지를 굴림 수로 가린다.
public struct SnakesMissionTracker: Codable, Equatable, Sendable {
    /// 지금까지 받은 굴림 수(`Snakes.State.rolls`).
    public private(set) var rolls = 0
    /// 굴림 0부터 하나도 빠뜨리지 않고 받았는가. 다시 연 판이나 못 메운 틈이 있으면 거짓이고 어려움을 주지 않는다.
    public private(set) var unbroken = true
    /// 직전 내 굴림이 더블이었는가.
    public private(set) var lastDouble = false
    /// 내가 내려가는 길을 탄 적이 있는가.
    public private(set) var descended = false

    public init() {}

    /// 사건을 읽지 못한 view처럼 굴림을 놓쳤다고 알릴 때 부른다.
    public mutating func breakChain() {
        unbroken = false
        lastDouble = false
    }

    /// 상태의 사건에서 아직 받지 않은 굴림을 훑는다. 같은 상태를 다시 먹이면 아무 일도 없다.
    /// 쉬움은 내가 오르는 길을 탄 굴림, 보통은 잇단 내 굴림 둘이 더블, 어려움은 내려가는 길 없이 100칸에 닿아 이긴 굴림이다.
    public mutating func feed(_ state: Snakes.State, seat: Int) -> Set<String> {
        let fresh = state.rolls - rolls
        guard fresh > 0 else { return [] }
        rolls = state.rolls
        // 사건을 굴림마다 끊는다. 굴림 앞의 사건(차례 열림 같은)은 버린다.
        var chunks: [[Snakes.Event]] = []
        for event in state.events {
            if case .rolled = event { chunks.append([event]) } else if !chunks.isEmpty { chunks[chunks.count - 1].append(event) }
        }
        if chunks.count < fresh { breakChain() }
        var ids: Set<String> = []
        for chunk in chunks.suffix(fresh) {
            guard case .rolled(let roller, let dice) = chunk[0], roller == seat else { continue }
            if dice.isDouble, lastDouble { ids.insert(MissionRules.id(Snakes.id, .medium)) }
            lastDouble = dice.isDouble
            for event in chunk {
                switch event {
                case .climbed(let who, _, _) where who == seat:
                    ids.insert(MissionRules.id(Snakes.id, .easy))
                case .descended(let who, _, _) where who == seat:
                    descended = true
                case .won(let who) where who == seat:
                    if unbroken, !descended, state.winner == seat, state.positions.indices.contains(seat),
                       state.positions[seat] == Snakes.goal {
                        ids.insert(MissionRules.id(Snakes.id, .hard))
                    }
                default:
                    break
                }
            }
        }
        return ids
    }
}
