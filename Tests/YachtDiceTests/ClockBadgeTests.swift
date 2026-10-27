import Foundation
import Testing
@testable import YachtDice

@Suite("시계 표시와 종료 문구")
struct ClockBadgeTests {
    @Test func 비율과_마지막_10초와_접근성_초를_계산한다() {
        let now = ContinuousClock.now
        func state(_ seconds: Double) -> ClockBadgeState {
            .init(countdown: .init(deadline: now + .seconds(seconds), total: .seconds(30)), now: now)
        }
        #expect(state(30).fraction == 1)
        #expect(state(15).fraction == 0.5)
        #expect(!state(10.1).urgent && state(10).urgent)
        #expect(state(9.1).remainingSeconds == 10)
        #expect(state(-1).fraction == 0 && state(-1).remainingSeconds == 0)
        #expect(state(40).fraction == 1)
    }

    @Test func 남은_몫은_1분_이하에서만_글자를_쓴다() {
        let now = ContinuousClock.now
        func label(_ seconds: Double) -> String? {
            ClockBadgeState(countdown: .init(deadline: now + .seconds(seconds), total: .seconds(300)), now: now).awayText
        }
        #expect(label(60.1) == nil)
        #expect(label(60) == "1:00")
        #expect(label(59) == "0:59")
        #expect(label(0) == "0:00")
    }

    @Test func 끝난_까닭은_내_좌석과_서버_판정을_따른다() {
        #expect(ServerEnd(reason: .timeout, winnerSeat: 1).message(localSeat: 0) == "시간 초과로 졌다")
        #expect(ServerEnd(reason: .timeout, winnerSeat: 1).message(localSeat: 1) == "상대가 시간을 넘겨 이겼다")
        #expect(ServerEnd(reason: .away, winnerSeat: 1).message(localSeat: 1) == "상대가 돌아오지 않아 이겼다")
        #expect(ServerEnd(reason: .away, winnerSeat: 1).message(localSeat: 0) == "돌아오지 않아 졌다")
        let void = ServerEnd(reason: .void, winnerSeat: nil)
        #expect(void.message(localSeat: 0) == "무효가 된 경기다")
        #expect(void.title(localSeat: 0) == "무효")
        #expect(ServerEnd(reason: .timeout, winnerSeat: 1).title(localSeat: 0) == "패배")
    }

    @Test func 서버가_끝낸_동점은_무승부다() {
        for reason in [MatchClock.Reason.timeout, .away] {
            let draw = ServerEnd(reason: reason, winnerSeat: nil)
            #expect(draw.isDraw)
            #expect(draw.title(localSeat: 0) == "무승부")
            #expect(draw.message(localSeat: 1) == "점수가 같은 채 끝나 비겼다")
        }
        #expect(!ServerEnd(reason: .void, winnerSeat: nil).isDraw)
    }
}
