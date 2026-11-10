import Foundation
import GameCore

/// 맞고 판 화면이 그리는 값. 컴퓨터 대전은 엔진 상태에서, 온라인(19b)은 서버 공개 상태와 내 손패에서 만들고,
/// 화면은 이 값만 보고 그리며 사람의 선택은 `MatgoTableActions`로 돌려준다.
struct MatgoTableModel: Equatable, Sendable {
    /// 온라인 판에서만 필요한 나가기 금액과 상대 접속 상태, 점당이다.
    struct Online: Equatable, Sendable {
        var leavePenalty: Int
        var opponentPresent: Bool
        /// 점당 금액. 화면 머리의 글자는 `StakeRules.label(for: .matgo, stake:)`가 만든다.
        var pointValue = 0
    }
    /// 먹은 패를 광·열끗·띠·피 네 칸으로 나눈 것. 국진을 쌍피로 쓰면 피 칸에 들고 `gukjinAsPi`가 참이다.
    struct Captured: Equatable, Sendable {
        var gwang: [HwatuCard] = []
        var yeol: [HwatuCard] = []
        var tti: [HwatuCard] = []
        var pi: [HwatuCard] = []
        /// 피 칸 숫자 배지. 쌍피(국진 쌍피 포함)는 2장으로 센다.
        var piCount: Int = 0
        var gukjinAsPi = false
        /// 점수가 난 족보 표시(홍단·청단·초단·고도리). 묶음 위의 작은 표시로만 보인다.
        var sets: [MatgoSet] = []
    }

    struct Player: Equatable, Sendable {
        var name: String
        var avatarStyle: Int
        /// 지갑 잔액. 컴퓨터는 nil이다.
        var money: Int?
        var score: Int
        var goCount: Int
        var isTurn: Bool
        var captured: Captured
        /// 이길 때 곱할 배수 배지(흔들기·폭탄). 판 끝 배수는 `Result`에 있다.
        var shakes: Int
    }

    /// 바닥 한 자리. 같은 월은 한 자리에 겹쳐 쌓인다.
    struct FloorSlot: Equatable, Sendable, Identifiable {
        var month: Int
        var cards: [HwatuCard]
        /// 뻑으로 석 장이 묶여 있다.
        var isPpeok = false
        /// 지금 든 패나 고르기 대상과 짝이 맞아 강조한다.
        var isTarget = false
        var id: Int { month }
    }

    struct HandCard: Equatable, Sendable, Identifiable {
        var card: HwatuCard
        /// 바닥에 같은 월이 있어 강조한다(내 차례일 때만 참).
        var matchesFloor: Bool
        /// 이 패를 내면 흔들기를 물어야 한다(같은 월 석 장, 바닥에 그 월 없음).
        var canShake = false
        /// 이 패로 폭탄을 낼 수 있다(같은 월 석 장, 바닥에 그 월 한 장).
        var canBomb = false
        var id: String { card.id }
    }

    /// 엔진이 사람에게 묻는 것. 흔들기·폭탄은 패를 낼 때 화면이 `HandCard`의 표시로 직접 묻는다.
    enum Prompt: Equatable, Sendable {
        case none
        /// 바닥의 같은 월 두 장 중 하나를 고른다(낸 패나 뒤집은 패 `played`와 짝지을 것).
        case chooseFloor(played: HwatuCard, options: [HwatuCard])
        /// 국진을 먹었다. 열끗으로 둘지 쌍피로 둘지 고른다.
        case gukjin
        /// 처음 손패에 같은 월 넉 장이 있다. 바로 이길지(10점) 계속 칠지 고른다.
        case chongtong(month: Int)
        /// 7점 이상이 되었다. `stopPoints`는 지금 스톱할 때의 최종 점수(배수까지), `stopAmount`는 그때 받을 돈
        /// (컴퓨터 대전은 nil), `goCount`는 지금까지의 고 수.
        case goStop(score: Int, stopPoints: Int, stopAmount: Int?, goCount: Int)
    }

