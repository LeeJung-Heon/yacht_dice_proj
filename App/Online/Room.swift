import Foundation
import GameCore
import YachtBot

/// 게임마다 고를 수 있는 방 인원과 4인 토너먼트 여부다.
enum RoomCapacity {
    /// 4인 토너먼트(18c)를 고를 수 있는가. 18c 서버와 함께 켰다.
    static let tournamentsEnabled = true

    static func options(for game: GameID) -> [Int] {
        switch game {
        case .yacht: [2, 3, 4]
        case .archery, .omok, .alkkagi: tournamentsEnabled ? [2, 4] : [2]
        case .cuppong: [2]
        // 맞고 방은 19b에서 연다. 늘 2인이다.
        case .matgo: [2]
        // 섯다 방은 20b에서 연다. 2–4인이다.
        case .seotda: [2, 3, 4]
        // 뱀주사위 방은 21b에서 연다. 2–4인이다.
        case .snakes: [2, 3, 4]
        // 사과 게임 방은 2–4인이다(컴퓨터 좌석과 토너먼트는 없다).
        case .apple: [2, 3, 4]
        }
    }

    static func isTournament(game: GameID, capacity: Int) -> Bool {
        capacity == 4 && [.archery, .omok, .alkkagi].contains(game)
    }
}

/// 로비 상자 하나(`lobby_rooms`).
struct LobbyRoom: Decodable, Identifiable, Equatable, Sendable {
    enum Tone: Equatable { case open, locked, full }
    let id: UUID
    let title: String
    let capacity: Int
    let seated: Int
    let stake: Int
    let locked: Bool
    let status: String
    /// 뱀주사위 방의 맵(`gym`…·`random`). 다른 게임과 21b 전 서버는 싣지 않는다.
    var snakesMap: String? = nil
    var archeryVenue: String? = nil

    var isFull: Bool { seated >= capacity || status == "playing" }
    /// 테두리 색: 꽉 찼거나 시작된 방, 비밀번호 방, 바로 들어갈 수 있는 방.
    var tone: Tone { isFull ? .full : locked ? .locked : .open }
}

/// 대기실 좌석 하나. 사람이면 `uid`, 컴퓨터면 `botLevel`이 있다.
struct RoomSeat: Decodable, Equatable, Sendable {
    let seat: Int
    let uid: UUID?
    let nickname: String?
    let tag: Int?
    let avatarStyle: Int?
    let botLevel: String?
    let ready: Bool
    let present: Bool
    let wins: Int
    let games: Int

    var isBot: Bool { uid == nil }
    var displayName: String { displayName(for: nil) }
    /// 뱀주사위의 컴퓨터는 단계가 없어 "컴퓨터"로만 보인다.
    func displayName(for game: GameID?) -> String {
        if let level = botLevel {
            return game == .snakes ? "컴퓨터" : "컴퓨터 (\(BotDifficulty(rawValue: level)?.displayName ?? level))"
        }
        return "\(nickname ?? "플레이어")#\(String(format: "%04d", tag ?? 0))"
    }
    var winRateText: String { YachtDice.winRateText(wins: wins, games: games) }
}

/// 서버 `room_state`.
struct RoomState: Decodable, Equatable, Sendable {
    let id: UUID
    let game: String
    let title: String
    let capacity: Int
    let stake: Int
    let locked: Bool
    let status: String
    let hostUid: UUID
    let currentMatch: UUID?
    let seats: [RoomSeat]
    /// 진행 중인 4인 토너먼트. 18c 전 서버는 이 키를 싣지 않는다.
    var currentTournament: UUID? = nil
    /// 뱀주사위 방의 맵(`gym`…·`random`).
    var snakesMap: String? = nil
    var archeryVenue: String? = nil

    var isPlaying: Bool { status == "playing" }
    func seat(of uid: UUID?) -> RoomSeat? { seats.first { $0.uid == uid && uid != nil } }
    /// 방장 말고 모두 준비·접속 중이고 자리가 다 찼는가. 방장의 시작 단추가 켜지는 조건이다.
    var canStart: Bool {
        seats.count == capacity && seats.allSatisfy { $0.uid == hostUid || ($0.ready && $0.present) }
    }
}

/// 받은 초대(`my_invites`).
struct RoomInvite: Decodable, Identifiable, Equatable, Sendable {
    let id: UUID
    let roomId: UUID
    let fromName: String
    let title: String
    let game: String
    let seated: Int
    let capacity: Int
    let stake: Int
    /// 뱀주사위 방의 맵.
    var snakesMap: String? = nil
    var archeryVenue: String? = nil
}

/// 초대 검색 결과(`search_accounts`).
struct AccountHit: Decodable, Identifiable, Equatable, Sendable {
    let uid: UUID
    let nickname: String
    let tag: Int
    let avatarStyle: Int
    let wins: Int
    let games: Int
    var id: UUID { uid }
    var displayName: String { "\(nickname)#\(String(format: "%04d", tag))" }
}

/// 서버 `start_room`의 응답. 사람끼리면 열린 판, 컴퓨터가 앉았으면 방장 기기의 로컬 컴퓨터 판, 4인 활쏘기·오목·알까기면 토너먼트다.
enum RoomStartResponse: Decodable, Equatable, Sendable {
    case match(MatchRow)
    /// 서버가 대진을 뽑아 두 준결승을 연 토너먼트(`kind` "tournament").
    case tournament(TournamentState)
    case bot(level: String, archeryVenue: String? = nil)
    /// 3–4인 방에 사람이 하나뿐이면 컴퓨터 여럿과의 로컬 판이다(좌석 순서의 컴퓨터 단계).
    case bots(levels: [String])
    /// 뱀주사위 방에 사람이 하나뿐이면 서버가 정한 맵(무작위면 서버가 뽑았다)과 컴퓨터 수로 여는 기기 판이다.
    case snakesBots(computers: Int, map: Snakes.MapID)

    private enum Keys: String, CodingKey { case kind, match, level, bots, tournament, map, archeryVenue }
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let kind = try c.decode(String.self, forKey: .kind)
        if kind == "tournament" {
            self = .tournament(try c.decode(TournamentState.self, forKey: .tournament))
        } else if kind == "bot" {
            if let map = try c.decodeIfPresent(String.self, forKey: .map).flatMap(Snakes.MapID.init(rawValue:)) {
                self = .snakesBots(computers: try c.decodeIfPresent([String].self, forKey: .bots)?.count ?? 1, map: map)
            } else if let levels = try c.decodeIfPresent([String].self, forKey: .bots) {
                self = .bots(levels: levels)
            } else {
                self = .bot(level: try c.decode(String.self, forKey: .level), archeryVenue: try c.decodeIfPresent(String.self, forKey: .archeryVenue))
            }
        } else {
            self = .match(try c.decode(MatchRow.self, forKey: .match))
        }
    }
}

struct LobbyFilters: Equatable, Sendable {
    var openSeat = true
    var noPassword = false
    var affordable = false
}

/// 그 게임의 총 승률과 판 수. 아직 둔 판이 없으면 "첫 판"이다.
func winRateText(wins: Int, games: Int) -> String {
    games == 0 ? "첫 판" : "승률 \(Int((Double(wins) / Double(games) * 100).rounded()))% · \(games)판"
}
