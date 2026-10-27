import Foundation
import Testing
@testable import YachtDice

/// 서버 순수 함수와 다음 작업의 앱 디코더가 함께 쓰는 시계 예시다.
enum MatchClockFixture {
    static let json = Data(#"""
    {"phase":"play","actors":[0],"limitMs":30000,
     "deadline":"2026-01-01T00:00:30.000Z","leftMs":null,"turnMissed":false,
     "misses":[0,0],"present":[true,true],
     "seen":["2026-01-01T00:00:00Z","2026-01-01T00:00:00Z"],
     "awayUsedMs":[0,0],"awaySince":[null,null],"started":true,"end":null}
    """#.utf8)

    static func object(_ changes: [String: JSONValue] = [:]) throws -> [String: JSONValue] {
        try JSONDecoder().decode([String: JSONValue].self, from: json).merging(changes) { _, new in new }
    }
    static func time(_ seconds: Double) -> JSONValue {
        let date = Date(timeIntervalSince1970: 1_767_225_600 + seconds)
        return .string(date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true)))
    }
}

@Suite("서버 시계 모형")
struct MatchClockTests {
    private func seconds(_ value: Duration) -> Double { Double(value.components.seconds) + Double(value.components.attoseconds) / 1e18 }
    @Test func 예시와_왕복() throws {
        let clock = try JSONDecoder().decode(MatchClock.self, from: MatchClockFixture.json)
        #expect(clock.phase == .play && clock.actors == [0] && clock.limitMs == 30000)
        #expect(clock.present == [true, true] && clock.misses == [0, 0])
        #expect(clock.deadline?.timeIntervalSince1970 == 1_767_225_630)
        #expect(try JSONDecoder().decode(MatchClock.self, from: JSONEncoder().encode(clock)) == clock)
    }

    @Test func 서버가_3초_앞서면_마감이_3초_일찍_온다() {
        let now = Date()
        var time = ServerTime()
        time.observe(serverNow: now.addingTimeInterval(3), sentAt: now.addingTimeInterval(-0.05), receivedAt: now.addingTimeInterval(0.05))
        #expect(abs(seconds(time.offset) - 3) < 0.001)
        let left = seconds(ContinuousClock.now.duration(to: time.instant(for: now.addingTimeInterval(10))))
        #expect(abs(left - 6.95) < 0.15)
        // 더 느리고 엇나간 표본이 좋은 표본을 덮지 않는다.
        time.observe(serverNow: now.addingTimeInterval(100), sentAt: now.addingTimeInterval(-2), receivedAt: now.addingTimeInterval(2))
        #expect(abs(seconds(time.offset) - 3) < 0.001)
    }

    @Test func 잘못된_좌석_배열은_거절한다() throws {
        let raw = try MatchClockFixture.object(["present": .array([.bool(true)])])
        #expect(throws: (any Error).self) { try JSONDecoder().decode(MatchClock.self, from: JSONEncoder().encode(raw)) }
    }
}
