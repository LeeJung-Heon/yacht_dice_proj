import Foundation
import Testing
import GameCore
@testable import YachtDice

@Suite("여럿 가위바위보 세션") @MainActor
struct MultiOpeningSessionTests {
    /// 나(0)·주사위(1)·상대(2)·컴퓨터(3).
    static let seats = [
        GroupSeat(seat: 0, uid: UUID(), name: "나#0001", avatarStyle: 1, bot: nil, dropped: false, rank: nil),
        GroupSeat(seat: 1, uid: UUID(), name: "주사위#0042", avatarStyle: 2, bot: nil, dropped: false, rank: nil),
        GroupSeat(seat: 2, uid: UUID(), name: "상대#0007", avatarStyle: nil, bot: nil, dropped: false, rank: nil),
        GroupSeat(seat: 3, uid: nil, name: "컴퓨터 (보통)", avatarStyle: nil, bot: "normal", dropped: false, rank: nil),
    ]

    private func status(round: Int = 1, active: [Int] = [0, 1, 2, 3], thrown: [Bool] = [false, false, false, true],
                        lastHands: [Int?]? = nil, redo: String? = nil, chooser: Int? = nil,
                        firstSeat: Int? = nil, direction: Int? = nil) -> OpeningStatus {
        var s = OpeningStatus(round: round, thrown: thrown)
        s.active = active; s.lastHands = lastHands; s.redo = redo; s.chooser = chooser
        s.firstSeat = firstSeat; s.seed = firstSeat == nil ? nil : 7; s.direction = direction
        return s
    }

    private func present(_ s: OpeningStatus, me: Int? = 0) -> MultiOpeningPresentation {
        MultiOpeningSession.presentation(for: s, seats: Self.seats, localSeat: me)
    }

    @Test func 손을_내는_중에는_낸_사람만_표시하고_손은_숨긴다() {
        let p = present(status(thrown: [false, true, false, true]))
        #expect(p.phase == .throwing(round: 1))
        #expect(p.seats.map(\.thrown) == [false, true, false, true])
        #expect(p.seats.allSatisfy { $0.hand == nil && !$0.out })
        #expect(p.seats[0].isMe && p.seats[3].isBot && p.seats[1].name == "주사위#0042")
    }

    @Test func 손이_셋_다_나오면_직전_손과_다시_내는_까닭을_보인다() {
        let p = present(status(round: 2, thrown: [false, false, false, true], lastHands: [0, 1, 2, 0], redo: "allThree"))
        #expect(p.phase == .redo(.allThree))
        #expect(p.seats.map(\.hand) == [.rock, .paper, .scissors, .rock])
    }

    @Test func 이긴_사람끼리_다시_낼_때는_진_사람을_뺀다() {
        let p = present(status(round: 2, active: [1, 3], thrown: [false, false, false, true], lastHands: [1, 0, 1, 0]))
        #expect(p.phase == .narrowed(winners: [1, 3]))
        #expect(p.seats.map(\.out) == [true, false, true, false])
    }

    @Test func 사람이_다시_내기_시작하면_손을_내는_중으로_돌아간다() {
        let p = present(status(round: 2, active: [1, 3], thrown: [false, true, false, true], lastHands: [1, 0, 1, 0]))
        #expect(p.phase == .throwing(round: 2))
        #expect(p.seats[0].out && !p.seats[1].out)
    }

    @Test func 한_사람이_남으면_그_사람이_방향을_고른다() {
        let p = present(status(round: 3, active: [1, 3], thrown: [false, true, false, true], lastHands: [nil, 0, nil, 1], chooser: 1))
        #expect(p.phase == .choosingDirection(chooser: 1))
        #expect(p.seats[1].hand == .rock)
    }

    @Test func 방향이_정해지면_첫_차례부터의_순서다() {
        let clockwise = present(status(chooser: 2, firstSeat: 2, direction: 1))
        #expect(clockwise.phase == .decided(order: [2, 3, 0, 1]))
        let counter = present(status(chooser: 2, firstSeat: 2, direction: -1))
        #expect(counter.phase == .decided(order: [2, 1, 0, 3]))
    }

