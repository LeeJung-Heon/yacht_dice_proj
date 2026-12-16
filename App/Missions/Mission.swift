import Foundation
import GameCore

/// 오늘의 미션 하나. id는 서버 `mission_catalog()`와 같은 `<게임>.<easy|medium|hard>`이고, 이름과 조건 문구는 앱이 가진다.
struct Mission: Identifiable, Equatable, Sendable {
    let id: String
    let game: GameID
    let tier: MissionTier
    /// 받는 돈(원). 쉬움 5,000원, 보통 2만 원, 어려움 5만 원이다.
    let reward: Int
    /// 목록과 달성 표시에 쓰는 이름.
    let title: String
    /// 목록 화면이 이름 아래에 보이는 조건 한 줄.
    let detail: String
    /// 져도 받는 미션인가(설계 표의 "져도 됨"). 거짓이면 그 판을 이겨야 한다.
    var allowsLoss: Bool { Self.lossAllowed.contains(id) }

    /// 알까기 보통은 라운드를 이겨야 하지만 경기는 져도 된다.
    private static let lossAllowed: Set<String> = [
        "yacht.easy", "yacht.medium", "yacht.hard", "cuppong.easy", "cuppong.medium", "alkkagi.easy", "alkkagi.medium",
        "archery.easy", "archery.medium", "archery.hard", "matgo.easy", "snakes.easy", "snakes.medium",
        "apple.easy", "apple.medium",
    ]

    /// 단계마다의 보상. 서버 `mission_catalog()`와 같은 값이다.
    static func reward(_ tier: MissionTier) -> Int {
        switch tier {
        case .easy: 5_000
        case .medium: 20_000
        case .hard: 50_000
        }
    }

    /// 미션 27개. 게임은 허브 순서, 단계는 쉬움·보통·어려움 순서다(서버 목록과 같은 순서). 사과 게임은 컴퓨터 대전의 표와 온라인 판이 근거가 된다.
    static let all: [Mission] = GameID.allCases.flatMap { game in
        MissionTier.allCases.map { tier in
            let text = text(game, tier)
            return Mission(id: MissionRules.id(game.rawValue, tier), game: game, tier: tier, reward: reward(tier),
                           title: text.title, detail: text.detail)
        }
    }

    static func find(_ id: String) -> Mission? { all.first { $0.id == id } }

    /// 설계 P22 7절 표의 이름과 조건.
    private static func text(_ game: GameID, _ tier: MissionTier) -> (title: String, detail: String) {
        switch (game, tier) {
        case (.yacht, .easy): ("스트레이트 기록하기", "S. 스트레이트 15점이나 L. 스트레이트 30점을 기록한다")
        case (.yacht, .medium): ("요트 만들기", "요트 칸에 50점을 기록한다")
        case (.yacht, .hard): ("200점 넘기기", "내 총점이 200점 이상이다")
        case (.omok, .easy): ("오목 이기기", "어느 상대에게든 이긴다")
        case (.omok, .medium): ("보통 컴퓨터 꺾기", "보통 이상에게 이긴다")
        case (.omok, .hard): ("어려움 컴퓨터 꺾기", "어려움 상대에게 이긴다")
        case (.cuppong, .easy): ("두 번 연속 넣기", "한 차례에 컵 둘을 잇달아 넣는다")
        case (.cuppong, .medium): ("네 번 연속 넣기", "한 차례에 컵 넷을 잇달아 넣는다")
        case (.cuppong, .hard): ("컵 6개 남기고 이기기", "보통 이상에게 내 컵 6개 이상을 남기고 이긴다")
        case (.alkkagi, .easy): ("한 번에 두 알", "한 번 튕겨 상대 돌 둘 이상을 떨어뜨린다")
        case (.alkkagi, .medium): ("돌 3개 남기고 라운드 승", "보통 이상에게 내 돌 3개 이상을 남기고 한 라운드를 이긴다")
        case (.alkkagi, .hard): ("2:0 완승", "어려움 상대에게 한 라운드도 내주지 않고 이긴다")
        case (.archery, .easy): ("10점 쏘기", "정규 아홉 발 가운데 10점을 한 번 쏜다")
        case (.archery, .medium): ("70점 넘기기", "정규 아홉 발 합계가 70점 이상이다")
        case (.archery, .hard): ("80점 넘기기", "정규 아홉 발 합계가 80점 이상이다")
        case (.matgo, .easy): ("피 10장 모으기", "판이 끝났을 때 내 피가 10장 이상이다")
        case (.matgo, .medium): ("고 부르고 이기기", "보통 이상에게 고를 한 번 이상 부르고 이긴다")
        case (.matgo, .hard): ("30점 넘겨 이기기", "보통 이상에게 최종 30점 이상으로 이긴다")
        case (.seotda, .easy): ("패 펴서 이기기", "공개에서 한 손을 이긴다")
        case (.seotda, .medium): ("땡으로 이기기", "땡이나 광땡을 쥐고 공개에서 한 손을 이긴다")
        case (.seotda, .hard): ("큰 판 따기", "한 손에서 앤티의 20배 이상을 딴다")
        case (.snakes, .easy): ("오르는 길 타기", "오르는 길을 한 번 탄다")
        case (.snakes, .medium): ("더블 두 번 연속", "더블을 두 번 잇달아 굴린다")
        case (.snakes, .hard): ("내려가는 길 없이 이기기", "내려가는 길을 한 번도 타지 않고 100칸에 닿아 이긴다")
        case (.apple, .easy): ("한 번에 사과 4개", "대전에서 한 번에 사과 4개 이상을 지운다")
        case (.apple, .medium): ("60점 넘기기", "대전에서 내 점수가 60점 이상이다")
        case (.apple, .hard): ("어려움 컴퓨터 꺾기", "어려움 상대에게 이긴다")
        }
    }
}

/// 방금 받은 미션 보상. 화면이 "미션 달성 +금액"을 띄우고 치운다.
struct MissionAward: Identifiable, Equatable, Sendable {
    /// 미션 id.
    let id: String
    /// 이번에 받은 돈(원).
    let reward: Int
    let at: Date

    var mission: Mission? { Mission.find(id) }
}

/// 미션을 이룬 판의 근거. 컴퓨터 대전은 그 판의 컴퓨터 표, 온라인 대전은 판이다(서버 `claim_mission`의 `p_ticket`·`p_match`).
enum MissionEvidence: Codable, Hashable, Sendable {
    case ticket(UUID)
    case match(UUID)

    var ticket: UUID? { if case .ticket(let id) = self { id } else { nil } }
    var match: UUID? { if case .match(let id) = self { id } else { nil } }
}
