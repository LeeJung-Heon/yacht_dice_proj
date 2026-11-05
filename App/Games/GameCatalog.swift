import Foundation

/// 허브에 보이는 게임 일곱. rawValue는 서버 `matches.game`과 같다.
enum GameID: String, CaseIterable, Sendable {
    case yacht, omok, cuppong, alkkagi, archery, matgo, seotda

    var title: String {
        switch self { case .yacht: "요트 다이스"; case .omok: "오목"; case .cuppong: "컵퐁"; case .alkkagi: "알까기"; case .archery: "활쏘기"; case .matgo: "맞고"; case .seotda: "섯다" }
    }
    var subtitle: String {
        switch self {
        case .yacht: "주사위 다섯, 12턴"
        case .omok: "다섯을 먼저 잇는다"
        case .cuppong: "컵을 먼저 비운다"
        case .alkkagi: "돌을 튕겨 밀어낸다"
        case .archery: "아홉 발로 겨루는 승부"
        case .matgo: "7점부터 고·스톱"
        case .seotda: "두 장으로 겨룬다"
        }
    }
    var icon: String {
        switch self { case .yacht: "dice"; case .omok: "circle.grid.3x3"; case .cuppong: "cup.and.saucer"; case .alkkagi: "circle.circle"; case .archery: "scope"; case .matgo: "rectangle.portrait.on.rectangle.portrait"; case .seotda: "rectangle.on.rectangle" }
    }
    var filledIcon: String {
        switch self {
        case .yacht: "dice.fill"
        case .omok: "circle.grid.3x3.fill"
        case .cuppong: "cup.and.saucer.fill"
        case .alkkagi: "circle.circle.fill"
        case .archery: "scope"
        case .matgo: "rectangle.portrait.on.rectangle.portrait.fill"
        case .seotda: "rectangle.fill.on.rectangle.fill"
        }
    }
    /// 일곱 게임 모두 만들어졌으므로 타일은 항상 눌린다.
    var isAvailable: Bool { true }
}
