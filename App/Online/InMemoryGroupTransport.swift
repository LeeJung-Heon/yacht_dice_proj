import Foundation
import GameCore
import YachtCore

/// 같은 프로세스의 3–4 기기를 서버 한 곳으로 잇는다. 시험과 고정 화면용이다.
///
/// 서버처럼 행의 `event_count`가 쓰기가 이어 붙인 수(`baseCount`)와 같고 판이 진행 중일 때만 로그를 받고(아니면 경합에 진 것으로
/// 알린다. `baseCount`가 없는 옛 쓰기는 보낼 값보다 작을 때만 받고 아니면 아무 일 없이 성공한다), 서버가 적은 선공·빠짐을
/// 바꾸는 쓰기와 빠진 좌석의 쓰기는 거절하며, 받은 로그를 다른 기기에 흘린다. 빠짐은 서버가 로그에 `{seat, at}`을 더해
/// 모든 기기에 흘린다. 실제 서버의 빠른 길(채널 브로드캐스트)은 거절된 쓰기도 흘리지만 여기서는 받아 들인 쓰기만 흘린다.
final class InMemoryGroupHub: @unchecked Sendable {
    private struct Weak { weak var transport: InMemoryGroupTransport? }
    private let lock = NSLock()
    private var rowLog: Data
    private var rowCount: Int
    private var rowHints: [ThrowHint] = []
    private var dropped: Set<Int> = []
    private var devices: [Int: Weak] = [:]
    private var _rejections: [String] = []
    private var _leaves: [Int] = []
    private var _writers: [(seat: Int, eventCount: Int)] = []
    private var _rewrites = 0
    private var _lostRaces = 0
    private var finished = false
    private var muted: Set<Int> = []
    let openingUpdates: OpeningStatusChannel

    init(log: MatchLog, opening: OpeningStatus? = nil) throws {
        rowLog = try log.encoded()
        rowCount = log.events.count
        openingUpdates = OpeningStatusChannel(opening)
    }

    /// 서버 행의 로그.
    var log: MatchLog? { try? MatchLog.decoded(from: lock.withLock { rowLog }) }
    var eventCount: Int { lock.withLock { rowCount } }
    /// 거절한 쓰기의 까닭.
    var rejections: [String] { lock.withLock { _rejections } }
    /// `leave_match`를 부른 좌석.
    var leaves: [Int] { lock.withLock { _leaves } }
    /// 받아 들인 쓰기마다 쓴 좌석과 그 뒤의 사건 수.
    var writers: [(seat: Int, eventCount: Int)] { lock.withLock { _writers } }
    /// 받아 들인 쓰기가 이미 있던 사건을 다른 사건으로 바꾼 횟수. 서버의 역사는 뒤에 이어 붙기만 해야 한다.
    var rewrites: Int { lock.withLock { _rewrites } }
    /// 사건 수가 맞지 않아 걸리지 않은 쓰기의 수.
    var lostRaces: Int { lock.withLock { _lostRaces } }
    /// 끝난 판으로 적혔는가(`status = 'finished'`).
    var isFinished: Bool { lock.withLock { finished } }

    /// 그 기기에 아무것도 전하지 않는다(브로드캐스트·다시 읽기 모두). 망이 늦은 기기를 흉내 낸다.
    func mute(seat: Int) { lock.withLock { _ = muted.insert(seat) } }
    func unmute(seat: Int) { lock.withLock { _ = muted.remove(seat) } }

    func transport(seat: Int) -> InMemoryGroupTransport {
        let transport = InMemoryGroupTransport(hub: self, seat: seat)
        lock.withLock { devices[seat] = Weak(transport: transport) }
        return transport
    }

    private func allDevices(except seat: Int? = nil) -> [InMemoryGroupTransport] {
        devices.filter { $0.key != seat && !muted.contains($0.key) }.sorted { $0.key < $1.key }.compactMap(\.value.transport)
    }

    private static func object(_ data: Data) throws -> [String: JSONValue] {
        try JSONDecoder().decode([String: JSONValue].self, from: data)
    }

