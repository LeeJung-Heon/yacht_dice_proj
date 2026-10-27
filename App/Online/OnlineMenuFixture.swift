import Foundation
import GameCore
import YachtCore

/// 명시한 UI 시험에서만 쓰는 로컬 목록. 로그인·방 생성·운영 조회를 하지 않는다.
struct OnlineMenuFixture {
    let uid: UUID
    var rows: [MatchRow]
    static func from(_ arguments: [String]) -> Self? {
        guard let index = arguments.firstIndex(of: "-fakeOnlineMenu"), arguments.indices.contains(index + 1) else { return nil }
        let scenario = arguments[index + 1], host = UUID(), now = Date()
        let active = scenario == "active", waiting = scenario == "waiting"
        let log = active ? try! MoveLog<Omok>(opening: .init(firstSeat: 0, seed: 1)).encoded()
                         : try! MatchLog(playerCount: 2).encoded()
        let clock = active ? MatchClock(phase: .play, actors: [0], limitMs: 30000,
                                       deadline: now.addingTimeInterval(18), present: [true, true], seen: [now, now], started: true) : nil
        return Self(uid: host, rows: [.init(id: UUID(), code: "123456", hostUid: host, guestUid: waiting ? nil : UUID(),
                                           hostName: "나", guestName: waiting ? nil : "상대", log: log, eventCount: 0,
                                           status: waiting ? "waiting" : "playing", totals: nil, turnSeat: waiting ? nil : 0,
                                           game: active ? "omok" : "yacht", clock: clock)])
    }
}