    /// 화면이 손 단추를 보이는 조건(`MultiOpeningView.canThrow`)과 같다.
    private func handsVisible(_ p: MultiOpeningPresentation) -> Bool {
        guard case .throwing = p.phase, let me = p.seats.first(where: \.isMe) else { return false }
        return !me.out && !me.thrown
    }

    @Test func 다시_내는_판에서도_내_손을_낼_수_있다() async throws {
        let transport = RecordingOpeningTransport()
        let session = MultiOpeningSession(seats: Self.seats, localSeat: 0, transport: transport, initial: status())
        #expect(handsVisible(session.presentation))
        // 모두 같은 손이라 2판을 다시 낸다. 직전 손과 까닭을 잠깐 보인 뒤 손을 고르게 한다.
        session.receive(status(round: 2, thrown: [false, false, false, true], lastHands: [0, 0, 0, 0], redo: "allSame"))
        #expect(session.presentation.phase == .redo(.allSame))
        #expect(session.canThrow)
        let deadline = ContinuousClock.now + .seconds(3)
        while !handsVisible(session.presentation), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        #expect(session.presentation.phase == .throwing(round: 2), "다시 내는 판에서 손 단추가 보이지 않는다")
        #expect(handsVisible(session.presentation))
        await session.throwHand(.paper)
        #expect(transport.hands == [.paper])
        // 이긴 사람끼리 다시 낼 때도 이긴 내가 손을 고른다.
        session.receive(status(round: 3, active: [0, 3], thrown: [false, false, false, true], lastHands: [1, 0, 0, 1]))
        #expect(session.presentation.phase == .narrowed(winners: [0, 3]))
        while !handsVisible(session.presentation), ContinuousClock.now < deadline + .seconds(3) {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(session.presentation.phase == .throwing(round: 3) && handsVisible(session.presentation))
    }

    @Test func 내가_고르면_방향을_서버에_보내고_active가_아니면_손을_낼_수_없다() async throws {
        let transport = RecordingOpeningTransport()
        let session = MultiOpeningSession(seats: Self.seats, localSeat: 1, transport: transport,
                                          initial: status(round: 3, active: [1], thrown: [false, true, false, false], chooser: 1))
        #expect(session.canChoose && !session.canThrow)
        await session.choose(clockwise: false)
        #expect(transport.directions == [false])
        let other = MultiOpeningSession(seats: Self.seats, localSeat: 0, transport: transport,
                                        initial: status(round: 2, active: [1, 3], thrown: [false, false, false, true]))
        #expect(!other.canThrow && !other.canChoose)
        let mine = MultiOpeningSession(seats: Self.seats, localSeat: 0, transport: transport, initial: status())
        #expect(mine.canThrow)
        await mine.throwHand(.paper)
        #expect(transport.hands == [.paper] && !mine.canThrow)
    }
}

/// 가위바위보 호출만 기록하는 전송.
final class RecordingOpeningTransport: TurnTransport, @unchecked Sendable {
    var hands: [Hand] = [], directions: [Bool] = []
    let incoming = AsyncStream<RemoteUpdate> { $0.finish() }
    func publish(_ payload: TurnPayload) async throws {}
    func throwHand(_ hand: Hand) async throws -> OpeningStatus {
        hands.append(hand)
        var s = OpeningStatus(round: 1, thrown: [true, false, false, true]); s.active = [0, 1, 2, 3]
        return s
    }
    func chooseDirection(_ clockwise: Bool) async throws -> OpeningStatus {
        directions.append(clockwise)
        var s = OpeningStatus(round: 3, thrown: [false, true, false, false]); s.active = [1]; s.chooser = 1
        s.firstSeat = 1; s.seed = 7; s.direction = clockwise ? 1 : -1
        return s
    }
}
