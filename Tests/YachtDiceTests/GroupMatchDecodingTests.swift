import Foundation
import Testing
@testable import YachtDice

/// 3–4좌석 판 행·시계·가위바위보 상태를 읽는다. JSON 모양은 `20261103_group_matches.sql`의 `start_room`·`group_rps_settle`이 만드는 그대로다.
@Suite("여럿이 두는 판 읽기") @MainActor
struct GroupMatchDecodingTests {
    static let u0 = "00000000-0000-4000-8000-0000000000a0", u1 = "00000000-0000-4000-8000-0000000000a1"
    static let u2 = "00000000-0000-4000-8000-0000000000a2"

    static func row(clock: String, opening: String, seats: String, status: String = "playing", endReason: String = "null",
                    winner: String = "null") -> String {
        #"""
        {"id":"30000000-0000-4000-8000-000000000001","code":"123456","host_uid":"\#(u0)","guest_uid":null,
         "host_name":"나#0001","guest_name":null,"log":{"formatVersion":1,"rulesVersion":2,"playerCount":4,"events":[]},
         "event_count":0,"status":"\#(status)","totals":null,"throws":[],"turn_seat":null,"game":"yacht",
         "host_player":null,"guest_player":null,"winner_seat":\#(winner),"opening":\#(opening),"clock":\#(clock),
         "end_reason":\#(endReason),"updated_at":"2026-10-29T00:00:00.000000+00:00","stake":10000,
         "room_id":"10000000-0000-4000-8000-000000000001","seat_count":4,
         "seat_uids":["\#(u0)","\#(u1)","\#(u2)",null],"seats":\#(seats)}
        """#
    }

    static let seats = #"""
    [{"seat":0,"uid":"\#(u0)","name":"나#0001","avatarStyle":1,"bot":null,"dropped":false,"rank":null},
     {"seat":1,"uid":"\#(u1)","name":"주사위#0042","avatarStyle":2,"bot":null,"dropped":false,"rank":null},
     {"seat":2,"uid":"\#(u2)","name":"상대#0007","avatarStyle":null,"bot":null,"dropped":false,"rank":null},
     {"seat":3,"uid":null,"name":"컴퓨터 (보통)","avatarStyle":null,"bot":"normal","dropped":false,"rank":null}]
    """#

    static let openingClock = #"""
    {"end":null,"seen":[null,null,null,null],"bots":[false,false,false,true],"phase":"opening","actors":[0,1,2],"leftMs":null,
     "misses":[0,0,0,0],"limitMs":8000,"present":[false,false,false,true],"started":false,"deadline":null,
     "awaySince":[null,null,null,null],"awayUsedMs":[0,0,0,0],"turnMissed":false,"dropped":[false,false,false,false]}
    """#

    private func decode(_ text: String) throws -> MatchRow { try JSONDecoder().decode(MatchRow.self, from: Data(text.utf8)) }

    @Test func 네_좌석_행과_시계를_읽는다() throws {
        let opening = #"{"round":2,"active":[0,1,2,3],"thrown":[true,false,false,true],"lastHands":[0,1,2,0],"redo":"allThree"}"#
        let row = try decode(Self.row(clock: Self.openingClock, opening: opening, seats: Self.seats))
        #expect(row.seatCount == 4)
        #expect(row.seatUids == [UUID(uuidString: Self.u0), UUID(uuidString: Self.u1), UUID(uuidString: Self.u2), nil])
        #expect(row.groupSeats.map(\.name) == ["나#0001", "주사위#0042", "상대#0007", "컴퓨터 (보통)"])
        #expect(row.groupSeats[3].bot == "normal" && row.groupSeats[3].uid == nil)
        let clock = try #require(row.clock)
        #expect(clock.misses.count == 4 && clock.actors == [0, 1, 2] && clock.dropped == [false, false, false, false])
        #expect(clock.bots == [false, false, false, true])
        let status = try #require(row.opening)
        #expect(status.active == [0, 1, 2, 3] && status.thrown == [true, false, false, true])
        #expect(status.lastHands == [0, 1, 2, 0] && status.redo == "allThree" && status.chooser == nil)
    }

    @Test func 빠진_좌석과_순위와_끝을_읽는다() throws {
        let clock = Self.openingClock.replacingOccurrences(of: #""phase":"opening""#, with: #""phase":"play""#)
            .replacingOccurrences(of: #""end":null"#, with: #""end":{"reason":"last","winner":0}"#)
            .replacingOccurrences(of: #""dropped":[false,false,false,false]"#, with: #""dropped":[false,true,true,false]"#)
        let seats = Self.seats.replacingOccurrences(of: #""name":"주사위#0042","avatarStyle":2,"bot":null,"dropped":false,"rank":null"#,
                                                    with: #""name":"주사위#0042","avatarStyle":2,"bot":null,"dropped":true,"rank":4"#)
        let opening = #"{"round":1,"active":[0,1,2,3],"thrown":[true,true,true,true],"chooser":0,"firstSeat":0,"seed":7,"direction":-1}"#
        let row = try decode(Self.row(clock: clock, opening: opening, seats: seats, status: "finished", endReason: #""last""#, winner: "0"))
        #expect(row.groupSeats[1].dropped && row.groupSeats[1].rank == 4)
        #expect(row.clock?.dropped == [false, true, true, false])
        #expect(row.clock?.end == .init(reason: .last, winner: 0))
        #expect(row.endReason == "last" && row.winnerSeat == 0)
        #expect(row.opening?.decision?.firstSeat == 0 && row.opening?.direction == -1)
    }

    @Test func 두_좌석_행은_예전과_같이_읽는다() throws {
        let response = try JSONDecoder().decode(RoomStartResponse.self, from: Data(RoomStoreTests.startJSON.utf8))
        guard case .match(let row) = response else { Issue.record("판이 아니다"); return }
        #expect(row.seatCount == 2 && row.seatUids.isEmpty && row.groupSeats.isEmpty)
        #expect(row.clock?.dropped == nil && row.clock?.misses.count == 2)
        #expect(row.seats(localUid: row.hostUid).count == 2)
    }

    @Test func 좌석별_빠짐_이유를_읽고_보존한다() throws {
        let source = Self.openingClock.replacingOccurrences(of: #""end":null"#,
            with: #""end":null,"dropReasons":[null,"timeout","away","deleted"]"#)
        let clock = try JSONDecoder().decode(MatchClock.self, from: Data(source.utf8))
        #expect(clock.dropReasons == [nil, "timeout", "away", "deleted"])
        let restored = try JSONDecoder().decode(MatchClock.self, from: JSONEncoder().encode(clock))
        #expect(restored.dropReasons == [nil, "timeout", "away", "deleted"])
        let broken = source.replacingOccurrences(of: #"[null,"timeout","away","deleted"]"#, with: #"[null,"timeout"]"#)
        #expect(throws: (any Error).self) { try JSONDecoder().decode(MatchClock.self, from: Data(broken.utf8)) }
    }

    @Test func 시계의_칸_수가_좌석과_다르면_거절한다() throws {
        let broken = Self.openingClock.replacingOccurrences(of: #""misses":[0,0,0,0]"#, with: #""misses":[0,0,0]"#)
        #expect(throws: (any Error).self) { try JSONDecoder().decode(MatchClock.self, from: Data(broken.utf8)) }
        let fiveSeats = Self.openingClock.replacingOccurrences(of: #""actors":[0,1,2]"#, with: #""actors":[0,4]"#)
        #expect(throws: (any Error).self) { try JSONDecoder().decode(MatchClock.self, from: Data(fiveSeats.utf8)) }
    }

    @Test func 여럿_가위바위보_상태를_채널이_받는다() {
        var four = OpeningStatus(round: 1, thrown: [false, false, false, false])
        four.active = [0, 1, 2, 3]
        #expect(OpeningStatusChannel.accepts(four, after: nil))
        #expect(OpeningStatusChannel.accepts(.initial, after: nil))
        #expect(!OpeningStatusChannel.accepts(OpeningStatus(round: 1, thrown: [false, false, false, false, false]), after: nil))
        var older = four; older.round = 0
        #expect(!OpeningStatusChannel.accepts(older, after: nil))
    }

    @Test func N좌석_판의_네_사람이_자기_자리를_찾는다() throws {
        let row = try decode(Self.row(clock: Self.openingClock, opening: #"{"round":1,"active":[0,1,2,3],"thrown":[false,false,false,false]}"#,
                                      seats: Self.seats))
        #expect(row.seat(of: UUID(uuidString: Self.u2)!) == 2)
        #expect(row.seat(of: UUID()) == nil)
        let players = row.seats(localUid: UUID(uuidString: Self.u1)!)
        #expect(players.count == 4 && players[3].id == nil && players[3].name == "컴퓨터 (보통)")
    }
}
