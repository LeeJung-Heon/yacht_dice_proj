import Foundation
import GameCore

/// 내가 서버에 올리는 것. 로그는 게임별 JSON 원문이라 전송은 게임을 모른다.
struct TurnPayload: Sendable, Equatable {
    let log: Data
    /// 로그 안의 수·이벤트 개수. 서버 `event_count`이며 상대는 이 값으로 새 것을 가린다.
    let eventCount: Int
    let hints: [ThrowHint]
    /// 다음에 둘 좌석. 끝났으면 nil. 바뀌면 서버가 그 좌석에게 푸시를 보낸다.
    let turnSeat: Int?
    /// 끝났을 때의 승자. 무승부나 진행 중이면 nil.
    let winnerSeat: Int?
    let finished: Bool
    /// 요트의 좌석별 총점. 서버가 시간으로 끝낼 때 동점이면 무승부로 적는 데 쓴다. 다른 게임은 nil.
    var totals: [Int]? = nil
    /// 3–4좌석 판에서 이 로그가 이어 붙는 서버 행의 사건 수. 있으면 서버 행의 `event_count`가 정확히 이 값이고 판이 진행 중일
    /// 때만 고친다 — 운전 기기가 바뀌는 사이 두 기기가 같은 사건을 다르게 써도 늦은 쪽이 먼저 걸린 역사를 덮지 못한다.
    /// 2좌석 판과 다른 게임은 nil이고, 지금처럼 서버의 사건 수가 더 작을 때만 고친다.
    var baseCount: Int? = nil
}

/// 3–4좌석 판에서 서버가 내 쓰기를 거절했다. 아직 모르는 빠짐을 지우려 했거나(`drops are fixed`) 내 좌석이 이미 빠졌다
/// (`seat dropped`). 오류로 보이지 않고 행을 다시 읽어 서버 기록을 따른다.
enum GroupWriteRejection: String, Error, Equatable {
    case dropsAreFixed = "drops are fixed"
    case seatDropped = "seat dropped"
    /// 서버 행의 사건 수가 내가 이어 붙인 수와 달라 아무 행도 바뀌지 않았다. 다른 기기가 먼저 썼으니 서버 기록을 다시 읽는다.
    case lostRace = "lost race"
}

/// 상대에게서 온 것.
struct RemoteUpdate: Sendable, Equatable {
    let log: Data
    let eventCount: Int
    let hints: [ThrowHint]
    /// 서버 행에서 읽은 것인가. 채널 브로드캐스트로 먼저 받은 로그는 서버가 거절했거나 경합에 진 쓰기일 수 있어 거짓이다.
    var confirmed = true
}

/// 게임 중에 보내는 이모지 반응. 저장하지 않으며 놓쳐도 판에 영향이 없다.
struct Reaction: Sendable, Equatable {
    let emoji: String
    /// 보낸 순간 보낸 사람 로그의 수·이벤트 개수. 배지를 지울 때를 두 화면이 같게 정한다.
    let eventCount: Int
    /// 보낸 좌석. 상대가 여럿인 3–4좌석 판에서만 싣고, 2좌석 판은 지금처럼 비워 둔다.
    var seat: Int? = nil
}

/// 확정 전의 손놀림 한 장. 저장하지 않으며 놓쳐도 판에 영향이 없다.
struct LiveFrame: Sendable, Equatable {
    /// 보낸 쪽 로그의 수·이벤트 개수. 받는 쪽은 자기 것과 같을 때만 그린다.
    let eventCount: Int
    /// 게임별 JSON. nil이면 손을 뗐다는 뜻이다.
    let state: Data?
}

/// 온라인 대전의 전송 계층. `GameSession`(요트)과 `OnlineMatch<G>`(그 외)가 같은 것을 쓴다.
protocol TurnTransport: Sendable {
    /// 로그를 올린다. 턴 도중·턴 끝·게임 끝을 payload의 turnSeat·finished가 구분한다.
    func publish(_ payload: TurnPayload) async throws
    func throwHand(_ hand: Hand) async throws -> OpeningStatus
    func chooseFirst(_ first: Bool) async throws -> OpeningStatus
    /// 3–4좌석 판에서 마지막에 남은 사람이 차례 방향을 고른다(1 시계, -1 반시계).
    func chooseDirection(_ clockwise: Bool) async throws -> OpeningStatus
    /// 3–4좌석 판에서 스스로 나간다(`leave_match`). 서버가 나를 빠짐으로 두고 나머지가 이어 둔다.
    func leaveMatch() async throws
    var openingStatus: AsyncStream<OpeningStatus> { get }
    func reportPresence(_ present: Bool) async
    func tick() async
    var clock: AsyncStream<ClockUpdate> { get }
    /// 서버 종료 뒤 보류 전송을 버리고 다음 전송을 거부한다.
    func cancelPendingSends()

