import Testing
import Foundation
import Supabase
import YachtCore
import DiceTrajectory
import GameCore
@testable import YachtDice

/// 실제 Supabase 프로젝트를 상대로 방 만들기 → 들어가기 → 턴 전송 → Realtime 수신을 검증한다.
/// 네트워크와 익명 로그인 설정이 필요하므로 `YACHT_SUPABASE_E2E=1`일 때만 돈다.
@Suite("Supabase 통합 (네트워크)", .enabled(if: ProcessInfo.processInfo.environment["YACHT_SUPABASE_E2E"] == "1"))
@MainActor
struct SupabaseE2ETests {

    /// 한 프로세스에서 익명 계정 둘을 쓰기 위한 메모리 세션 저장소.
    final class MemoryStorage: AuthLocalStorage, @unchecked Sendable {
        private var values: [String: Data] = [:]
        func store(key: String, value: Data) throws { values[key] = value }
        func retrieve(key: String) throws -> Data? { values[key] }
        func remove(key: String) throws { values[key] = nil }
    }

    private func makeClient(maxRetryAttempts: Int = RealtimeClientOptions.defaultMaxRetryAttempts) -> SupabaseClient {
        SupabaseClient(supabaseURL: SupabaseConfig.url, supabaseKey: SupabaseConfig.publishableKey,
                       options: .init(auth: .init(storage: MemoryStorage()),
                                      realtime: .init(maxRetryAttempts: maxRetryAttempts)))
    }

    private struct ConstantDriver: MatchDriver {
        let face: Int
        func requestRoll(count: Int) async throws -> [Int] { Array(repeating: face, count: count) }
        func submit(_ event: Event) async throws {}
        var incoming: AsyncStream<Event> { AsyncStream { $0.finish() } }
    }

    private func rulesVersion(in row: MatchRow) throws -> Int? {
        let object = try #require(JSONSerialization.jsonObject(with: row.log) as? [String: Any])
        return object["rulesVersion"] as? Int
    }

    /// 기존 턴/물리 검증도 서버가 정한 실제 여는 수에서 시작한다.
    private func openRoom(host: SupabaseService, guest: SupabaseService, id: UUID) async throws -> MatchRow {
        let a = SupabaseTurnTransport(client: host.client, matchID: id, realtimeEnabled: false)
        let b = SupabaseTurnTransport(client: guest.client, matchID: id, realtimeEnabled: false)
        _ = try await a.throwHand(.rock); _ = try await b.throwHand(.scissors)
        _ = try await a.chooseFirst(true)
        return try await host.fetchMatch(id: id)
    }

    private func cleanUpRoom(_ service: SupabaseService, id: UUID) async throws {
        let row = try await service.fetchMatch(id: id)
        guard row.status != "finished", !(row.status == "playing" && row.clock != nil) else { return }
        try await service.deleteMatch(id: id)
    }

