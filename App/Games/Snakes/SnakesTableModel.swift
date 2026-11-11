import Foundation
import GameCore

/// 뱀주사위 말의 네 모양. 좌석 순으로 원·네모·세모·마름모다.
enum SnakesToken: String, CaseIterable, Sendable { case circle, square, triangle, diamond }

/// 판 화면이 그리는 한 순간. 엔진 상태에서 `SnakesSession.model`이 만들고, 화면은 `events`를 차례로 재생한 뒤 `seats`의 칸에 놓는다.
struct SnakesTableModel: Equatable, Sendable {
    struct Seat: Equatable, Sendable, Identifiable {
        var seat: Int
        var name: String
        var token: SnakesToken
        var isComputer: Bool
        var cell: Int
        var isTurn: Bool
        /// 판에서 나간 좌석(말이 빠지고 차례를 받지 않는다).
        var left: Bool = false
        /// 보유금(쓸 수 있는 돈 + 묶인 돈). 온라인 판의 사람 좌석에만 있고 컴퓨터 좌석과 컴퓨터 대전은 nil이다.
        var money: Int? = nil
        var id: Int { seat }
    }

    /// 결과의 한 줄. 같은 칸이면 같은 등수다.
    struct Place: Equatable, Sendable {
        var seat: Int
        var rank: Int
        var cell: Int
    }

    struct Result: Equatable, Sendable {
        var won: Bool
        /// 받은 컴퓨터 보상(받지 못했으면 nil).
        var reward: Int?
        var ranking: [Place]
        /// 온라인만: 받은 돈 − 판돈.
        var net: Int? = nil
        /// 컴퓨터 보상을 받았을 때 오늘의 합과 하루 상한(0원이면 결과가 상한 안내를 보인다).
        var rewardLimit: RewardLimit? = nil
    }

    /// 온라인 판의 값. 컴퓨터 대전은 nil이다.
    struct Online: Equatable, Sendable {
        /// 판돈.
        var stake: Int
        /// 사람 좌석의 접속(컴퓨터 좌석은 없다).
        var present: [Int: Bool]
        /// 판이 끝났거나 내가 나갔다(정산을 기다리는 동안에도 참). 뒤로 단추는 판돈 확인 없이 대기실로 간다.
        var isFinished = false
    }

    var map: Snakes.MapID
    var seats: [Seat]
    var mySeat: Int
    /// 선부터 방향대로 모든 좌석.
    var order: [Int]
    /// 마지막 굴림의 눈.
    var dice: Snakes.Dice?
    var canRoll: Bool
    /// 첫 굴림 전 맵 규칙 팝업.
    var showsIntro: Bool
    /// 물놀이장이면 파도까지 남은 바퀴.
    var wavesIn: Int?
    /// 지금 바퀴(마친 바퀴 + 1).
    var round: Int
    var events: [Snakes.Event]
    var result: Result?
    var online: Online? = nil
    /// 재생 번호(엔진의 굴림 수). 같은 결과가 연달아 나와도(97칸에서 (3,3)을 두 번) 모형이 달라 화면이 새 굴림으로 재생한다.
    var presentationID: Int = 0
}

/// 온라인 판의 시계: 좌석마다 차례 마감과 자리 비움 몫.
struct SnakesClockReading {
    let turn: (Int) -> OpeningSession.Countdown?
    let away: (Int) -> OpeningSession.Countdown?
}

enum SnakesTableAction: Equatable, Sendable { case roll, dismissIntro, leave }

enum SnakesMapChoice: Hashable, Sendable {
    case map(Snakes.MapID), random

    /// 서버(`rooms.snakes_map`)의 이름: 맵 rawValue나 `random`.
    init?(wire: String) {
        if wire == "random" { self = .random } else if let id = Snakes.MapID(rawValue: wire) { self = .map(id) } else { return nil }
    }

    var wire: String {
        switch self {
        case .map(let id): id.rawValue
        case .random: "random"
        }
    }
}
