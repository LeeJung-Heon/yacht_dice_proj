import Foundation

/// 허브에 보이는 게임 아홉. rawValue는 서버 `matches.game`과 같다. 사과 게임(rawValue는 `AppleGame.id`)은 기기 안에서만 하므로
/// 서버에 없고, 서버로 게임 id를 보내는 곳은 `isOnline`인 게임만 다룬다.
enum GameID: String, CaseIterable, Sendable {
    case yacht, omok, cuppong, alkkagi, archery, matgo, seotda, snakes, apple

    var title: String {
        switch self { case .yacht: "요트 다이스"; case .omok: "오목"; case .cuppong: "컵퐁"; case .alkkagi: "알까기"; case .archery: "활쏘기"; case .matgo: "맞고"; case .seotda: "섯다"; case .snakes: "뱀주사위"; case .apple: "사과 게임" }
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
        case .snakes: "100칸에 먼저 닿는다"
        case .apple: "합이 10이 되게 묶어 지운다"
        }
    }
    var icon: String {
        switch self { case .yacht: "dice"; case .omok: "circle.grid.3x3"; case .cuppong: "cup.and.saucer"; case .alkkagi: "circle.circle"; case .archery: "scope"; case .matgo: "rectangle.portrait.on.rectangle.portrait"; case .seotda: "rectangle.on.rectangle"; case .snakes: "stairs"; case .apple: "10.circle" }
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
        case .snakes: "stairs"
        // 시스템 심벌만 받는 곳에 쓴다. 허브에서는 사과에 10을 새긴 배지를 그린다.
        case .apple: "10.circle.fill"
        }
    }
    /// 아홉 게임 모두 만들어졌으므로 타일은 항상 눌린다.
    var isAvailable: Bool { true }

    /// 서버에 있는 게임인가. 거짓인 게임(사과 게임)은 온라인 대전·방·토너먼트·판돈·전적에 나오지 않는다(미션은 컴퓨터 대전으로 이룬다).
    var isOnline: Bool { self != .apple }

    /// 서버에 있는 게임들. 서버와 맞물린 목록은 `allCases` 대신 이것을 쓴다.
    static var online: [GameID] { allCases.filter(\.isOnline) }
}