    private func waitForScreens(_ ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(15)
        while !ready(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(50)) }
        #expect(ready(), "화면 접속과 서버 시계를 확인하지 못했다")
    }

    private struct ClockResult: Decodable {
        let clock: [String: JSONValue]
        let expired: [Int]
    }
    private func clockStep(_ client: SupabaseClient, _ clock: [String: JSONValue],
                           _ event: [String: JSONValue], at seconds: Double) async throws -> ClockResult {
        try await client.rpc("clock_step", params: [
            "p_clock": JSONValue.object(clock), "p_event": .object(event), "p_now": MatchClockFixture.time(seconds)
        ]).execute().value
    }
    private func clockTick(_ seconds: Double, alive: Bool = true) -> [String: JSONValue] {
        ["type": .string("tick"), "seen": .array(alive ? Array(repeating: MatchClockFixture.time(seconds), count: 2) : [.null, .null])]
    }
    private let nextClockTurn: [String: JSONValue] = [
        "type": .string("step"), "phase": .string("play"), "actors": .array([.number(1)]),
        "limitMs": .number(30000), "moved": .number(0), "started": .bool(true)
    ]

    @Test("서버 시계는 1.5초 여유와 연속 세 번 넘김을 판정한다")
    func 시계_차례_마감() async throws {
        let client = makeClient(); _ = try await client.auth.signInAnonymously()
        let old = try MatchClockFixture.object(["misses": .array([.number(2), .number(0)])])
        let onTime = try await clockStep(client, old, nextClockTurn, at: 31.5)
        #expect(onTime.clock["misses"] == .array([.number(0), .number(0)]))
        let late = try await clockStep(client, MatchClockFixture.object(), nextClockTurn, at: 32)
        #expect(late.clock["misses"] == .array([.number(1), .number(0)]))
        var c = try MatchClockFixture.object()
        for (index, time) in [31.5, 61.5, 91.5].enumerated() {
            c = try await clockStep(client, c, clockTick(time), at: time).clock
            #expect(c["misses"] == .array([.number(Double(index + 1)), .number(0)]))
        }
        #expect(c["end"] == .object(["reason": .string("timeout"), "winner": .number(1)]))
        let closed = try await clockStep(client, c, nextClockTurn, at: 100)
        #expect(closed.clock == c)
        // 이미 넘김을 센 차례의 대신 두기는 같은 넘김을 다시 세지 않는다.
        let missed = try await clockStep(client, MatchClockFixture.object(), clockTick(32), at: 32)
        let moved = try await clockStep(client, missed.clock, nextClockTurn, at: 32)
        #expect(moved.clock["misses"] == .array([.number(1), .number(0)]))
    }

    @Test("나간 자기 차례만 몫을 쓰고 돌아오면 남은 차례 시간을 잇는다")
    func 시계_나감과_복귀() async throws {
        let client = makeClient(); _ = try await client.auth.signInAnonymously()
        func presence(_ seat: Int, _ on: Bool) -> [String: JSONValue] {
            ["type": .string("presence"), "seat": .number(Double(seat)), "present": .bool(on)]
        }
        var c = try await clockStep(client, MatchClockFixture.object(), presence(0, false), at: 5).clock
        #expect(c["leftMs"] == .number(25000) && c["deadline"] == .null)
        c = try await clockStep(client, c, presence(0, true), at: 15).clock
        #expect(c["awayUsedMs"] == .array([.number(10000), .number(0)]))
        // ISO 8601의 문자열 표기는 달라도 실제 마감은 40초다.
        let justBefore = try await clockStep(client, c, clockTick(41.499), at: 41.499)
        #expect(justBefore.clock["misses"] == .array([.number(0), .number(0)]))
        for time in [16.0, 22.0] {
            c = try await clockStep(client, c, presence(0, false), at: time).clock
            c = try await clockStep(client, c, presence(0, true), at: time + 5).clock
        }
        #expect(c["awayUsedMs"] == .array([.number(20000), .number(0)]))
        c = try await clockStep(client, c, presence(1, false), at: 28).clock
        c = try await clockStep(client, c, presence(1, true), at: 38).clock
        #expect(c["awayUsedMs"] == .array([.number(20000), .number(0)]))
    }

    @Test("몫 소진은 첫 수와 상대의 접속에 따라 패 또는 무효다")
    func 시계_몫_소진() async throws {
        let client = makeClient(); _ = try await client.auth.signInAnonymously()
        for (started, other, reason) in [(true, true, "away"), (true, false, "void"), (false, true, "void")] {
            let c = try MatchClockFixture.object([
                "present": .array([.bool(false), .bool(other)]), "deadline": .null, "leftMs": .number(30000),
                "awaySince": .array([MatchClockFixture.time(0), .null]),
                "awayUsedMs": .array([.number(299000), .number(0)]), "started": .bool(started)
            ])
            let result = try await clockStep(client, c, clockTick(2), at: 2)
            #expect(result.clock["end"] == .object(["reason": .string(reason), "winner": reason == "away" ? .number(1) : .null]))
        }
    }

    @Test("25초 무소식과 몫 소진과 마감은 발생 시각 순서로 판정한다")
    func 시계_시간순_판정() async throws {
        let client = makeClient(); _ = try await client.auth.signInAnonymously()
        let absent = try await clockStep(client, MatchClockFixture.object(), clockTick(40, alive: false), at: 40)
        #expect(absent.clock["present"] == .array([.bool(false), .bool(false)]))
        #expect(absent.clock["leftMs"] == .number(5000))
        // 차례 마감보다 먼저 나가면 마감을 멈추고 25초부터 몫을 센다.
        let earlyAway = try MatchClockFixture.object([
            "misses": .array([.number(2), .number(0)]), "awayUsedMs": .array([.number(299000), .number(0)])
        ])
        let away = try await clockStep(client, earlyAway,
                                      ["type": .string("tick"), "seen": .array([.null, MatchClockFixture.time(100)])], at: 100)
        #expect(away.clock["end"] == .object(["reason": .string("away"), "winner": .number(1)]))
        // 마지막 소식만 늦추면 31.5초의 세 번째 넘김이 45초의 나감보다 먼저다.
        let timeout = try await clockStep(client, earlyAway,
                                         ["type": .string("tick"), "seen": .array([MatchClockFixture.time(20), MatchClockFixture.time(100)])], at: 100)
        #expect(timeout.clock["end"] == .object(["reason": .string("timeout"), "winner": .number(1)]))
    }

    @Test("가위바위보 마감은 화면에 남은 미제출자만 돌려준다")
    func 시계_여는_수_마감() async throws {
        let client = makeClient(); _ = try await client.auth.signInAnonymously()
        let c = try MatchClockFixture.object([
            "phase": .string("opening"), "actors": .array([.number(0), .number(1)]), "limitMs": .number(8000),
            "deadline": MatchClockFixture.time(8), "present": .array([.bool(true), .bool(false)]), "started": .bool(false),
            "awaySince": .array([.null, MatchClockFixture.time(0)])
        ])
        let result = try await clockStep(client, c, clockTick(9.5), at: 9.5)
        #expect(result.expired == [0] && result.clock["deadline"] == .null)
        let joined = try await client.rpc("clock_step", params: [
            "p_clock": JSONValue.null, "p_event": .object(["type": .string("step"), "phase": .string("opening"),
                "actors": .array([.number(0), .number(1)]), "limitMs": .number(8000), "started": .bool(false)]),
            "p_now": MatchClockFixture.time(0)
        ]).execute().value as ClockResult
        #expect(joined.clock["present"] == .array([.bool(false), .bool(false)]))
        #expect(joined.clock["deadline"] == .null)
        let expired = try await clockStep(client, joined.clock, clockTick(300, alive: false), at: 300)
        #expect(expired.clock["end"] == .object(["reason": .string("void"), "winner": .null]))
    }

    @Test("입장부터 서버 시계가 시작하고 접속과 선공 RPC를 따라가며 직접 수정은 막힌다")
    func 서버_시계_통합() async throws {
        let host = SupabaseService(client: makeClient()), guest = SupabaseService(client: makeClient())
        await host.signIn(); await guest.signIn()
        let room = try await host.createRoom(name: "시계 A", game: "omok")
        let joined = try await guest.joinRoom(code: room.code, name: "시계 B", game: "omok")
        #expect(joined.status == "playing")
        // 작업 2 전에는 MatchRow가 clock을 보존하지 않으므로 실제 행의 JSON으로 확인한다.
        let rows: [[String: JSONValue]] = try await host.client.from("matches").select().eq("id", value: room.id.uuidString).execute().value
        guard case .object(let clock) = rows.first?["clock"] else { Issue.record("입장 시계가 없다"); return }
        #expect(clock["phase"] == .string("opening"))
        for service in [host, guest] {
            let _: JSONValue = try await service.client.rpc("match_presence", params: [
                "p_match": JSONValue.string(room.id.uuidString), "p_present": .bool(true)
            ]).execute().value
        }
        _ = try await openRoom(host: host, guest: guest, id: room.id)
        let tick: [String: JSONValue] = try await host.client.rpc("match_tick", params: ["p_match": room.id.uuidString]).execute().value
        guard case .object(let play) = tick["clock"] else { Issue.record("경기 시계가 없다"); return }
        #expect(play["phase"] == .string("play") && play["limitMs"] == .number(30000))
        do {
            try await host.client.from("matches").update(["clock": JSONValue.object([:])]).eq("id", value: room.id.uuidString).execute()
            Issue.record("시계를 직접 바꿨다")
        } catch let error as PostgrestError { #expect(error.message == "clock is server-owned") }
        let beforeHeartbeat = try await host.fetchMatch(id: room.id)
        let _: JSONValue = try await host.client.rpc("match_presence", params: [
            "p_match": JSONValue.string(room.id.uuidString), "p_present": .bool(true)
        ]).execute().value
        let afterHeartbeat = try await host.fetchMatch(id: room.id)
        #expect(afterHeartbeat.updatedAt == beforeHeartbeat.updatedAt)
        // 시작한 시간 제한 판은 익명 시험 계정의 기록으로 남겨 서버가 끝내게 한다.
    }

    @Test("요트 첫 굴림은 시작으로 세지만 60초 마감을 새로 채우지 않는다")
    func 요트_시계_첫_굴림() async throws {
        let host = SupabaseService(client: makeClient()), guest = SupabaseService(client: makeClient())
        await host.signIn(); await guest.signIn()
        let room = try await host.createRoom(name: "시계 A")
        _ = try await guest.joinRoom(code: room.code, name: "시계 B")
        for service in [host, guest] {
            let _: JSONValue = try await service.client.rpc("match_presence", params: [
                "p_match": JSONValue.string(room.id.uuidString), "p_present": .bool(true)
            ]).execute().value
        }
        let opened = try await openRoom(host: host, guest: guest, id: room.id)
        let before: [String: JSONValue] = try await host.client.rpc("match_tick", params: ["p_match": room.id.uuidString]).execute().value
        var log = try MatchLog.decoded(from: opened.log)
        log.append(.rolled([1, 2, 3, 4, 5]))
        let transport = SupabaseTurnTransport(client: host.client, matchID: room.id, realtimeEnabled: false)
        try await transport.publish(.init(log: log.encoded(), eventCount: log.events.count, hints: [], turnSeat: 0, winnerSeat: nil, finished: false))
        let after: [String: JSONValue] = try await host.client.rpc("match_tick", params: ["p_match": room.id.uuidString]).execute().value
        guard case .object(let a) = before["clock"], case .object(let b) = after["clock"] else { Issue.record("시계가 없다"); return }
        #expect(b["started"] == .bool(true) && b["limitMs"] == .number(60000))
        #expect(a["deadline"] == b["deadline"])
        // 일반 종료도 이후 늦은 수로 바꾸지 못한다.
        try await host.client.from("matches").update(["status": "finished"]).eq("id", value: room.id.uuidString).execute()
        do {
            try await host.client.from("matches").update(["status": "playing"]).eq("id", value: room.id.uuidString).execute()
            Issue.record("끝난 판을 다시 열었다")
        } catch let error as PostgrestError {
            // 시계 판은 시계 가드가 먼저 거부한다. 어느 가드든 다시 열지 못하면 된다.
            #expect(["match is finished", "clock is server-owned"].contains(error.message))
        }
    }

    @Test("마감과 겹친 손과 선택 RPC도 서버의 자동 판정을 롤백하지 않는다")
    func 서버_마감과_요청의_경합() async throws {
        // 실제 서버 마감 경계다. 운영 반영 뒤에만 실행한다.
        for choosing in [false, true] {
            let host = SupabaseService(client: makeClient()), guest = SupabaseService(client: makeClient())
            await host.signIn(); await guest.signIn()
            let room = try await host.createRoom(name: "마감 A", game: "omok")
            _ = try await guest.joinRoom(code: room.code, name: "마감 B", game: "omok")
            for service in [host, guest] {
                let _: JSONValue = try await service.client.rpc("match_presence", params: [
                    "p_match": JSONValue.string(room.id.uuidString), "p_present": .bool(true)
                ]).execute().value
            }
            let a = SupabaseTurnTransport(client: host.client, matchID: room.id, realtimeEnabled: false)
            let b = SupabaseTurnTransport(client: guest.client, matchID: room.id, realtimeEnabled: false)
            _ = try await a.throwHand(.rock)
            if choosing { _ = try await b.throwHand(.scissors) }
            try await Task.sleep(for: .seconds(10))
            do {
                if choosing {
                    let result = try await a.chooseFirst(false)
                    #expect(result.firstSeat == 0)
                } else {
                    let result = try await b.throwHand(.paper)
                    #expect(result.last?.round == 1 && result.last?.hands.first == Hand.rock.rawValue)
                }
            } catch let error as PostgrestError {
                // 쓸기가 먼저 완료한 자동 판정은 이미 확정되어 요청이 거부될 수 있다.
                #expect(["already thrown", "opening is decided"].contains(error.message))
            }
            let final = try await host.fetchMatch(id: room.id)
            #expect(final.opening?.last?.round == 1)
            if choosing { #expect(final.opening?.firstSeat == 0) }
        }
    }

    @Test("서버가 손을 숨기고 선공을 고정하며 구형 요트 참가를 막는다")
    func 가위바위보_서버_보호() async throws {
        let host = SupabaseService(client: makeClient()), guest = SupabaseService(client: makeClient())
        await host.signIn(); await guest.signIn()
        let yacht = try await host.createRoom(name: "A")
        do {
            do {
                let _: MatchRow = try await guest.client.rpc("join_match", params: [
                    "p_code": yacht.code, "p_name": "old",
                ]).single().execute().value
                Issue.record("규칙 1 요트가 새 방에 참가했다")
            } catch let error as PostgrestError { #expect(error.message == "rules version mismatch") }
            try await host.deleteMatch(id: yacht.id)
        } catch { try? await host.deleteMatch(id: yacht.id); throw error }
        let room = try await host.createRoom(name: "A", game: "omok")
        do {
            #expect(room.opening == .initial)
            #expect(try MoveLog<Omok>.decoded(from: room.log).needsOpening)
            _ = try await guest.joinRoom(code: room.code, name: "B", game: "omok")
            let a = SupabaseTurnTransport(client: host.client, matchID: room.id, realtimeEnabled: false)
            let b = SupabaseTurnTransport(client: guest.client, matchID: room.id, realtimeEnabled: false)
            _ = try await a.throwHand(.rock)
            let hidden = try await guest.fetchMatch(id: room.id)
            #expect(hidden.opening?.thrown == [true, false] && hidden.opening?.last == nil)
            do {
                _ = try await guest.client.from("match_rps").select().eq("match_id", value: room.id.uuidString).execute()
                Issue.record("상대가 비공개 손 표를 읽었다")
            } catch let error as PostgrestError { #expect(error.code == "42501") }
            do {
                _ = try await a.throwHand(.paper)
                Issue.record("같은 판에 손을 바꿨다")
            } catch let error as PostgrestError { #expect(error.message == "already thrown") }
            let revealed = try await b.throwHand(.scissors)
            #expect(revealed.last?.hands == [0, 2] && revealed.winner == 0)
            await #expect(throws: (any Error).self) { try await b.chooseFirst(true) }
            let decided = try await a.chooseFirst(false)
            let final = try await host.fetchMatch(id: room.id)
            let log = try MoveLog<Omok>.decoded(from: final.log)
            #expect(final.turnSeat == 1 && log.opening == decided.decision && final.opening == decided)
            for mutation in [
                ["opening": JSONValue.object(["round": .number(2), "thrown": .array([.bool(false), .bool(false)])])],
                ["log": .object(["rulesVersion": .number(Double(Omok.rulesVersion)), "moves": .array([]),
                                  "opening": .object(["firstSeat": .number(0), "seed": .number(0)])])]
            ] {
                do {
                    try await host.client.from("matches").update(mutation).eq("id", value: room.id.uuidString).execute()
                    Issue.record("클라이언트가 선공을 덮었다")
                } catch let error as PostgrestError { #expect(error.message == "opening is fixed") }
            }
            try await cleanUpRoom(host, id: room.id)
        } catch {
            try? await cleanUpRoom(host, id: room.id)
            throw error
        }

    }

    @Test("각 게임은 다른 규칙의 참가와 진행 중 규칙 덮어쓰기를 거부하며 기존 방도 보존한다")
    func 규칙_버전_호환성() async throws {
        // 시간 경기는 지우지 않는다. 각 게임은 별도 익명 계정으로 검증한다.
        for game in ["yacht", "omok", "cuppong", "alkkagi", "archery"] {
            let host = SupabaseService(client: makeClient()), guest = SupabaseService(client: makeClient())
            await host.signIn(); await guest.signIn()
            let hostUid = try #require(host.uid)
            var ownedRooms: [UUID] = []
            do {
                if game != Archery.id {
                    // 운영은 방장마다 대기 방을 하나만 두므로(matches_one_waiting_per_host) 새 방보다 구형 방을 먼저 참가·삭제한다.
                    var generator = SystemRandomNumberGenerator()
                    var legacyCandidate: MatchRow?
                    for _ in 0..<5 {
                        do {
                            legacyCandidate = try await host.client.from("matches").insert([
                                "code": JSONValue.string(MatchRow.makeCode(using: &generator)), "host_uid": .string(hostUid.uuidString),
                                "host_name": .string("구버전 호스트"), "game": .string(game),
                                "log": game == "yacht" ? .object(["formatVersion": .number(1), "playerCount": .number(2), "events": .array([])])
                                                          : .object(["moves": .array([])]),
                            ]).select().single().execute().value
                            break
                        } catch let error as PostgrestError where error.code == "23505" { continue }
                    }
                    let legacy = try #require(legacyCandidate); ownedRooms.append(legacy.id)
                    do {
                        _ = try await guest.joinRoom(code: legacy.code, name: "새 게스트", game: game)
                        Issue.record("\(game): 새 앱이 기존 구형 방에 참가했다")
                    } catch SupabaseService.ServiceError.rulesVersionMismatch { }
                    let preserved = try await host.fetchMatch(id: legacy.id)
                    #expect(preserved.isWaiting && preserved.guestUid == nil)
                    #expect(try rulesVersion(in: preserved) == nil)
                    let oldJoined: MatchRow = try await guest.client.rpc("join_match", params: [
                        "p_code": legacy.code, "p_name": "구버전 게스트",
                    ]).single().execute().value
                    #expect(oldJoined.status == "playing" && oldJoined.guestUid == guest.uid)
                    #expect(try rulesVersion(in: oldJoined) == nil)
                    try await host.deleteMatch(id: legacy.id)
                    ownedRooms.removeLast()
                }
                let room = try await host.createRoom(name: "규칙 호스트", game: game)
                ownedRooms.append(room.id)
                let expected = try #require(["yacht": MatchLog.rulesVersion, "omok": Omok.rulesVersion, "cuppong": CupPong.rulesVersion,
                                            "alkkagi": Alkkagi.rulesVersion, "archery": Archery.rulesVersion][game])
                #expect(try rulesVersion(in: room) == expected)
                do {
                    let params: [String: JSONValue] = ["p_code": .string(room.code), "p_name": .string("다른 규칙 게스트"),
                                                       "p_rules_version": .number(Double(expected + 1)), "p_game": .string(game)]
                    let _: MatchRow = try await guest.client.rpc("join_match", params: params).single().execute().value
                    Issue.record("\(game): 호환되지 않는 규칙으로 참가했다")
                } catch let error as PostgrestError { #expect(error.message == "rules version mismatch") }
                let untouched = try await host.fetchMatch(id: room.id)
                #expect(untouched.isWaiting && untouched.guestUid == nil)

                let joined = try await guest.joinRoom(code: room.code, name: "새 게스트", game: game)
                #expect(joined.status == "playing" && joined.guestUid == guest.uid)
                do {
                    try await host.client.from("matches").update([
                        "log": JSONValue.object(["rulesVersion": .number(expected == 1 ? 2 : 1), "moves": .array([])]),
                    ]).eq("id", value: room.id.uuidString).execute()
                    Issue.record("\(game): 진행 중인 방을 구버전 규칙으로 바꿨다")
                } catch let error as PostgrestError { #expect(error.message == "rules version is fixed") }
                #expect(try rulesVersion(in: await host.fetchMatch(id: room.id)) == expected)
            } catch {
                for id in ownedRooms { try? await cleanUpRoom(host, id: id) }
                throw error
            }
        }
    }

    @Test("호스트가 방을 만들고 게스트가 들어가 한 턴씩 주고받는다")
    func 한_판_시작() async throws {
        let host = SupabaseService(client: makeClient())
        let guest = SupabaseService(client: makeClient())
        await host.signIn()
        await guest.signIn()
        let hostUid = try #require(host.uid)
        let guestUid = try #require(guest.uid)
        #expect(hostUid != guestUid)

        let room = try await host.createRoom(name: "A")
        #expect(room.isWaiting && MatchRow.isValidCode(room.code))

        _ = try await guest.joinRoom(code: room.code, name: "B")
        let joined = try await openRoom(host: host, guest: guest, id: room.id)
        #expect(joined.status == "playing" && joined.guestUid == guestUid)

        // 호스트 쪽에서 방을 다시 읽으면 게스트가 보인다
        let refreshed = try await host.fetchMatch(id: room.id)
        #expect(refreshed.guestUid == guestUid)

        // 두 세션을 만든다. 호스트는 좌석 0, 게스트는 좌석 1.
        let library = try TrajectoryLibrary.bundled()
        let hostRecord = try #require(refreshed.record(localUid: hostUid))
        let guestRecord = try #require(joined.record(localUid: guestUid))
        let hostTransport = SupabaseTurnTransport(client: host.client, matchID: room.id)
        let guestTransport = SupabaseTurnTransport(client: guest.client, matchID: room.id)
        let hostSession = GameSession(driver: ConstantDriver(face: 3), stage: DiceStage(library: library),
                                      record: hostRecord, transport: hostTransport)
        let guestSession = GameSession(driver: ConstantDriver(face: 5), stage: DiceStage(library: library),
                                       record: guestRecord, transport: guestTransport)
        hostSession.reduceMotion = true
        guestSession.reduceMotion = true
        hostSession.startListening(); guestSession.startListening()
        hostSession.setOnScreen(true); guestSession.setOnScreen(true)
        defer { hostSession.stop(); guestSession.stop() }
        try await waitForScreens { hostSession.clock?.present[0] == true && guestSession.clock?.present[1] == true && hostSession.isLocalTurn }
        try await Task.sleep(for: .seconds(2))   // Realtime 구독이 붙을 시간

        #expect(hostSession.isLocalTurn && !guestSession.isLocalTurn)
        await hostSession.send(.roll)

        // 턴이 끝나기 전에도 게스트 화면에 굴림이 도착한다
        let midDeadline = ContinuousClock.now + .seconds(15)
        while guestSession.visibleState.rollsRemaining != 2, ContinuousClock.now < midDeadline {
            try await Task.sleep(for: .milliseconds(200))
        }
        #expect(guestSession.visibleState.dice == hostSession.visibleState.dice,
                "호스트의 첫 굴림이 실시간으로 오지 않았다. 구독 오류: \(guestTransport.subscribeError ?? "없음")")
        #expect(!guestSession.isLocalTurn)

        await hostSession.send(.commit(.threes))

        // 게스트가 Realtime으로 받는다
        let deadline = ContinuousClock.now + .seconds(15)
        while guestSession.visibleState.currentPlayer != 1, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(200))
        }
        #expect(guestSession.visibleState.scorecards[0].entry(.threes) == 15,
                "게스트가 호스트의 턴을 받지 못했다. 구독 오류: \(guestTransport.subscribeError ?? "없음"), 세션 오류: \(guestSession.lastTransportError ?? "없음")")
        #expect(guestSession.isLocalTurn)

        await guestSession.send(.roll)
        await guestSession.send(.commit(.fives))
        let deadline2 = ContinuousClock.now + .seconds(15)
        while hostSession.visibleState.currentPlayer != 0 || hostSession.visibleState.turnIndex != 2,
              ContinuousClock.now < deadline2 {
            try await Task.sleep(for: .milliseconds(200))
        }
        #expect(hostSession.visibleState.scorecards[1].entry(.fives) == 25, "호스트가 게스트의 턴을 받지 못했다")
        #expect(hostSession.isLocalTurn)

        // 서버 행도 같은 로그를 갖는다
        let final = try await host.fetchMatch(id: room.id)
        #expect(try #require(final.yachtLog()) == hostSession.record.log)
        #expect(final.eventCount == hostSession.record.log.events.count)
    }

    /// 호스트·게스트 세션 한 쌍을 만들어 구독이 붙을 때까지 기다린다.
    private func makePair(realtimeForGuest: Bool = true) async throws
        -> (host: SupabaseService, room: MatchRow, a: GameSession, b: GameSession, ta: SupabaseTurnTransport, tb: SupabaseTurnTransport) {
        let host = SupabaseService(client: makeClient())
        let guest = SupabaseService(client: makeClient())
        await host.signIn(); await guest.signIn()
        let room = try await host.createRoom(name: "A")
        _ = try await guest.joinRoom(code: room.code, name: "B")
        let joined = try await openRoom(host: host, guest: guest, id: room.id)
        let refreshed = try await host.fetchMatch(id: room.id)
        let library = try TrajectoryLibrary.bundled()
        let hostUid = try #require(host.uid)
        let guestUid = try #require(guest.uid)
        let hostRecord = try #require(refreshed.record(localUid: hostUid))
        let guestRecord = try #require(joined.record(localUid: guestUid))
        let ta = SupabaseTurnTransport(client: host.client, matchID: room.id)
        let tb = SupabaseTurnTransport(client: guest.client, matchID: room.id, realtimeEnabled: realtimeForGuest)
        let a = GameSession(driver: ConstantDriver(face: 3), stage: DiceStage(library: library), record: hostRecord, transport: ta)
        let b = GameSession(driver: ConstantDriver(face: 5), stage: DiceStage(library: library), record: guestRecord, transport: tb)
        a.reduceMotion = true; b.reduceMotion = true
        a.startListening(); b.startListening()
        a.setOnScreen(true); b.setOnScreen(true)
        try await waitForScreens { a.clock?.present[0] == true && b.clock?.present[1] == true && a.isLocalTurn }
        let deadline = ContinuousClock.now + .seconds(8)
        while !(ta.isSubscribed && (tb.isSubscribed || !realtimeForGuest)), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(ta.isSubscribed, "호스트 구독 실패: \(ta.subscribeError ?? "없음")")
        return (host, refreshed, a, b, ta, tb)
    }

    @Test("호스트의 기록이 게스트의 내 차례가 되기까지 중앙값 1.5초 아래다")
    func 지연() async throws {
        let pair = try await makePair()
        defer { pair.a.stop(); pair.b.stop() }
        var samples: [Duration] = []
        for turn in 0..<3 {
            await pair.a.send(.roll)
            let category: ScoreCategory = [.aces, .deuces, .threes][turn]
            let started = ContinuousClock.now
            await pair.a.send(.commit(category))
            let deadline = started + .seconds(10)
            while !pair.b.isLocalTurn, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            samples.append(ContinuousClock.now - started)
            #expect(pair.b.isLocalTurn)
            // 게스트가 바로 되돌려 준다
            await pair.b.send(.roll)
            await pair.b.send(.commit(category))
            let back = ContinuousClock.now + .seconds(10)
            while !pair.a.isLocalTurn, ContinuousClock.now < back { try await Task.sleep(for: .milliseconds(10)) }
        }
        let sorted = samples.sorted()
        let median = sorted[sorted.count / 2]
        print("지연 표본 \(samples), 중앙값 \(median), 빠른 길 \(pair.tb.fastPathDeliveries)회")
        #expect(median < .milliseconds(1500), "지연 표본: \(samples)")
        #expect(pair.tb.fastPathDeliveries > 0, "빠른 길로 도착한 수가 없다: \(pair.ta.lastBroadcastError ?? "보내기 오류 없음")")
    }

    /// 스트림의 첫 값을 기다린다. 제한 시간이 지나면 nil.
    private func firstLive(_ transport: SupabaseTurnTransport, within timeout: Duration) async -> LiveFrame? {
        let received = Task { () -> LiveFrame? in
            for await frame in transport.live { return frame }
            return nil
        }
        let timer = Task { try? await Task.sleep(for: timeout); received.cancel() }
        defer { timer.cancel() }
        return await received.value
    }

    /// 접속 테스트의 쌍을 그대로 써 익명 가입 한도를 아낀다.
    private func expectLiveArrives(_ pair: (host: SupabaseService, room: MatchRow, a: GameSession, b: GameSession,
                                            ta: SupabaseTurnTransport, tb: SupabaseTurnTransport)) async throws {
        async let got = firstLive(pair.tb, within: .seconds(5))
        try await Task.sleep(for: .milliseconds(200))
        await pair.ta.sendLive(LiveFrame(eventCount: 0, state: Data("{\"x\":1,\"y\":2}".utf8)))
        let frame = try #require(await got, "순간 상태가 오지 않았다: \(pair.ta.lastBroadcastError ?? "보내기 오류 없음")")
        #expect(frame.eventCount == 0)
        #expect(try JSONDecoder().decode([String: Int].self, from: try #require(frame.state)) == ["x": 1, "y": 2])
    }

    @Test("옛 갱신은 새 로그를 덮지 못하고 줄이는 갱신은 거절된다")
    func 순서_보호() async throws {
        let pair = try await makePair()
        defer { pair.a.stop(); pair.b.stop() }
        let id = pair.room.id.uuidString
        try await pair.host.client.from("matches").update(["event_count": 5]).eq("id", value: id).execute()
        let stale = TurnPayload(log: try MatchLog(playerCount: 2).encoded(), eventCount: 2, hints: [],
                                turnSeat: 0, winnerSeat: nil, finished: false)
        try await pair.ta.publish(stale)
        #expect(try await pair.host.fetchMatch(id: pair.room.id).eventCount == 5, "옛 갱신이 새 로그를 덮었다")
        do {
            try await pair.host.client.from("matches").update(["event_count": 1]).eq("id", value: id).execute()
            Issue.record("event_count를 줄이는 갱신이 통과했다")
        } catch let error as PostgrestError {
            #expect(error.message == "event count must not decrease", "다른 오류로 거부됐다: \(error)")
        }
    }

    @Test("게스트가 재생한 주사위 자세가 호스트와 같다")
    func 자세_재현() async throws {
        let pair = try await makePair()
        defer { pair.a.stop(); pair.b.stop() }
        await pair.a.send(.roll)
        let deadline = ContinuousClock.now + .seconds(10)
        while pair.b.visibleState.rollsRemaining != 2, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(50)) }
        while pair.b.isBusy, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(50)) }
        for slot in 0..<5 {
            let qa = try #require(pair.a.stageOrientation(slot: slot))
            let qb = try #require(pair.b.stageOrientation(slot: slot))
            #expect(DiceStage.rotationAngle(from: qa, to: qb) < 0.01, "슬롯 \(slot) 자세가 다르다")
        }
    }

    @Test("게스트가 채널에 들어오면 호스트의 opponentPresent가 참이 되고 순간 상태와 이모지 반응이 상대에게 닿는다")
    func 접속() async throws {
        let pair = try await makePair()
        defer { pair.a.stop(); pair.b.stop() }
        let deadline = ContinuousClock.now + .seconds(8)
        while !(pair.a.opponentPresent && pair.b.opponentPresent), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(pair.a.opponentPresent && pair.b.opponentPresent)
        #expect(pair.a.isConnected && pair.b.isConnected)
        try await expectLiveArrives(pair)
        // 게스트 세션이 반응 스트림을 이미 읽고 있으므로 배지로 확인한다
        #expect(pair.a.sendReaction("🔥"))
        let arrival = ContinuousClock.now + .seconds(5)
        while pair.b.reactions?.badges[0] == nil, ContinuousClock.now < arrival { try await Task.sleep(for: .milliseconds(50)) }
        #expect(pair.b.reactions?.badges[0]?.emoji == "🔥", "이모지 반응이 오지 않았다: \(pair.ta.lastBroadcastError ?? "보내기 오류 없음")")
    }

    @Test("참가자가 아닌 계정은 비공개 채널을 구독할 수 없다")
    func 낯선_계정_거부() async throws {
        let pair = try await makePair()
        defer { pair.a.stop(); pair.b.stop() }
        // 거부된 구독은 라이브러리가 다시 시도하므로 한 번만 시도하게 한다
        let stranger = SupabaseService(client: makeClient(maxRetryAttempts: 1))
        await stranger.signIn()
        let transport = SupabaseTurnTransport(client: stranger.client, matchID: pair.room.id)
        let deadline = ContinuousClock.now + .seconds(20)
        while transport.subscribeError == nil, !transport.isSubscribed, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(!transport.isSubscribed && transport.subscribeError != nil, "낯선 계정이 구독됐다")

        // 구독이 거절된 계정이 REST로 그 토픽에 보낸 순간 상태는 참가자에게 닿지 않는다
        let session = try await stranger.client.auth.session
        await stranger.client.realtimeV2.setAuth(session.accessToken)
        let channel = stranger.client.channel("match:\(pair.room.id.uuidString.lowercased())") { $0.isPrivate = true }
        async let leaked = firstLive(pair.tb, within: .seconds(4))
        try await Task.sleep(for: .milliseconds(200))
        try? await channel.httpSend(event: "live", message: ["event_count": 0, "state": ["x": 9]] as JSONObject)
        #expect(await leaked == nil, "낯선 계정의 브로드캐스트가 참가자에게 닿았다")
    }

    /// 토너먼트는 계정(Apple 로그인)만 열 수 있어 익명 E2E 계정으로는 시작하지 못한다. 서비스 키로 두 익명 사용자를 사람 참가자로
    /// 둔 토너먼트 행 하나를 넣고(무효 단계라 15초 쓸기가 대진을 열지 않는다) 끝에 지운다. 운영 반영 때 서비스 키를
    /// `TEST_RUNNER_YACHT_SUPABASE_SERVICE_KEY`로 함께 준다.
    @Test("토너먼트 참가자 둘은 tournament:<id> 비공개 채널로 응원을 주고받고 낯선 계정은 구독하지 못한다")
    func 토너먼트_응원_채널() async throws {
        let key = try #require(ProcessInfo.processInfo.environment["YACHT_SUPABASE_SERVICE_KEY"],
                               "토너먼트 행을 넣을 서비스 키를 TEST_RUNNER_YACHT_SUPABASE_SERVICE_KEY로 주어야 한다")
        let admin = SupabaseClient(supabaseURL: SupabaseConfig.url, supabaseKey: key,
                                   options: .init(auth: .init(storage: MemoryStorage(), autoRefreshToken: false)))
        let a = SupabaseService(client: makeClient()), b = SupabaseService(client: makeClient())
        await a.signIn(); await b.signIn()
        let ua = try #require(a.uid), ub = try #require(b.uid)
        let id = UUID()
        func entrant(_ seat: Int, _ uid: UUID?) -> AnyJSON {
            .object(["seat": .integer(seat), "uid": uid.map { .string($0.uuidString) } ?? .null, "name": .string(uid == nil ? "컴퓨터 (보통)" : "E2E \(seat)"),
                     "avatarStyle": .null, "bot": uid == nil ? .string("normal") : .null])
        }
        let emptyGame: AnyJSON = .object(["players": .array([.null, .null]), "match": .null, "winner": .null, "how": .null])
        let row: [String: AnyJSON] = [
            "id": .string(id.uuidString), "game": .string(Archery.id), "stake": .null,
            "log": .object(["rulesVersion": .integer(Archery.rulesVersion), "moves": .array([])]),
            "entrants": .array([entrant(0, ua), entrant(1, ub), entrant(2, nil), entrant(3, nil)]),
            "bracket": .array([0, 1, 2, 3].map { .integer($0) }), "games": .array([emptyGame, emptyGame, emptyGame]),
            "stage": .string("void"), "money": .string("none")
        ]
        try await admin.from("tournaments").insert(row).execute()
        let ca = SupabaseCheerChannel(client: a.client, tournamentID: id), cb = SupabaseCheerChannel(client: b.client, tournamentID: id)
        let stranger = SupabaseService(client: makeClient(maxRetryAttempts: 1))
        await stranger.signIn()
        let cs = SupabaseCheerChannel(client: stranger.client, tournamentID: id)
        do {
            let deadline = ContinuousClock.now + .seconds(15)
            while !(ca.isSubscribed && cb.isSubscribed), ca.subscribeError == nil, cb.subscribeError == nil, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(100))
            }
            #expect(ca.isSubscribed && cb.isSubscribed,
                    "참가자가 응원 채널에 들어가지 못했다: \(ca.subscribeError ?? "") \(cb.subscribeError ?? "")")
            let listener = Task { () -> TournamentCheer? in
                for await cheer in cb.cheers { return cheer }
                return nil
            }
            try await Task.sleep(for: .milliseconds(200))
            await ca.send(TournamentCheer(emoji: "👏", seat: 0))
            let timeout = Task { try? await Task.sleep(for: .seconds(6)); listener.cancel() }
            #expect(await listener.value == TournamentCheer(emoji: "👏", seat: 0), "응원이 상대에게 닿지 않았다")
            timeout.cancel()
            let strangerDeadline = ContinuousClock.now + .seconds(20)
            while cs.subscribeError == nil, !cs.isSubscribed, ContinuousClock.now < strangerDeadline {
                try await Task.sleep(for: .milliseconds(100))
            }
            #expect(!cs.isSubscribed && cs.subscribeError != nil, "참가자가 아닌 계정이 응원 채널에 들어갔다")
        } catch {
            Issue.record("응원 채널 시험이 멈췄다: \(error)")
        }
        await ca.close(); await cb.close(); await cs.close()
        try await admin.from("tournaments").delete().eq("id", value: id.uuidString).execute()
    }

    @Test("Realtime 없이 폴링만으로도 상대의 턴이 도착한다")
    func 폴링_전달() async throws {
        let host = SupabaseService(client: makeClient())
        let guest = SupabaseService(client: makeClient())
        await host.signIn(); await guest.signIn()
        let room = try await host.createRoom(name: "A")
        _ = try await guest.joinRoom(code: room.code, name: "B")
        let joined = try await openRoom(host: host, guest: guest, id: room.id)
        let refreshed = try await host.fetchMatch(id: room.id)
        let library = try TrajectoryLibrary.bundled()
        let hostUid = try #require(host.uid)
        let guestUid = try #require(guest.uid)
        let hostRecord = try #require(refreshed.record(localUid: hostUid))
        let guestRecord = try #require(joined.record(localUid: guestUid))
        let hostSession = GameSession(driver: ConstantDriver(face: 3), stage: DiceStage(library: library),
                                      record: hostRecord,
                                      transport: SupabaseTurnTransport(client: host.client, matchID: room.id))
        // 게스트는 Realtime을 끄고 폴링만 쓴다
        let guestSession = GameSession(driver: ConstantDriver(face: 5), stage: DiceStage(library: library),
                                       record: guestRecord,
                                       transport: SupabaseTurnTransport(client: guest.client, matchID: room.id, realtimeEnabled: false))
        hostSession.reduceMotion = true; guestSession.reduceMotion = true
        hostSession.startListening(); guestSession.startListening()
        hostSession.setOnScreen(true); guestSession.setOnScreen(true)
        defer { hostSession.stop(); guestSession.stop() }
        try await waitForScreens { hostSession.clock?.present[0] == true && guestSession.clock?.present[1] == true && hostSession.isLocalTurn }
        await hostSession.send(.roll)
        await hostSession.send(.commit(.threes))
        let deadline = ContinuousClock.now + .seconds(12)
        while !guestSession.isLocalTurn, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(250))
        }
        #expect(guestSession.visibleState.scorecards[0].entry(.threes) == 15, "폴링으로 상대 턴이 오지 않았다")
        #expect(guestSession.isLocalTurn)
    }

    @Test("방을 두 번 만들면 대기 방은 마지막 하나만 남고, 닫으면 사라진다")
    func 대기_방_하나() async throws {
        let host = SupabaseService(client: makeClient())
        await host.signIn()
        let first = try await host.createRoom(name: "A")
        let second = try await host.createRoom(name: "A")
        #expect(first.id != second.id)
        await host.reloadMatches()
        let waiting = host.myMatches.filter(\.isWaiting)
        #expect(waiting.map(\.id) == [second.id], "대기 방이 하나가 아니다: \(waiting.map(\.code))")
        try await host.deleteMatch(id: second.id)
        await host.reloadMatches()
        #expect(host.myMatches.filter(\.isWaiting).isEmpty)
    }

    @Test("이미 찬 방이나 없는 코드는 들어갈 수 없다")
    func 입장_거부() async throws {
        let guest = SupabaseService(client: makeClient())
        await guest.signIn()
        await #expect(throws: (any Error).self) {
            _ = try await guest.joinRoom(code: "000000", name: "B")
        }
    }

    @Test("오목 19번째 줄에서 다섯 돌을 연결하면 양쪽과 서버에 승리가 남는다")
    func 오목_한_판() async throws {
        let host = SupabaseService(client: makeClient())
        let guest = SupabaseService(client: makeClient())
        await host.signIn(); await guest.signIn()
        let hostUid = try #require(host.uid), guestUid = try #require(guest.uid)
        let room = try await host.createRoom(name: "A", game: "omok", player: nil)
        do {
            #expect(room.game == "omok")
            #expect(try rulesVersion(in: room) == Omok.rulesVersion)
            _ = try await guest.joinRoom(code: room.code, name: "B", game: "omok", player: nil)
            let joined = try await openRoom(host: host, guest: guest, id: room.id)
            let refreshed = try await host.fetchMatch(id: room.id)
            let ta = SupabaseTurnTransport(client: host.client, matchID: room.id)
            let tb = SupabaseTurnTransport(client: guest.client, matchID: room.id)
            let a = OnlineMatch(game: Omok.self, mode: .online(matchID: room.id.uuidString),
                                participants: seatParticipants(localID: hostUid.uuidString, players: refreshed.seats(localUid: hostUid)),
                                log: try MoveLog<Omok>.decoded(from: joined.log), transport: ta)
            let b = OnlineMatch(game: Omok.self, mode: .online(matchID: room.id.uuidString),
                                participants: seatParticipants(localID: guestUid.uuidString, players: joined.seats(localUid: guestUid)),
                                log: try MoveLog<Omok>.decoded(from: joined.log), transport: tb)
            a.startListening(); b.startListening()
            a.setOnScreen(true); b.setOnScreen(true)
            defer { a.stop(); b.stop() }
            try await waitForScreens { a.clock?.present[0] == true && b.clock?.present[1] == true && a.isLocalTurn }
            let deadline = ContinuousClock.now + .seconds(8)
            while !(ta.isSubscribed && tb.isSubscribed), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(100)) }
            // x·y = 18은 이전 15줄 판에서 둘 수 없었던 19번째 교차점이다.
            let moves: [(OnlineMatch<Omok>, Int, Int)] = [(a,14,18),(b,0,17),(a,15,18),(b,1,17),(a,16,18),(b,2,17),(a,17,18),(b,3,17),(a,18,18)]
            for (m, x, y) in moves {
                #expect(await m.play(Omok.Move(x: x, y: y)), "\(x),\(y) 실패: \(m.lastTransportError ?? "")")
                let other = m === a ? b : a
                let d = ContinuousClock.now + .seconds(10)
                while other.log.moves.count != m.log.moves.count, ContinuousClock.now < d { try await Task.sleep(for: .milliseconds(50)) }
                #expect(other.log.moves.count == m.log.moves.count, "상대에게 수가 가지 않았다")
            }
            #expect(a.outcome == .win(seat: 0) && b.outcome == .win(seat: 0))
            let final = try await host.fetchMatch(id: room.id)
            #expect(final.status == "finished" && final.winnerSeat == 0)
            #expect(try MoveLog<Omok>.decoded(from: final.log) == a.log)
            // 끝난 판은 더 못 바꾼다 — 수를 더한 갱신은 서버가 거절하고, 같은 수의 덮어쓰기는 조건부 갱신이라 아무 행도 바꾸지 않는다
            await #expect(throws: (any Error).self) {
                try await ta.publish(TurnPayload(log: final.log, eventCount: 10, hints: [], turnSeat: 1, winnerSeat: nil, finished: false))
            }
            try await ta.publish(TurnPayload(log: final.log, eventCount: 9, hints: [], turnSeat: 1, winnerSeat: nil, finished: false))
            let untouched = try await host.fetchMatch(id: room.id)
            #expect(untouched.status == "finished" && untouched.winnerSeat == 0 && untouched.eventCount == 9, "끝난 판이 바뀌었다")
            let records = await host.fetchRecords(players: RecordsStore.playerKeys(playerID: nil, uid: hostUid))
            #expect(records?.first { $0.game == "omok" }?.wins == 1)
            let theirs = await guest.fetchRecords(players: RecordsStore.playerKeys(playerID: nil, uid: guestUid))
            #expect(theirs?.first { $0.game == "omok" }?.losses == 1)
            // 익명으로 둔 판 뒤에 Game Center 신원을 이어도 그 판은 전적에 남는다. 좌석에는 uid만 적혀 있어
            // gamePlayerID 하나로만 읽으면 빠지므로, 로그인한 사람은 두 키를 함께 읽어 더한다.
            let player = "E2E-\(UUID().uuidString)"
            await host.upsertProfile(player: player, name: "A")
            #expect(host.linkedPlayer == player)
            let onlyPlayer = await host.fetchRecords(players: [player])
            #expect(onlyPlayer?.first { $0.game == "omok" } == nil, "좌석에 uid만 적힌 판이 gamePlayerID로 세어졌다")
            let merged = RecordsStore.merge(await host.fetchRecords(players: RecordsStore.playerKeys(playerID: player, uid: hostUid)) ?? [],
                                            as: player)
            #expect(merged.first { $0.game == "omok" }?.wins == 1, "로그인한 뒤 익명으로 둔 판의 승리가 전적에서 빠졌다")
            do { try await host.deleteMatch(id: room.id); Issue.record("끝난 판을 지웠다") }
            catch SupabaseService.ServiceError.cannotDelete { }
        } catch {
            try? await cleanUpRoom(host, id: room.id)
            throw error
        }
    }

    @Test("컵퐁 바운드와 입구 충돌을 양쪽이 똑같이 재현하고 열 컵을 비우면 끝난다")
    func 컵퐁_한_판() async throws {
        let host = SupabaseService(client: makeClient())
        let guest = SupabaseService(client: makeClient())
        await host.signIn(); await guest.signIn()
        let hostUid = try #require(host.uid), guestUid = try #require(guest.uid)
        let room = try await host.createRoom(name: "A", game: "cuppong", player: nil)
        do {
            #expect(try rulesVersion(in: room) == CupPong.rulesVersion)
            _ = try await guest.joinRoom(code: room.code, name: "B", game: "cuppong", player: nil)
            let joined = try await openRoom(host: host, guest: guest, id: room.id)
            let refreshed = try await host.fetchMatch(id: room.id)
            let ta = SupabaseTurnTransport(client: host.client, matchID: room.id)
            let tb = SupabaseTurnTransport(client: guest.client, matchID: room.id)
            let a = OnlineMatch(game: CupPong.self, mode: .online(matchID: room.id.uuidString),
                                participants: seatParticipants(localID: hostUid.uuidString, players: refreshed.seats(localUid: hostUid)),
                                log: try MoveLog<CupPong>.decoded(from: joined.log), transport: ta)
            let b = OnlineMatch(game: CupPong.self, mode: .online(matchID: room.id.uuidString),
                                participants: seatParticipants(localID: guestUid.uuidString, players: joined.seats(localUid: guestUid)),
                                log: try MoveLog<CupPong>.decoded(from: joined.log), transport: tb)
            a.startListening(); b.startListening()
            a.setOnScreen(true); b.setOnScreen(true)
            defer { a.stop(); b.stop() }
            try await waitForScreens { a.clock?.present[0] == true && b.clock?.present[1] == true && a.isLocalTurn }
            let deadline = ContinuousClock.now + .seconds(8)
            while !(ta.isSubscribed && tb.isSubscribed), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(100)) }
            // 양쪽이 한 번씩 짧게 던져 실제 바운드와 차례 이동도 네트워크로 검증한다.
            for mover in [a, b] {
                let other = mover === a ? b : a
                let played = await mover.play(.init(dx: 0, power: 0))
                #expect(played)
                let d = ContinuousClock.now + .seconds(10)
                while other.log.moves.count != mover.log.moves.count, ContinuousClock.now < d { try await Task.sleep(for: .milliseconds(50)) }
                #expect(other.log.moves.count == mover.log.moves.count)
                let simulation = try #require(mover.state.lastSimulation)
                #expect(simulation.events.contains { $0.kind == .tableBounce })
                #expect(simulation.landing.cup == nil)
                #expect(other.state.lastSimulation == simulation)
                #expect(other.isLocalTurn && !mover.isLocalTurn)
            }
            for (cup, shot) in CupPongMatchTests.winningShots.enumerated() {
                let ok = await a.play(shot)
                #expect(ok, "\(shot) 실패: \(a.lastTransportError ?? "")")
                let d = ContinuousClock.now + .seconds(10)
                while b.log.moves.count != a.log.moves.count, ContinuousClock.now < d { try await Task.sleep(for: .milliseconds(50)) }
                #expect(b.log.moves.count == a.log.moves.count, "상대에게 수가 가지 않았다")
                #expect(a.state.lastShot?.cup == cup && b.state.lastShot?.cup == cup)
                let simulation = try #require(a.state.lastSimulation)
                #expect(simulation.events.contains { $0.kind == .sunk(cup: cup) })
                #expect(b.state.lastSimulation == simulation)
            }
            #expect(a.outcome == .win(seat: 0) && b.outcome == .win(seat: 0))
            let final = try await host.fetchMatch(id: room.id)
            #expect(final.status == "finished" && final.winnerSeat == 0 && final.game == "cuppong")
            let replayed = try MoveLog<CupPong>.decoded(from: final.log)
            #expect(replayed == a.log && final.eventCount == 12)
            #expect(replayed.state.lastSimulation == a.state.lastSimulation)
            try await cleanUpRoom(host, id: room.id)
        } catch {
            try? await cleanUpRoom(host, id: room.id)
            throw error
        }
    }

    @Test("알까기는 첫 승리 뒤 맵을 바꾸고 두 번째 승리 후에만 매치 승자를 기록한다")
    func 알까기_한_판() async throws {
        let host = SupabaseService(client: makeClient())
        let guest = SupabaseService(client: makeClient())
        await host.signIn(); await guest.signIn()
        let hostUid = try #require(host.uid), guestUid = try #require(guest.uid)
        let room = try await host.createRoom(name: "A", game: "alkkagi", player: nil)
        do {
            #expect(try rulesVersion(in: room) == Alkkagi.rulesVersion)
            _ = try await guest.joinRoom(code: room.code, name: "B", game: "alkkagi", player: nil)
            let joined = try await openRoom(host: host, guest: guest, id: room.id)
            let refreshed = try await host.fetchMatch(id: room.id)
            let ta = SupabaseTurnTransport(client: host.client, matchID: room.id)
            let tb = SupabaseTurnTransport(client: guest.client, matchID: room.id)
            let a = OnlineMatch(game: Alkkagi.self, mode: .online(matchID: room.id.uuidString),
                                participants: seatParticipants(localID: hostUid.uuidString, players: refreshed.seats(localUid: hostUid)),
                                log: try MoveLog<Alkkagi>.decoded(from: joined.log), transport: ta)
            let b = OnlineMatch(game: Alkkagi.self, mode: .online(matchID: room.id.uuidString),
                                participants: seatParticipants(localID: guestUid.uuidString, players: joined.seats(localUid: guestUid)),
                                log: try MoveLog<Alkkagi>.decoded(from: joined.log), transport: tb)
            a.startListening(); b.startListening()
            a.setOnScreen(true); b.setOnScreen(true)
            defer { a.stop(); b.stop() }
            try await waitForScreens { a.clock?.present[0] == true && b.clock?.present[1] == true && a.isLocalTurn }
            let deadline = ContinuousClock.now + .seconds(8)
            while !(ta.isSubscribed && tb.isSubscribed), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(100)) }
            for (i, move) in AlkkagiMatchTests.winningMoves().enumerated() {
                // 다음 라운드 준비와 배치는 같은 좌석이 연속 진행할 수 있다.
                let mover = a.isLocalTurn ? a : b, other = a.isLocalTurn ? b : a
                let ok = await mover.play(move)
                #expect(ok, "\(i)번째 수 \(move) 실패: \(mover.lastTransportError ?? "")")
                let d = ContinuousClock.now + .seconds(10)
                while other.log.moves.count != mover.log.moves.count, ContinuousClock.now < d { try await Task.sleep(for: .milliseconds(50)) }
                #expect(other.log.moves.count == mover.log.moves.count, "상대에게 수가 가지 않았다")
                #expect(a.state.roundNumber == b.state.roundNumber && a.state.roundWins == b.state.roundWins)
                if i == 10 {
                    #expect(a.outcome == nil && b.outcome == nil && a.state.roundWins == [1, 0])
                    let firstRound = try await host.fetchMatch(id: room.id)
                    #expect(firstRound.status == "playing" && firstRound.winnerSeat == nil)
                    let saved = try MoveLog<Alkkagi>.decoded(from: firstRound.log)
                    #expect(saved.state.roundWins == [1, 0] && !saved.isFinished)
                }
                if move == .nextRound {
                    #expect(a.state.roundNumber == 2 && a.state.map == .cutCorners)
                    #expect(b.state.map == .cutCorners && a.state.phase == .setup && b.state.phase == .setup)
                }
            }
            #expect(a.outcome == .win(seat: 0) && b.outcome == .win(seat: 0))
            let final = try await host.fetchMatch(id: room.id)
            #expect(final.status == "finished" && final.winnerSeat == 0 && final.game == "alkkagi")
            let replayed = try MoveLog<Alkkagi>.decoded(from: final.log)
            #expect(replayed == a.log && replayed.state.roundWins == [2, 0])
            try await cleanUpRoom(host, id: room.id)
        } catch {
            try? await cleanUpRoom(host, id: room.id)
            throw error
        }
    }

    @Test("연결된 플레이어로만 방을 만들고 들어갈 수 있다")
    func 연결된_플레이어() async throws {
        let host = SupabaseService(client: makeClient())
        let guest = SupabaseService(client: makeClient())
        await host.signIn(); await guest.signIn()
        let hostPlayer = "T:" + UUID().uuidString.lowercased()
        let guestPlayer = "T:" + UUID().uuidString.lowercased()
        // 연결하지 않은 플레이어 문자열로는 방을 만들 수 없다
        await #expect(throws: (any Error).self) {
            _ = try await host.createRoom(name: "A", game: "omok", player: hostPlayer)
        }
        await host.upsertProfile(player: hostPlayer, name: "A")
        let room = try await host.createRoom(name: "A", game: "omok", player: hostPlayer)
        #expect(room.hostPlayer == hostPlayer)
        // 게스트도 연결하지 않으면 거부되고, 연결하면 들어간다
        await #expect(throws: (any Error).self) {
            _ = try await guest.joinRoom(code: room.code, name: "B", game: "omok", player: guestPlayer)
        }
        await guest.upsertProfile(player: guestPlayer, name: "B")
        let joined = try await guest.joinRoom(code: room.code, name: "B", game: "omok", player: guestPlayer)
        #expect(joined.guestPlayer == guestPlayer && joined.status == "playing")
        // 호스트는 연결된 플레이어 정책으로도 행을 읽는다
        let refreshed = try await host.fetchMatch(id: room.id)
        #expect(refreshed.guestPlayer == guestPlayer)
        try await cleanUpRoom(host, id: room.id)
    }
    @Test("진행 중인 시간 경기는 두 참가자의 새 방과 입장과 삭제를 막는다")
    func 한_번에_한_경기() async throws {
        let host = SupabaseService(client: makeClient()), guest = SupabaseService(client: makeClient())
        let third = SupabaseService(client: makeClient())
        await host.signIn(); await guest.signIn(); await third.signIn()
        let room = try await host.createRoom(name: "한 경기 A", game: "omok")
        let waiting = try await third.createRoom(name: "기다림", game: "yacht")
        _ = try await guest.joinRoom(code: room.code, name: "한 경기 B", game: "omok")
        for participant in [host, guest] {
            do { _ = try await participant.createRoom(name: "중복", game: "archery"); Issue.record("진행 중인데 방을 만들었다") }
            catch SupabaseService.ServiceError.matchInProgress { }
            do { _ = try await participant.joinRoom(code: waiting.code, name: "중복", game: "yacht"); Issue.record("진행 중인데 다른 방에 들어갔다") }
            catch SupabaseService.ServiceError.matchInProgress { }
            do { try await participant.deleteMatch(id: room.id); Issue.record("진행 중인 경기를 지웠다") }
            catch SupabaseService.ServiceError.cannotDelete { }
        }
        #expect(try await host.fetchMatch(id: room.id).status == "playing")
        try await third.deleteMatch(id: waiting.id)
        await third.reloadMatches()
        #expect(!third.myMatches.contains(where: { $0.id == waiting.id }))
        // 시간 경기는 익명 시험 계정의 기록으로 남긴다. 대기 방만 정리했다.
    }

}
