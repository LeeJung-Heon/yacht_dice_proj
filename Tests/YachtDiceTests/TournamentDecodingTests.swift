import Foundation
import Testing
import GameCore
import YachtBot
@testable import YachtDice

/// 로컬 하네스에서 뽑은 실제 18c 응답(사람 셋·컴퓨터 하나의 4인 활쏘기, 대진 3,0,1,2). 서버가 모양을 바꾸면 여기서 먼저 깨진다.
@Suite("토너먼트 서버 응답 읽기") @MainActor
struct TournamentDecodingTests {
    static let host = UUID(uuidString: "5405b0a4-9366-4a0d-8662-00d767405594")!
    static let tournamentID = UUID(uuidString: "76941050-e2f8-4ce4-84c0-26d4acffdde2")!

    static let start = #"""
    {"kind":"tournament","tournament":{"id":"76941050-e2f8-4ce4-84c0-26d4acffdde2","pot":30000,"game":"archery","games":[{"how":null,"match":"9027ba1c-ca89-48fa-9e50-040c1209df47","winner":null,"players":[0,3]},{"how":null,"match":"1390ad59-0283-4f84-bec1-a67d7cf8e1be","winner":null,"players":[1,2]},{"how":null,"match":null,"winner":null,"players":[null,null]}],"money":{"state":"held","amount":null,"balanceAfter":null},"stage":"semifinals","stake":10000,"roomId":"24ab6d7a-f1d7-454f-8de4-e29a3aeaa05a","bracket":[3,0,1,2],"champion":null,"entrants":[{"bot":null,"uid":"5405b0a4-9366-4a0d-8662-00d767405594","name":"방장#9715","seat":0,"avatarStyle":4},{"bot":null,"uid":"02c99493-b963-40bc-955b-6726cd296310","name":"손님0#8712","seat":1,"avatarStyle":0},{"bot":null,"uid":"d2e77995-7687-4d80-8a36-ecf217fc4182","name":"손님1#7867","seat":2,"avatarStyle":2},{"bot":"normal","uid":null,"name":"컴퓨터 (보통)","seat":3,"avatarStyle":null}]}}
    """#

    static let botPairOpening = #"""
    {"id":"9027ba1c-ca89-48fa-9e50-040c1209df47","log":{"moves":[],"rulesVersion":1},"code":"882899","game":"archery","clock":{"end":null,"bots":[false,true],"seen":[null,null],"phase":"opening","actors":[0],"leftMs":8000,"misses":[0,0],"limitMs":8000,"present":[false,true],"started":false,"deadline":null,"awaySince":["2026-10-29T02:06:39.08869+00:00",null],"awayUsedMs":[0,0],"turnMissed":false},"seats":null,"stake":null,"status":"playing","throws":[],"totals":null,"opening":{"round":1,"thrown":[false,true]},"room_id":"24ab6d7a-f1d7-454f-8de4-e29a3aeaa05a","host_uid":"5405b0a4-9366-4a0d-8662-00d767405594","guest_bot":"normal","guest_uid":null,"host_name":"방장#9715","seat_uids":null,"turn_seat":null,"created_at":"2026-10-29T11:06:39.08869+09:00","end_reason":null,"guest_name":"컴퓨터 (보통)","seat_count":2,"updated_at":"2026-10-29T11:06:39.08869+09:00","event_count":0,"host_player":null,"winner_seat":null,"bracket_game":0,"guest_player":null,"tournament_id":"76941050-e2f8-4ce4-84c0-26d4acffdde2"}
    """#

    static let botPairBotTurn = #"""
    {"id":"9027ba1c-ca89-48fa-9e50-040c1209df47","log":{"moves":[],"opening":{"seed":330183149,"firstSeat":0},"rulesVersion":1},"code":"882899","game":"archery","clock":{"end":null,"bots":[false,true],"seen":["2026-10-29T02:06:39.199661+00:00",null],"phase":"play","actors":[1],"leftMs":null,"misses":[0,0],"limitMs":30000,"present":[true,true],"started":true,"deadline":"2026-10-29T02:07:09.199661+00:00","awaySince":[null,null],"awayUsedMs":[55,0],"turnMissed":false},"seats":null,"stake":null,"status":"playing","throws":[],"totals":null,"opening":{"last":{"hands":[0,2],"round":1},"seed":330183149,"round":1,"thrown":[true,true],"winner":0,"firstSeat":0},"room_id":"24ab6d7a-f1d7-454f-8de4-e29a3aeaa05a","host_uid":"5405b0a4-9366-4a0d-8662-00d767405594","guest_bot":"normal","guest_uid":null,"host_name":"방장#9715","seat_uids":null,"turn_seat":1,"created_at":"2026-10-29T11:06:39.08869+09:00","end_reason":null,"guest_name":"컴퓨터 (보통)","seat_count":2,"updated_at":"2026-10-29T11:06:39.199661+09:00","event_count":1,"host_player":null,"winner_seat":null,"bracket_game":0,"guest_player":null,"tournament_id":"76941050-e2f8-4ce4-84c0-26d4acffdde2"}
    """#

    static let finalState = #"""
    {"id":"76941050-e2f8-4ce4-84c0-26d4acffdde2","pot":30000,"game":"archery","games":[{"how":"played","match":"9027ba1c-ca89-48fa-9e50-040c1209df47","winner":0,"players":[0,3]},{"how":"played","match":"1390ad59-0283-4f84-bec1-a67d7cf8e1be","winner":1,"players":[1,2]},{"how":null,"match":"e361e2fe-bc92-4203-bf91-df0d712ffa33","winner":null,"players":[0,1]}],"money":{"state":"held","amount":null,"balanceAfter":null},"stage":"final","stake":10000,"roomId":"24ab6d7a-f1d7-454f-8de4-e29a3aeaa05a","bracket":[3,0,1,2],"champion":null,"entrants":[{"bot":null,"uid":"5405b0a4-9366-4a0d-8662-00d767405594","name":"방장#9715","seat":0,"avatarStyle":4},{"bot":null,"uid":"02c99493-b963-40bc-955b-6726cd296310","name":"손님0#8712","seat":1,"avatarStyle":0},{"bot":null,"uid":"d2e77995-7687-4d80-8a36-ecf217fc4182","name":"손님1#7867","seat":2,"avatarStyle":2},{"bot":"normal","uid":null,"name":"컴퓨터 (보통)","seat":3,"avatarStyle":null}]}
    """#

    static let finalMatch = #"""
    {"id":"e361e2fe-bc92-4203-bf91-df0d712ffa33","log":{"moves":[],"rulesVersion":1},"code":"082881","game":"archery","clock":{"end":null,"seen":[null,null],"phase":"opening","actors":[0,1],"leftMs":null,"misses":[0,0],"limitMs":8000,"present":[false,false],"started":false,"deadline":null,"awaySince":["2026-10-29T02:06:39.379391+00:00","2026-10-29T02:06:39.379391+00:00"],"awayUsedMs":[0,0],"turnMissed":false},"seats":null,"stake":null,"status":"playing","throws":[],"totals":null,"opening":{"round":1,"thrown":[false,false]},"room_id":"24ab6d7a-f1d7-454f-8de4-e29a3aeaa05a","host_uid":"5405b0a4-9366-4a0d-8662-00d767405594","guest_bot":null,"guest_uid":"02c99493-b963-40bc-955b-6726cd296310","host_name":"방장#9715","seat_uids":null,"turn_seat":null,"created_at":"2026-10-29T11:06:39.379391+09:00","end_reason":null,"guest_name":"손님0#8712","seat_count":2,"updated_at":"2026-10-29T11:06:39.379391+09:00","event_count":0,"host_player":null,"winner_seat":null,"bracket_game":2,"guest_player":null,"tournament_id":"76941050-e2f8-4ce4-84c0-26d4acffdde2"}
    """#

    static let finishedChampion = #"""
    {"id":"76941050-e2f8-4ce4-84c0-26d4acffdde2","pot":30000,"game":"archery","games":[{"how":"played","match":"9027ba1c-ca89-48fa-9e50-040c1209df47","winner":0,"players":[0,3]},{"how":"played","match":"1390ad59-0283-4f84-bec1-a67d7cf8e1be","winner":1,"players":[1,2]},{"how":"played","match":"e361e2fe-bc92-4203-bf91-df0d712ffa33","winner":0,"players":[0,1]}],"money":{"state":"settled","amount":20000,"balanceAfter":1020000},"stage":"finished","stake":10000,"roomId":"24ab6d7a-f1d7-454f-8de4-e29a3aeaa05a","bracket":[3,0,1,2],"champion":0,"entrants":[{"bot":null,"uid":"5405b0a4-9366-4a0d-8662-00d767405594","name":"방장#9715","seat":0,"avatarStyle":4},{"bot":null,"uid":"02c99493-b963-40bc-955b-6726cd296310","name":"손님0#8712","seat":1,"avatarStyle":0},{"bot":null,"uid":"d2e77995-7687-4d80-8a36-ecf217fc4182","name":"손님1#7867","seat":2,"avatarStyle":2},{"bot":"normal","uid":null,"name":"컴퓨터 (보통)","seat":3,"avatarStyle":null}]}
    """#

    static let finishedRunnerUp = #"""
    {"id":"76941050-e2f8-4ce4-84c0-26d4acffdde2","pot":30000,"game":"archery","games":[{"how":"played","match":"9027ba1c-ca89-48fa-9e50-040c1209df47","winner":0,"players":[0,3]},{"how":"played","match":"1390ad59-0283-4f84-bec1-a67d7cf8e1be","winner":1,"players":[1,2]},{"how":"played","match":"e361e2fe-bc92-4203-bf91-df0d712ffa33","winner":0,"players":[0,1]}],"money":{"state":"settled","amount":-10000,"balanceAfter":990000},"stage":"finished","stake":10000,"roomId":"24ab6d7a-f1d7-454f-8de4-e29a3aeaa05a","bracket":[3,0,1,2],"champion":0,"entrants":[{"bot":null,"uid":"5405b0a4-9366-4a0d-8662-00d767405594","name":"방장#9715","seat":0,"avatarStyle":4},{"bot":null,"uid":"02c99493-b963-40bc-955b-6726cd296310","name":"손님0#8712","seat":1,"avatarStyle":0},{"bot":null,"uid":"d2e77995-7687-4d80-8a36-ecf217fc4182","name":"손님1#7867","seat":2,"avatarStyle":2},{"bot":"normal","uid":null,"name":"컴퓨터 (보통)","seat":3,"avatarStyle":null}]}
    """#

    static let roomPlaying = #"""
    {"id":"24ab6d7a-f1d7-454f-8de4-e29a3aeaa05a","game":"archery","seats":[{"tag":9715,"uid":"5405b0a4-9366-4a0d-8662-00d767405594","seat":0,"wins":0,"games":0,"ready":false,"present":true,"botLevel":null,"nickname":"방장","avatarStyle":4},{"tag":8712,"uid":"02c99493-b963-40bc-955b-6726cd296310","seat":1,"wins":0,"games":0,"ready":true,"present":true,"botLevel":null,"nickname":"손님0","avatarStyle":0},{"tag":7867,"uid":"d2e77995-7687-4d80-8a36-ecf217fc4182","seat":2,"wins":0,"games":0,"ready":true,"present":true,"botLevel":null,"nickname":"손님1","avatarStyle":2},{"tag":null,"uid":null,"seat":3,"wins":0,"games":0,"ready":true,"present":true,"botLevel":"normal","nickname":null,"avatarStyle":null}],"stake":10000,"title":"토너먼트","locked":false,"status":"playing","hostUid":"5405b0a4-9366-4a0d-8662-00d767405594","capacity":4,"currentMatch":null,"currentTournament":"76941050-e2f8-4ce4-84c0-26d4acffdde2"}
    """#

    static let roomAfter = #"""
    {"id":"24ab6d7a-f1d7-454f-8de4-e29a3aeaa05a","game":"archery","seats":[{"tag":9715,"uid":"5405b0a4-9366-4a0d-8662-00d767405594","seat":0,"wins":1,"games":1,"ready":false,"present":true,"botLevel":null,"nickname":"방장","avatarStyle":4},{"tag":8712,"uid":"02c99493-b963-40bc-955b-6726cd296310","seat":1,"wins":0,"games":1,"ready":false,"present":true,"botLevel":null,"nickname":"손님0","avatarStyle":0},{"tag":7867,"uid":"d2e77995-7687-4d80-8a36-ecf217fc4182","seat":2,"wins":0,"games":1,"ready":false,"present":true,"botLevel":null,"nickname":"손님1","avatarStyle":2},{"tag":null,"uid":null,"seat":3,"wins":0,"games":0,"ready":true,"present":true,"botLevel":"normal","nickname":null,"avatarStyle":null}],"stake":10000,"title":"토너먼트","locked":false,"status":"waiting","hostUid":"5405b0a4-9366-4a0d-8662-00d767405594","capacity":4,"currentMatch":null,"currentTournament":null}
    """#

    private func decode<T: Decodable>(_ type: T.Type, _ text: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(text.utf8))
    }

    @Test func 토너먼트_시작_응답을_읽는다() throws {
        guard case .tournament(let state) = try decode(RoomStartResponse.self, Self.start) else {
            Issue.record("토너먼트 시작 응답으로 읽지 못했다"); return
        }
        #expect(state.id == Self.tournamentID && state.game == "archery" && state.stage == .semifinals)
        #expect(state.bracket == [3, 0, 1, 2])
        #expect(state.games.map(\.players) == [[0, 3], [1, 2], [nil, nil]])
        #expect(state.games[0].match == UUID(uuidString: "9027ba1c-ca89-48fa-9e50-040c1209df47"))
        #expect(state.games.allSatisfy { $0.winner == nil && $0.how == nil })
        #expect(state.money == .init(state: .held, amount: nil, balanceAfter: nil))
        #expect(state.pot == 30000 && state.stake == 10000 && state.champion == nil)
        #expect(state.entrants.map(\.seat) == [0, 1, 2, 3])
        #expect(state.entrants[3] == .init(seat: 3, uid: nil, name: "컴퓨터 (보통)", avatarStyle: nil, bot: "normal"))
        #expect(state.seat(of: Self.host) == 0 && state.seat(of: UUID()) == nil)
    }

    @Test func 컴퓨터_좌석_행은_손님이_컴퓨터다() throws {
        let row = try decode(MatchRow.self, Self.botPairOpening)
        #expect(row.guestBot == "normal" && row.guestUid == nil && row.bracketGame == 0 && row.tournamentId == Self.tournamentID)
        #expect(row.clock?.bots == [false, true] && row.clock?.dropped == nil && row.seatCount == 2)
        let participants = seatParticipants(localID: Self.host.uuidString, players: row.seats(localUid: Self.host))
        #expect(participants == [.human(name: "방장#9715"), .bot(.normal)])
        // 컴퓨터 차례의 행(첫 수 전 가위바위보를 마친 뒤)도 같은 좌석으로 읽는다.
        let turn = try decode(MatchRow.self, Self.botPairBotTurn)
        // 로그의 rulesVersion 1은 하네스가 보낸 첫 로그다. 운영에서는 방장 앱이 보낸 첫 로그가 대진 판마다 그대로 들어간다.
        #expect(turn.turnSeat == 1 && turn.opening?.decision == Opening(firstSeat: 0, seed: 330183149))
    }

    @Test func 서버만_쓰는_토너먼트_열은_인코드하지_않는다() throws {
        let row = try decode(MatchRow.self, Self.botPairOpening)
        let data = try JSONEncoder().encode(row)
        let keys = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any]).keys
        #expect(!keys.contains("guest_bot") && !keys.contains("tournament_id") && !keys.contains("bracket_game"))
    }

    @Test func 결승_상태와_결승_판을_읽는다() throws {
        let state = try decode(TournamentState.self, Self.finalState)
        let row = try decode(MatchRow.self, Self.finalMatch)
        #expect(state.stage == .final && state.games[2].players == [0, 1] && state.games[2].match == row.id)
        #expect(state.games[0] == .init(players: [0, 3], match: UUID(uuidString: "9027ba1c-ca89-48fa-9e50-040c1209df47"), winner: 0, how: .played))
        #expect(row.bracketGame == 2 && row.guestBot == nil && row.guestUid != nil && row.clock?.bots == nil)
    }

    @Test func 부전승_결승은_올라간_사람_하나만_있다() throws {
        // 서버 Ruling: 한 준결승만 둘 다 떨어지면 결승 players는 [승자, null]이다. 실제 결승 상태의 결승 칸만 그 모양으로 바꾼다.
        let text = Self.finalState
            .replacingOccurrences(of: #"{"how":null,"match":"e361e2fe-bc92-4203-bf91-df0d712ffa33","winner":null,"players":[0,1]}"#,
                                  with: #"{"how":"walkover","match":null,"winner":0,"players":[0,null]}"#)
        let state = try decode(TournamentState.self, text)
        #expect(state.games[2] == .init(players: [0, nil], match: nil, winner: 0, how: .walkover))
    }

    @Test func 끝난_토너먼트의_우승자와_돈을_읽는다() throws {
        let champion = try decode(TournamentState.self, Self.finishedChampion)
        #expect(champion.stage == .finished && champion.champion == 0 && champion.games[2].how == .played)
        #expect(champion.money == .init(state: .settled, amount: 20000, balanceAfter: 1020000))
        let runnerUp = try decode(TournamentState.self, Self.finishedRunnerUp)
        #expect(runnerUp.money == .init(state: .settled, amount: -10000, balanceAfter: 990000))
    }

    @Test func 돈_상태의_서버_낱말을_모두_읽는다() throws {
        for (word, state) in [("none", TournamentMoney.State.noStake), ("held", .held), ("pending", .pending),
                              ("settled", .settled), ("refunded", .refunded), ("disputed", .disputed)] {
            let money = try decode(TournamentMoney.self, #"{"state":"\#(word)","amount":null,"balanceAfter":null}"#)
            #expect(money.state == state)
        }
        for (word, stage) in [("semifinals", TournamentState.Stage.semifinals), ("final", .final), ("finished", .finished), ("void", .void)] {
            let state = try decode(TournamentState.self, Self.finalState.replacingOccurrences(of: #""stage":"final""#, with: #""stage":"\#(word)""#))
            #expect(state.stage == stage)
        }
    }

    @Test func 대기실_상태의_진행_중인_토너먼트를_읽는다() throws {
        let room = try decode(RoomState.self, Self.roomPlaying)
        #expect(room.currentTournament == Self.tournamentID && room.currentMatch == nil && room.isPlaying)
    }

    @Test func 예전_대기실_상태도_읽는다() throws {
        #expect(try decode(RoomState.self, Self.roomAfter).currentTournament == nil)
        // 18b 서버처럼 키가 아예 없어도 읽는다.
        let old = Self.roomAfter.replacingOccurrences(of: #","currentTournament":null"#, with: "")
        #expect(!old.contains("currentTournament"))
        #expect(try decode(RoomState.self, old).currentTournament == nil)
    }
}