    /// 방금 일어난 사건. 짧은 배지와 움직임, VoiceOver 알림으로만 보인다.
    enum Event: Equatable, Sendable {
        /// 움직임: 손에서 낸 패(폭탄이면 석 장), 더미에서 뒤집은 패, 먹은 패로 옮긴 패. 일어난 순서대로 온다.
        case played(seat: Int, cards: [HwatuCard]), flipped(seat: Int, card: HwatuCard), captured(seat: Int, cards: [HwatuCard])
        case ppeok(seat: Int), jjok(seat: Int), ttadak(seat: Int), sseul(seat: Int)
        case stolePi(from: Int, card: HwatuCard)
        case shake(seat: Int, cards: [HwatuCard]), bomb(seat: Int)
        case go(seat: Int, count: Int)
        case nagari(multiplier: Int)
    }

    struct Result: Equatable, Sendable {
        enum Multiplier: String, Equatable, Sendable {
            case piBak, gwangBak, meongTta, shake, bomb, goBak, nagari, go
        }
        /// nil이면 나가리다(경기 안에서 다시 친다).
        var winner: Int?
        /// 곱하기 전 점수(먹은 패 점수 + 고 가산). 최종 점수는 `points × totalMultiplier`다.
        var points: Int
        /// 곱한 배수 배지와 그 배수(같은 종류가 두 번이면 두 개).
        var multipliers: [Multiplier]
        var totalMultiplier: Int
        /// 사람끼리 판에서 오간 돈(내 기준 +/-). 컴퓨터 대전은 보상 금액이나 nil.
        var money: Int?
        var isChongtong = false
        /// `.go` 배지의 배수(3고 2, 4고 4 …)와 `.nagari` 배지의 배수(2·4·8). 나머지 배지는 모두 2배다.
        var goFactor = 1
        var nagariFactor = 1
    }

    var mySeat: Int
    var opponent: Player
    var me: Player
    var opponentHandCount: Int
    /// 상대가 흔들어 보인 석 장. 판이 끝날 때까지 상대 자리 옆에 보인다.
    var opponentShown: [HwatuCard]
    var floor: [FloorSlot]
    var deckCount: Int
    var hand: [HandCard]
    var isMyTurn: Bool
    /// 폭탄 뒤 손에서 내지 않고 더미만 뒤집는 차례가 남은 수. 0보다 크면 손패 대신 "뒤집기"를 보인다.
    var drawOnlyTurns: Int
    var prompt: Prompt
    var events: [Event]
    /// 차례 남은 초(온라인). 컴퓨터 대전은 nil.
    var secondsLeft: Int?
    /// 쌓인 나가리 배수(1이면 표시하지 않는다).
    var nagariMultiplier: Int
    var result: Result?
    var online: Online? = nil
}

/// 좌석 번호로 온라인 차례와 자리 비움의 남은 시간을 읽는다.
struct MatgoClockReading {
    let turn: (Int) -> OpeningSession.Countdown?
    let away: (Int) -> OpeningSession.Countdown?
}

/// 족보 표시.
enum MatgoSet: String, Equatable, Sendable { case hongdan, cheongdan, chodan, godori }

/// 판 화면이 사람의 선택을 돌려주는 길. 컴퓨터 대전과 온라인이 같은 모양을 쓴다.
struct MatgoTableActions {
    var play: (_ card: HwatuCard, _ shake: Bool) -> Void
    var bomb: (_ month: Int) -> Void
    var drawOnly: () -> Void
    var chooseFloor: (_ card: HwatuCard) -> Void
    var gukjin: (_ asPi: Bool) -> Void
    var chongtong: (_ win: Bool) -> Void
    var go: () -> Void
    var stop: () -> Void
    var leave: () -> Void

    static var none: MatgoTableActions {
        MatgoTableActions(play: { _, _ in }, bomb: { _ in }, drawOnly: {}, chooseFloor: { _ in },
                          gukjin: { _ in }, chongtong: { _ in }, go: {}, stop: {}, leave: {})
    }
}