    func write(_ payload: TurnPayload, from seat: Int) throws {
        let (others, update): ([InMemoryGroupTransport], RemoteUpdate?) = try lock.withLock {
            if let base = payload.baseCount {
                guard base == rowCount, !finished else { _lostRaces += 1; throw GroupWriteRejection.lostRace }
            } else {
                guard payload.eventCount > rowCount else { return ([], nil) }
            }
            func reject(_ reason: String) -> any Error {
                _rejections.append(reason)
                return GroupWriteRejection(rawValue: reason) ?? URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: reason])
            }
            guard !dropped.contains(seat) else { throw reject(GroupWriteRejection.seatDropped.rawValue) }
            let old = try Self.object(rowLog), new = try Self.object(payload.log)
            guard old["opening"] == new["opening"] else { throw reject("opening is fixed") }
            guard (old["drops"] ?? .array([])) == (new["drops"] ?? .array([])) else { throw reject(GroupWriteRejection.dropsAreFixed.rawValue) }
            if case .array(let before)? = old["events"], case .array(let after)? = new["events"],
               Array(after.prefix(before.count)) != before { _rewrites += 1 }
            rowLog = payload.log; rowCount = payload.eventCount; rowHints = payload.hints
            if payload.finished { finished = true }
            _writers.append((seat, payload.eventCount))
            return (allDevices(except: seat), RemoteUpdate(log: rowLog, eventCount: rowCount, hints: rowHints))
        }
        if let update { for device in others { device.deliver(update) } }
    }

    /// 서버가 그 좌석을 빼고 지금 사건 수를 `at`으로 로그에 적는다. `notify`가 거짓이면 기기가 다시 읽을 때까지 알리지 않는다.
    func drop(seat: Int, notify: Bool = true) {
        let (all, update): ([InMemoryGroupTransport], RemoteUpdate?) = lock.withLock {
            guard !dropped.contains(seat), var object = try? Self.object(rowLog) else { return ([], nil) }
            dropped.insert(seat)
            var drops: [JSONValue] = if case .array(let list)? = object["drops"] { list } else { [] }
            drops.append(.object(["seat": .number(Double(seat)), "at": .number(Double(rowCount))]))
            object["drops"] = .array(drops)
            guard let data = try? JSONEncoder().encode(object) else { return ([], nil) }
            rowLog = data
            return (notify ? allDevices() : [], RemoteUpdate(log: rowLog, eventCount: rowCount, hints: rowHints))
        }
        if let update { for device in all { device.deliver(update) } }
    }

    /// 서버가 가위바위보 끝에 선공·방향을 로그에 적고 공개 상태를 알린다.
    func open(_ opening: MatchLog.Opening, status: OpeningStatus) {
        let (all, update): ([InMemoryGroupTransport], RemoteUpdate?) = lock.withLock {
            guard var object = try? Self.object(rowLog), let header = try? JSONEncoder().encode(opening),
                  let value = try? JSONDecoder().decode(JSONValue.self, from: header) else { return ([], nil) }
            object["opening"] = value
            guard let data = try? JSONEncoder().encode(object) else { return ([], nil) }
            rowLog = data
            return (allDevices(), RemoteUpdate(log: rowLog, eventCount: rowCount, hints: rowHints))
        }
        openingUpdates.send(status)
        if let update { for device in all { device.deliver(update) } }
    }

    func emitClock(_ update: ClockUpdate) {
        for device in lock.withLock({ allDevices() }) { device.emitClock(update) }
    }

    func refresh(_ seat: Int) {
        let (device, update) = lock.withLock {
            (muted.contains(seat) ? nil : devices[seat]?.transport, RemoteUpdate(log: rowLog, eventCount: rowCount, hints: rowHints))
        }
        device?.deliver(update)
    }

    func broadcast(_ reaction: Reaction, from seat: Int) {
        for device in lock.withLock({ allDevices(except: seat) }) { device.receive(reaction) }
    }

    func leave(_ seat: Int) {
        lock.withLock { _leaves.append(seat) }
        drop(seat: seat)
    }
}

/// `InMemoryGroupHub`에 붙은 기기 하나.
final class InMemoryGroupTransport: TurnTransport, @unchecked Sendable {
    let seat: Int
    private let hub: InMemoryGroupHub
    private let lock = NSLock()
    private let clockUpdates = MatchClockChannel()
    private var continuation: AsyncStream<RemoteUpdate>.Continuation?
    private var reactionContinuation: AsyncStream<Reaction>.Continuation?
    private var _sent: [TurnPayload] = []
    private var presenceReports: [Bool] = []
    private var closed = false
    let incoming: AsyncStream<RemoteUpdate>
    let reactions: AsyncStream<Reaction>

    var clock: AsyncStream<ClockUpdate> { clockUpdates.stream }
    var openingStatus: AsyncStream<OpeningStatus> { hub.openingUpdates.stream }
    /// 이 기기가 받아 들여진 쓰기와 상관없이 보내려 한 것.
    var sent: [TurnPayload] { lock.withLock { _sent } }
    var reportedPresence: [Bool] { lock.withLock { presenceReports } }

    init(hub: InMemoryGroupHub, seat: Int) {
        self.hub = hub; self.seat = seat
        var continuation: AsyncStream<RemoteUpdate>.Continuation!
        incoming = AsyncStream(bufferingPolicy: .unbounded) { continuation = $0 }
        self.continuation = continuation
        var reactionContinuation: AsyncStream<Reaction>.Continuation!
        reactions = AsyncStream(bufferingPolicy: .unbounded) { reactionContinuation = $0 }
        self.reactionContinuation = reactionContinuation
    }

    func publish(_ payload: TurnPayload) async throws {
        try lock.withLock {
            guard !closed else { throw URLError(.cancelled) }
            _sent.append(payload)
        }
        try hub.write(payload, from: seat)
    }

    func refresh() async { hub.refresh(seat) }
    func reportPresence(_ present: Bool) async { lock.withLock { presenceReports.append(present) } }
    func cancelPendingSends() { lock.withLock { closed = true } }
    func sendReaction(_ reaction: Reaction) async { hub.broadcast(reaction, from: seat) }
    func leaveMatch() async throws { hub.leave(seat) }

    func deliver(_ update: RemoteUpdate) { continuation?.yield(update) }
    func receive(_ reaction: Reaction) { reactionContinuation?.yield(reaction) }
    func emitClock(_ update: ClockUpdate) {
        if update.serverEnd != nil { cancelPendingSends() }
        clockUpdates.send(update)
    }
}
