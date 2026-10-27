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
