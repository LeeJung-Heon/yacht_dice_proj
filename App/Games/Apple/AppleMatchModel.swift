import Foundation
import Observation
import GameCore

/// 사과 게임 화면(`AppleScreen`)이 읽는 한 판. 기기 안 판(`AppleLocalMatch`)과 온라인 판(`AppleOnlineMatch`)이 따른다.
@MainActor
protocol AppleMatchModel: AnyObject, Observable {
    /// 내 판. 온라인은 서버 확인 전에 먼저 지운 판이다.
    var board: AppleGame.State { get }
    /// 제한 시간(초).
    var seconds: TimeInterval { get }
    /// 남은 초. 시작 전에는 제한 시간 그대로이고, 끝나면 끝난 때로 멈춘다. 화면은 `TimelineView` 안에서 읽는다.
    var remaining: TimeInterval { get }
    /// 시작까지 남은 초(온라인 카운트다운). 기기 안 판, 시작한 판, 서버 시각을 동기화하기 전은 nil이다. `TimelineView` 안에서 읽는다.
    var startsIn: TimeInterval? { get }
    /// 나를 뺀 좌석의 이름·점수·나감·접속.
    var rivals: [AppleRival] { get }
    var stage: AppleStage { get }
    /// 내 수. 받을 수 있고 성립할 때만 내 판에 적용하고, 적용했는지 돌려준다.
    @discardableResult func play(_ rect: AppleGame.Rect) -> Bool
}

/// 나를 뺀 좌석 하나.
struct AppleRival: Identifiable, Equatable, Sendable {
    let seat: Int
    let name: String
    var score: Int
    /// 판에서 나갔다(3–4인 판).
    var left: Bool
    /// 접속해 있다. 컴퓨터는 늘 참이다.
    var present: Bool

    var id: Int { seat }
}

enum AppleStage: Equatable, Sendable {
    /// 기기 안 판의 시작 전. 판은 보이지만 시간이 흐르지 않고 입력을 받지 않는다.
    case ready
    /// 서버 시각을 동기화하기 전이거나 앱 복귀 직후·나가는 중이라 입력을 잠갔다.
    case connecting
    /// 시작 전 카운트다운. 판을 가린다.
    case countdown
    case playing
    /// 내 판이 막혀 신고했거나 끝 시각이 지나 서버가 끝내기를 기다린다. 남은 시간과 상대 점수는 계속 움직인다.
    case waiting
    case finished(AppleResult)
}

/// 끝난 판. 점수와 순위는 서버 스냅샷만 쓴다.
struct AppleResult: Equatable, Sendable {
    enum Reason: Equatable, Sendable {
        /// 제한 시간이 다 됐다.
        case timeUp
        /// 남은 사람이 모두 더 지울 수 없다.
        case noMoves
        /// 3–4인 판에서 다른 사람이 모두 나가 나 혼자 남았다.
        case lastStanding
        /// 2인 판에서 상대가 나갔다.
        case opponentLeft
        /// 내가 시작 뒤에 나갔다(판돈을 잃는다).
        case iLeft
        /// 시작 전에 누가 나가 판이 무효다(모두 돌려받는다).
        case void
    }

    let reason: Reason
    /// 순위·좌석 순. 무효이거나 내가 나간 뒤 아직 진행 중인 판은 순위가 nil이다.
    let standings: [GroupStanding]
    /// 온라인 판의 내 돈. 지갑이 정산을 읽기 전이면 nil이다.
    let money: MatchMoney?
    let isOnline: Bool

    /// 결과 행. 내가 먼저 나가 순위가 정해지지 않은 판은 다른 사람의 돈을 비운다.
    var presentation: GroupResultPresentation {
        var presentation = GroupResultPresentation.standings(standings, money: money, isOnline: isOnline)
        if reason == .iLeft, standings.contains(where: { $0.rank == nil }) {
            presentation.rows = presentation.rows.map { row in
                row.isMe ? row : GroupResultRow(id: row.id, name: row.name, avatarStyle: row.avatarStyle, isBot: row.isBot,
                                                isMe: row.isMe, score: row.score, rank: row.rank, dropped: row.dropped, money: nil)
            }
        }
        return presentation
    }
}

extension AppleLocalMatch: AppleMatchModel {
    var board: AppleGame.State { boards[0] }
    var startsIn: TimeInterval? { nil }

    var rivals: [AppleRival] {
        levels.indices.dropFirst().map { AppleRival(seat: $0, name: names[$0], score: boards[$0].score, left: false, present: true) }
    }

    var stage: AppleStage {
        switch phase {
        case .ready: .ready
        case .playing: .playing
        case .finished(let ending):
            .finished(AppleResult(reason: ending == .timeUp ? .timeUp : .noMoves, standings: standings, money: nil, isOnline: false))
        }
    }
}
