import Foundation
import GameCore

/// 기기 안 3–4좌석 가위바위보 심판(컴퓨터 대전 섯다). 서버 `group_rps_settle`·`group_rps_choose`(20261103)와 같은 판정이다:
/// 모두 같거나(`allSame`) 셋이 다 나오면(`allThree`) 다시 내고, 이긴 손이 여럿이면 그 좌석만 다시 내며, 하나 남으면 그 사람이 방향을
/// 고르고 그 사람이 컴퓨터면 시계 방향이다. 컴퓨터는 판이 열리자마자 낸다. 사람은 좌석 0이고, 가위바위보 밖의 전송은 쓰지 않는다.
final class LocalGroupOpeningTransport: TurnTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var status: OpeningStatus
    private var hands: [Int: Hand] = [:]
    private let bots: Set<Int>
    private let botHand: @Sendable (_ round: Int, _ seat: Int) -> Hand
    private let localSeat = 0

    init(seats: Int, bots: Set<Int>,
         hands: @escaping @Sendable (_ round: Int, _ seat: Int) -> Hand = { _, _ in Hand.allCases.randomElement()! }) {
        var initial = OpeningStatus(round: 1, thrown: Array(repeating: false, count: seats))
        initial.active = Array(0..<seats)
        status = initial
        self.bots = bots
        botHand = hands
        settle()
    }

    /// 지금의 공개 상태(컴퓨터 손은 이미 냈다).
    var current: OpeningStatus { lock.withLock { status } }

    func throwHand(_ hand: Hand) async throws -> OpeningStatus {
        lock.withLock {
            guard status.firstSeat == nil, status.chooser == nil, (status.active ?? []).contains(localSeat),
                  status.thrown.indices.contains(localSeat), !status.thrown[localSeat] else { return status }
            hands[localSeat] = hand
            status.thrown[localSeat] = true
            settle()
            return status
        }
    }

    func chooseDirection(_ clockwise: Bool) async throws -> OpeningStatus {
        lock.withLock {
            guard status.firstSeat == nil, status.chooser == localSeat else { return status }
            decide(clockwise: clockwise)
            return status
        }
    }

    func publish(_ payload: TurnPayload) async throws {}
    var incoming: AsyncStream<RemoteUpdate> { AsyncStream { $0.finish() } }

    /// 아직 안 낸 컴퓨터의 손을 넣고, 이번 판의 모두가 냈으면 판정한다(잠금 안에서 부른다).
    private func settle() {
        var guardCount = 0
        while guardCount < 50, status.chooser == nil, status.firstSeat == nil {
            guardCount += 1
            let round = status.round
            let active = (status.active ?? []).sorted()
            for seat in active where bots.contains(seat) && !status.thrown[seat] {
                hands[seat] = botHand(round, seat)
                status.thrown[seat] = true
            }
            guard active.allSatisfy({ status.thrown[$0] }) else { break }
            let shown = active.compactMap { hands[$0]?.rawValue }
            status.lastHands = (0..<status.thrown.count).map { active.contains($0) ? hands[$0]?.rawValue : nil }
            let distinct = Set(shown).count
            let fresh = Array(repeating: false, count: status.thrown.count)
            if distinct != 2 {
                status.round = round + 1
                status.redo = distinct == 1 ? "allSame" : "allThree"
                status.thrown = fresh
            } else {
                // 이긴 손: a가 b를 이기면 (a − b + 3) % 3 = 1이다(바위 0, 보 1, 가위 2).
                let win = shown.first { h in shown.contains { (h - $0 + 3) % 3 == 1 } }
                let winners = active.filter { hands[$0]?.rawValue == win }
                if winners.count == 1 {
                    status.redo = nil
                    status.chooser = winners[0]
                } else {
                    status.round = round + 1
                    status.redo = nil
                    status.active = winners
                    status.thrown = fresh
                }
            }
            hands = [:]
        }
        if let chooser = status.chooser, status.firstSeat == nil, bots.contains(chooser) { decide(clockwise: true) }
    }

    private func decide(clockwise: Bool) {
        status.firstSeat = status.chooser
        status.seed = UInt32.random(in: .min ... .max)
        status.direction = clockwise ? 1 : -1
    }
}