    var incoming: AsyncStream<RemoteUpdate> { get }
    /// 채널에 함께 있는 참가자의 uid 집합. 기본은 빈 스트림.
    var presence: AsyncStream<Set<String>> { get }
    /// 채널이 구독된 상태인가. 기본은 빈 스트림(항상 연결된 것으로 본다).
    var connection: AsyncStream<Bool> { get }
    /// 서버 상태를 한 번 읽어 새 것이 있으면 `incoming`으로 흘린다.
    func refresh() async
    /// 확정 전의 손놀림을 상대에게 흘린다. 기본은 아무것도 하지 않는다.
    func sendLive(_ frame: LiveFrame) async
    /// 상대의 손놀림. 기본은 빈 스트림.
    var live: AsyncStream<LiveFrame> { get }
    /// 이모지 반응을 상대에게 보낸다. 기본은 아무것도 하지 않는다.
    func sendReaction(_ reaction: Reaction) async
    /// 상대의 이모지 반응. 기본은 빈 스트림.
    var reactions: AsyncStream<Reaction> { get }
}

extension TurnTransport {
    func reportPresence(_ present: Bool) async {}
    func tick() async {}
    var clock: AsyncStream<ClockUpdate> { AsyncStream { $0.finish() } }
    func cancelPendingSends() {}

    func throwHand(_ hand: Hand) async throws -> OpeningStatus { throw OpeningTransportError.unavailable }
    func chooseFirst(_ first: Bool) async throws -> OpeningStatus { throw OpeningTransportError.unavailable }
    func chooseDirection(_ clockwise: Bool) async throws -> OpeningStatus { throw OpeningTransportError.unavailable }
    func leaveMatch() async throws { throw OpeningTransportError.unavailable }
    var openingStatus: AsyncStream<OpeningStatus> { AsyncStream { $0.finish() } }

    var presence: AsyncStream<Set<String>> { AsyncStream { $0.finish() } }
    var connection: AsyncStream<Bool> { AsyncStream { $0.finish() } }
    func refresh() async {}
    func sendLive(_ frame: LiveFrame) async {}
    var live: AsyncStream<LiveFrame> { AsyncStream { $0.finish() } }
    func sendReaction(_ reaction: Reaction) async {}
    var reactions: AsyncStream<Reaction> { AsyncStream { $0.finish() } }
}

