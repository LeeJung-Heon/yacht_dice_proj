import Foundation
import GameCore

/// 섯다 판 화면이 그리는 값. 컴퓨터 대전은 엔진 상태에서, 온라인(20b)은 서버 공개 상태와 내 패에서 만들고,
/// 화면은 이 값만 보고 그리며 사람의 고르기는 `SeotdaTableAction`으로 돌려준다.
struct SeotdaTableModel: Equatable, Sendable {
    struct Seat: Equatable, Sendable, Identifiable {
        var seat: Int
        var name: String
        var avatarStyle: Int
        var isComputer: Bool
        /// 판 칩(이번 판에 낸 돈을 뺀 것).
        var chips: Int
        /// 이번 판에 낸 돈(앤티 포함).
        var bet: Int
        /// 받은 장수. 남의 패는 공개 전까지 장수만 안다.
        var cardCount: Int
        var isSeated: Bool
        var isAlive: Bool
        var isDealer: Bool
        var isTurn: Bool
        /// 마지막 공개에서 편 두 장. 공개하지 않은 사람(다이·혼자 남음)은 nil이다.
        var revealed: [HwatuCard]?
        var hand: SeotdaHand?
        /// 보유금(쓸 수 있는 돈 + 묶인 돈). 온라인 판의 사람 좌석에만 있고 컴퓨터 좌석과 컴퓨터 대전은 nil이다.
        /// 판 칩(`chips`)과 따로 보인다.
        var money: Int? = nil
        var id: Int { seat }
    }

    /// 다섯 베팅 단추. `amount`는 그 단추로 지금 더 낼 돈이다.
    struct Button: Equatable, Sendable, Identifiable {
        var move: Seotda.Move
        var amount: Int
        var isEnabled: Bool
        var id: String { move.rawValue }
    }

    /// 마지막 수에서 일어난 공개. 엔진은 공개 뒤 바로 다음 판을 시작하므로, 화면은 사건 재생 동안 이 값으로 공개를 보인다.
    struct Showdown: Equatable, Sendable {
        var hands: [Int: SeotdaHand]
        var outcome: SeotdaShowdown
        /// 이긴 사람이 가져간 판돈. 재경기면 가운데 남은 판돈이다.
        var pot: Int
    }

    /// 경기의 끝(컴퓨터 대전: 혼자 남으면 이김). 보상은 받은 금액이고 로그인하지 않았거나 지면 nil이다.
    struct Result: Equatable, Sendable {
        var won: Bool
        var reward: Int?
        /// 온라인만: 돌려받은 돈 − 묶은 돈.
        var net: Int? = nil
        /// 컴퓨터 보상을 받았을 때 오늘의 합과 하루 상한(0원이면 결과가 상한 안내를 보인다).
        var rewardLimit: RewardLimit? = nil
    }

    /// 온라인 판의 값. 컴퓨터 대전은 nil이다.
    struct Online: Equatable, Sendable {
        /// 판돈(앤티).
        var stake: Int
        /// 사람 좌석의 접속(컴퓨터 좌석은 없다).
        var present: [Int: Bool]
        /// 내가 묶은 돈(시작할 때의 판 칩).
        var held: Int
        /// 지금 나가면 이번 손의 베팅 상한까지 더 내는 돈(`cap − 이번 손에 낸 내 돈`). 이미 다이했거나 일어났으면 0이다.
        var leaveCost = 0
        /// 지금 나가면 돌려받을 판 칩(지금 판 칩 − 더 내는 돈).
        var leaveReturn = 0
        /// 나가기 확인 팝업에 적을 말. 더 낼 돈이 없으면 nil이다.
        var leaveText: String? {
            leaveCost > 0 ? "지금 나가면 이번 판 상한까지 🪙 \(Won.text(leaveCost))을 더 낸다" : nil
        }
    }

    var seats: [Seat]
    var mySeat: Int
    var myCards: [HwatuCard]
    var myHand: SeotdaHand?
    var pot: Int
    var ante: Int
    var round: Int
    var handNumber: Int
    var rematch: SeotdaRematchReason?
    var buttons: [Button]
    /// 마지막 수(또는 판 시작)가 낳은 엔진 사건. 화면은 이 순서대로 움직임과 소리를 낸다.
    var events: [Seotda.Event]
    var showdown: Showdown?
    var result: Result?
    var online: Online? = nil
    /// 마지막 `.reveal` 사건의 순서(그 판의 선부터 방향대로 공개하는 좌석).
    var revealOrder: [Int]? = nil
    /// 내 첫 패로 될 수 있는 족보(단계 순). 패가 없으면 비어 있다. 화면은 첫 패만 편 동안 이것을, 두 장을 편 뒤에는 `myHand`를 보인다.
    var firstOutcomes: [SeotdaOutcome] = []

    var isMyTurn: Bool { seats.indices.contains(mySeat) && seats[mySeat].isTurn }
}

/// 온라인 판의 좌석별 남은 시간. 차례 시계와 자리 비움 시계를 맞고와 같은 꼴로 읽는다.
struct SeotdaClockReading {
    let turn: (Int) -> OpeningSession.Countdown?
    let away: (Int) -> OpeningSession.Countdown?
}

enum SeotdaTableAction: Equatable, Sendable {
    case bet(Seotda.Move)
    case leave
}
