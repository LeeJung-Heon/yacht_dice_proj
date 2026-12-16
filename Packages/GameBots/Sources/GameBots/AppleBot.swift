import GameCore

/// 사과 게임 컴퓨터. 세기는 수 사이 간격과 수 선택으로 가른다. 쉬움은 사과가 가장 많은 수를 먼저 잡아 판이 일찍 막히고,
/// 보통은 아무 수나 두며, 어려움은 사과가 가장 적은 수부터 지워 판을 오래 살린다(같은 조건의 수가 여럿이면 무작위).
public enum AppleBot {
    enum Pick { case most, any, fewest }

    /// 세기별 조율 값. 사람이 휴대폰에서 내는 점수를 아직 몰라 잠정값이다. 판 크기나 제한 시간이 바뀌면 이 표만 고친다.
    struct Tuning {
        /// 수 사이 간격(밀리초). 첫 수도 판이 열린 뒤 이만큼 기다린다.
        let think: ClosedRange<Int>
        let pick: Pick
        /// 이 간격을 맞춘 기준: `AppleGame` 기본 판·기본 제한 시간에서 노리는 평균 점수(테스트가 확인한다).
        let target: Int
    }

    static func tuning(_ level: BotLevel) -> Tuning {
        switch level {
        case .easy: Tuning(think: 5_800...8_200, pick: .most, target: 50)
        case .normal: Tuning(think: 3_100...4_400, pick: .any, target: 75)
        case .hard: Tuning(think: 2_000...2_900, pick: .fewest, target: 100)
        }
    }

    /// 다음에 지울 사각형. 둘 수 있는 수가 없으면 nil.
    public static func move(for state: AppleGame.State, level: BotLevel,
                            using random: inout some RandomNumberGenerator) -> AppleGame.Rect? {
        let moves = AppleGame.validMoves(in: state)
        let pick = tuning(level).pick
        guard pick != .any else { return moves.randomElement(using: &random) }
        let counts = moves.map { AppleGame.apples(in: $0, of: state).count }
        guard let best = pick == .most ? counts.max() : counts.min() else { return nil }
        return moves.indices.filter { counts[$0] == best }.randomElement(using: &random).map { moves[$0] }
    }

    /// 다음 수를 두기까지 걸리는 시간(밀리초).
    public static func thinkMillis(level: BotLevel, using random: inout some RandomNumberGenerator) -> Int {
        Int.random(in: tuning(level).think, using: &random)
    }
}