/// 같은 프로세스 안의 두 세션을 잇는다. 테스트와 디버깅용.
final class InMemoryTurnTransport: TurnTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let clockUpdates = MatchClockChannel()
    var clock: AsyncStream<ClockUpdate> { clockUpdates.stream }
    private var presenceReports: [Bool] = []
    private var ticks = 0
    private var leaves = 0
    private var leaveFailures = 0
    /// 토너먼트 대진 판을 스스로 나간 횟수(`leave_match`). 실패시킨 요청은 세지 않는다.
    var leaveCount: Int { lock.withLock { leaves } }
    /// 다음 `leaveMatch` `count`번을 통신 실패로 만든다.
    func failNextLeaves(_ count: Int) { lock.withLock { leaveFailures = count } }
    func leaveMatch() async throws {
        try lock.withLock {
            if leaveFailures > 0 {
                leaveFailures -= 1
                throw URLError(.notConnectedToInternet)
            }
            leaves += 1
        }
    }
    private var closed = false
    var reportedPresence: [Bool] { lock.withLock { presenceReports } }
    var tickCount: Int { lock.withLock { ticks } }
    var sendsClosed: Bool { lock.withLock { closed } }
    func reportPresence(_ present: Bool) async { lock.withLock { presenceReports.append(present) } }
    func tick() async { lock.withLock { ticks += 1 } }
    func emitClock(_ update: ClockUpdate) {
        if update.serverEnd != nil { cancelPendingSends() }
        clockUpdates.send(update)
    }
    func cancelPendingSends() { lock.withLock { closed = true } }
    private var referee: InMemoryOpeningReferee!
    private var seat = 0
    var openingStatus: AsyncStream<OpeningStatus> { referee.updates.stream }
    func throwHand(_ hand: Hand) async throws -> OpeningStatus { try referee.throwHand(hand, seat: seat) }
    func chooseFirst(_ first: Bool) async throws -> OpeningStatus { try referee.chooseFirst(first, seat: seat) }
    private weak var peer: InMemoryTurnTransport?
    private var continuation: AsyncStream<RemoteUpdate>.Continuation?
    private var presenceContinuation: AsyncStream<Set<String>>.Continuation?
    private var connectionContinuation: AsyncStream<Bool>.Continuation?
    private var liveContinuation: AsyncStream<LiveFrame>.Continuation?
    private var reactionContinuation: AsyncStream<Reaction>.Continuation?
    let incoming: AsyncStream<RemoteUpdate>
    let presence: AsyncStream<Set<String>>
    let connection: AsyncStream<Bool>
    let live: AsyncStream<LiveFrame>
    let reactions: AsyncStream<Reaction>
    private var _sent: [TurnPayload] = []
    private var _sentLive: [LiveFrame] = []
    private var _sentReactions: [Reaction] = []

    var sent: [TurnPayload] { lock.withLock { _sent } }
    var sentLive: [LiveFrame] { lock.withLock { _sentLive } }
    var sentReactions: [Reaction] { lock.withLock { _sentReactions } }
    var sentLogs: [Data] { sent.map(\.log) }
    var lastPayload: TurnPayload? { sent.last }

    private init() {
        var continuation: AsyncStream<RemoteUpdate>.Continuation!
        incoming = AsyncStream(bufferingPolicy: .unbounded) { continuation = $0 }
        self.continuation = continuation
        var presenceContinuation: AsyncStream<Set<String>>.Continuation!
        presence = AsyncStream(bufferingPolicy: .unbounded) { presenceContinuation = $0 }
        self.presenceContinuation = presenceContinuation
        var connectionContinuation: AsyncStream<Bool>.Continuation!
        connection = AsyncStream(bufferingPolicy: .bufferingNewest(1)) { connectionContinuation = $0 }
        self.connectionContinuation = connectionContinuation
        var liveContinuation: AsyncStream<LiveFrame>.Continuation!
        live = AsyncStream(bufferingPolicy: .unbounded) { liveContinuation = $0 }
        self.liveContinuation = liveContinuation
        var reactionContinuation: AsyncStream<Reaction>.Continuation!
        reactions = AsyncStream(bufferingPolicy: .unbounded) { reactionContinuation = $0 }
        self.reactionContinuation = reactionContinuation
    }

    static func pair(uidA: String = "a", uidB: String = "b", seed: UInt32? = nil) -> (InMemoryTurnTransport, InMemoryTurnTransport) {
        let a = InMemoryTurnTransport(), b = InMemoryTurnTransport()
        let referee = InMemoryOpeningReferee(seed: seed)
        a.referee = referee; b.referee = referee; b.seat = 1
        a.peer = b
        b.peer = a
        a.presenceContinuation?.yield([uidB])
        b.presenceContinuation?.yield([uidA])
        return (a, b)
    }

    func publish(_ payload: TurnPayload) async throws {
        try lock.withLock {
            guard !closed else { throw URLError(.cancelled) }
            _sent.append(payload)
        }
        peer?.continuation?.yield(RemoteUpdate(log: payload.log, eventCount: payload.eventCount, hints: payload.hints))
    }

    func sendLive(_ frame: LiveFrame) async {
        lock.withLock { _sentLive.append(frame) }
        peer?.liveContinuation?.yield(frame)
    }

    func sendReaction(_ reaction: Reaction) async {
        lock.withLock { _sentReactions.append(reaction) }
        peer?.reactionContinuation?.yield(reaction)
    }

    /// 테스트용: 이 쪽이 보는 채널 참가자를 바꾼다.
    func emitPresence(_ uids: Set<String>) { presenceContinuation?.yield(uids) }
    /// 테스트용: 이 쪽의 연결 상태를 바꾼다.
    func emitConnection(_ connected: Bool) { connectionContinuation?.yield(connected) }
    /// 테스트용: 서버가 판 행을 바꾼 것처럼 이 쪽에 갱신을 흘린다(서버가 패를 쥐는 맞고 대역).
    func emitIncoming(_ update: RemoteUpdate) { continuation?.yield(update) }
}
