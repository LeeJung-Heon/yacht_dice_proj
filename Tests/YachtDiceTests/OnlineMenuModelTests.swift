import Foundation
import Testing
@testable import YachtDice

@Suite("온라인 메뉴 카드")
struct OnlineMenuModelTests {
    private let uid = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private func row(game: String = "yacht", status: String = "playing", timed: Bool = false) -> MatchRow {
        .init(id: UUID(), code: "123456", hostUid: uid, guestUid: UUID(), hostName: "나", guestName: "상대",
              log: Data("{}".utf8), eventCount: 0, status: status, totals: nil, game: game,
              clock: timed ? MatchClock() : nil)
    }
    @Test func 진행_중인_시간_경기는_다른_게임_메뉴에서도_돌아가기_하나만_보인다() {
        let active = row(game: "omok", timed: true)
        let old = row(), waiting = row(status: "waiting")
        #expect(onlineMenuCards(matches: [old, waiting, active], game: .yacht, uid: uid) == [.resume(active)])
        #expect(onlineMenuCards(matches: [active], game: .omok, uid: uid) == [.resume(active)])
    }
    @Test func 이전_방은_목록과_휴지통을_유지한다() {
        let legacy = row()
        #expect(onlineMenuCards(matches: [legacy], game: .yacht, uid: uid) == [.create, .join, .match(legacy, canDelete: true)])
    }
    @Test func 기다리는_방과_무효와_끝난_경기는_새_경기를_막지_않는다() {
        let waiting = row(status: "waiting"), void = row(status: "abandoned", timed: true), finished = row(status: "finished", timed: true)
        #expect(onlineMenuCards(matches: [waiting, void, finished], game: .yacht, uid: uid) == [.create, .join, .match(void, canDelete: true)])
    }
    @Test func 다른_사람의_경기는_돌아가기나_목록에_넣지_않는다() {
        var foreign = row(timed: true); foreign.hostUid = UUID()
        #expect(onlineMenuCards(matches: [foreign], game: .yacht, uid: uid) == [.create, .join])
        foreign.guestUid = uid
        #expect(onlineMenuCards(matches: [foreign], game: .yacht, uid: uid) == [.resume(foreign)])
    }
    @Test @MainActor func 여럿_판에_앉아_있으면_방장이_아니어도_돌아가기로_보인다() throws {
        // samples/play.json의 진행 중 4좌석 판. 좌석 2는 방장·손님 칸에 없다.
        let play = try JSONDecoder().decode(MatchRow.self, from: Data(GroupMatchSampleTests.play.utf8))
        let me = try #require(play.seatUids[2])
        #expect(onlineMenuCards(matches: [play], game: .yacht, uid: me) == [.resume(play)])
        #expect(onlineMenuCards(matches: [play], game: .yacht, uid: UUID()) == [.create, .join], "앉지 않은 판을 보였다")
    }
    @Test func 다른_게임의_이전_방은_현재_목록에_넣지_않는다() {
        #expect(onlineMenuCards(matches: [row(game: "omok")], game: .yacht, uid: uid) == [.create, .join])
    }
}
