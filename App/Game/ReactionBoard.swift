import Foundation
import Observation

/// 게임 중 이모지 반응의 판정·빈도·표시 상태. 요트의 `GameSession`, 오목·컵퐁·알까기·활쏘기의 `OnlineMatch`, 맞고·섯다·뱀주사위의
/// 온라인 세션이 사람 상대가 있을 때만 하나씩 들고, 화면은 떠오르는 반응과 명패 배지를 여기서 읽는다. 반응은 저장하지 않으며
/// 놓쳐도 판에 영향이 없다.
@MainActor
@Observable
final class ReactionBoard {
    struct Burst: Identifiable, Equatable {
        let id: UUID
        let emoji: String
        let seat: Int
    }

    /// 명패에 남는 배지. 보낸 순간의 수를 들어, 그 수 뒤에 차례가 바뀌면 사라진다.
    struct Badge: Equatable {
        let emoji: String
        let eventCount: Int
    }

    /// 이보다 긴 글자는 이모지 하나로 보지 않는다. 가장 긴 가족 조합도 이 안에 든다.
    static let maxBytes = 64
    /// 보내기 간격. 화면을 덮는 물결이 한 번에 하나만 오르게 한다.
    static let defaultCooldown: Duration = .seconds(3)
    /// 떠오름이 남는 시간. 물결의 마지막 이모지가 화면 위로 사라질 때까지다.
    static let defaultBurstDuration: Duration = .milliseconds(3300)

    let localSeat: Int
    /// 원격 좌석들. 2좌석 판은 하나, 3–4좌석 판은 다른 사람 좌석 모두다(컴퓨터 좌석은 반응을 보내지 않는다).
    let remoteSeats: [Int]
    /// 원격 좌석의 표시 이름. VoiceOver 알림에 쓴다.
    let remoteNames: [Int: String]
    /// 첫 원격 좌석. 2좌석 판의 상대다.
    var remoteSeat: Int { remoteSeats[0] }
    var remoteName: String { remoteNames[remoteSeat] ?? "" }
    /// 지금 떠오르는 반응. 정한 시간이 지나면 빠진다.
    private(set) var bursts: [Burst] = []
    /// 좌석별 배지.
    private(set) var badges: [Int: Badge] = [:]
    /// 마지막으로 보낸 뒤 간격이 지났는가. 화면은 거짓이면 단추를 잠근다.
    private(set) var canSend = true

    private let transport: any TurnTransport
    private let cooldown: Duration
    private let burstDuration: Duration
    private var listenTask: Task<Void, Never>?
    /// 같은 사람이 간격 안에 보낸 둘째를 거르려고 좌석별로 마지막으로 받은 때를 든다.
    private var lastReceived: [Int: ContinuousClock.Instant] = [:]
    private var hasNotedTurn = false
    private var currentTurn: Int?
    /// 마지막으로 차례가 바뀐 수. 이보다 앞선 수에서 보낸 배지는 이미 지난 차례의 것이다.
    private var turnChangedAt = Int.min

    init(localSeat: Int, remoteSeats: [Int: String], transport: any TurnTransport,
         cooldown: Duration = ReactionBoard.defaultCooldown, burstDuration: Duration = ReactionBoard.defaultBurstDuration) {
        precondition(!remoteSeats.isEmpty, "반응을 주고받을 원격 좌석이 없다")
        self.localSeat = localSeat
        self.remoteSeats = remoteSeats.keys.sorted()
        self.remoteNames = remoteSeats
        self.transport = transport
        self.cooldown = cooldown
        self.burstDuration = burstDuration
    }

    convenience init(localSeat: Int, remoteSeat: Int, remoteName: String, transport: any TurnTransport,
                     cooldown: Duration = ReactionBoard.defaultCooldown, burstDuration: Duration = ReactionBoard.defaultBurstDuration) {
        self.init(localSeat: localSeat, remoteSeats: [remoteSeat: remoteName], transport: transport,
                  cooldown: cooldown, burstDuration: burstDuration)
    }

    /// 그 좌석이 원격 좌석이면 표시 이름.
    func name(for seat: Int) -> String? { remoteNames[seat] }

    /// 이모지 하나만 참이다. 보내는 쪽과 받는 쪽이 같은 판정을 써서 이 통로로 글자가 오가지 않는다.
    /// 첫 스칼라가 이모지로 그려지는 것이어야 하고(글자 뒤에 피부색이나 결합 부호를 붙인 것은 거짓), 나머지 스칼라도 이모지·연결자·
    /// 이모지 표시 선택자·키캡·태그뿐이어야 한다. 국기는 지역 표시 문자 둘, 키캡은 숫자·#·*로 시작해 키캡으로 끝나야 한다.
    /// 길이는 바이트를 먼저 보아, 크게 꾸민 문자열이 글자 수 세기에 시간을 쓰게 하지 않는다.
    static func isSingleEmoji(_ text: String) -> Bool {
        guard text.utf8.count <= maxBytes, text.count == 1, let character = text.first else { return false }
        let scalars = Array(character.unicodeScalars)
        let first = scalars[0], second = scalars.count > 1 ? scalars[1] : nil
        func isRegional(_ scalar: Unicode.Scalar) -> Bool { (0x1F1E6...0x1F1FF).contains(scalar.value) }
        if isRegional(first) { return scalars.count == 2 && isRegional(scalars[1]) }
        if "0123456789#*".unicodeScalars.contains(first) { return scalars.last == "\u{20E3}" }
        let properties = first.properties
        guard properties.isEmojiPresentation
                || (properties.isEmoji && second == "\u{FE0F}")
                || (properties.isEmojiModifierBase && second?.properties.isEmojiModifier == true) else { return false }
        return scalars.allSatisfy {
            $0.properties.isEmoji || $0 == "\u{200D}" || $0 == "\u{FE0F}" || $0 == "\u{20E3}" || (0xE0020...0xE007F).contains($0.value)
        }
    }

    /// 명패에 그릴 배지. 그 좌석의 반응이 아직 떠오르는 중이면 숨겨, 떠오름이 끝난 뒤에 배지가 남는 순서를 지킨다.
    func badge(for seat: Int) -> Badge? {
        bursts.contains { $0.seat == seat } ? nil : badges[seat]
    }

    /// 판정과 간격을 통과하면 상대에게 보내고 내 좌석으로 띄운다.
    @discardableResult
    func send(_ text: String, eventCount: Int) -> Bool {
        guard canSend, Self.isSingleEmoji(text) else { return false }
        canSend = false
        let cooldown = cooldown
        Task { [weak self] in
            try? await Task.sleep(for: cooldown)
            self?.canSend = true
        }
        show(text, seat: localSeat, eventCount: eventCount)
        // 상대가 하나면 받는 쪽이 보낸 좌석을 알므로 지금처럼 좌석을 싣지 않는다.
        let transport = transport
        let reaction = Reaction(emoji: text, eventCount: eventCount, seat: remoteSeats.count > 1 ? localSeat : nil)
        Task { await transport.sendReaction(reaction) }
        return true
    }

    /// 받기 루프를 연다. 세션의 `startListening()`이 부른다.
    func start() {
        guard listenTask == nil else { return }
        let reactions = transport.reactions
        listenTask = Task { [weak self] in
            for await reaction in reactions {
                if Task.isCancelled { return }
                self?.receive(reaction)
            }
        }
    }

    func stop() {
        listenTask?.cancel()
        listenTask = nil
    }

    /// 세션이 로그나 보이는 상태를 바꿀 때마다 지금 차례와 수를 알린다. 차례가 바뀌면 그 수 전에 보낸 배지를 지운다.
    /// 끝난 판은 차례가 nil이라 더 바뀌지 않으므로, 끝난 뒤의 배지는 다음 이모지로만 바뀐다.
    func noteTurn(_ seat: Int?, eventCount: Int) {
        defer { hasNotedTurn = true; currentTurn = seat }
        guard hasNotedTurn else {
            turnChangedAt = eventCount
            return
        }
        guard seat != currentTurn else { return }
        turnChangedAt = eventCount
        badges = badges.filter { $0.value.eventCount >= eventCount }
    }

    /// 차례보다 긴 단위로 배지를 지우는 게임이 `noteTurn` 대신 쓴다. 섯다는 베팅마다 차례가 바뀌어 차례로 지우면 배지가 곧
    /// 사라지므로, 손 번호가 바뀔 때 그 전에 보낸 배지를 지운다. 한 판에서 `noteTurn`과 섞어 쓰지 않는다.
    func noteHand(_ number: Int?, eventCount: Int) { noteTurn(number, eventCount: eventCount) }

    private func receive(_ reaction: Reaction) {
        guard Self.isSingleEmoji(reaction.emoji) else { return }
        // 상대가 여럿이면 실린 좌석이 원격 좌석일 때만 받는다. 상대가 하나면 좌석이 없어도 그 상대다.
        let seat: Int
        if let claimed = reaction.seat, remoteSeats.contains(claimed) { seat = claimed }
        else if remoteSeats.count == 1, reaction.seat == nil || reaction.seat == remoteSeat { seat = remoteSeat }
        else { return }
        let now = ContinuousClock.now
        // 받는 쪽은 간격의 2/3만 본다. 간격을 지켜 보낸 둘이 망이 흔들려 조금 가깝게 닿아도 버리지 않는다.
        if let last = lastReceived[seat], now - last < cooldown * 2 / 3 { return }
        lastReceived[seat] = now
        show(reaction.emoji, seat: seat, eventCount: reaction.eventCount)
    }

    private func show(_ emoji: String, seat: Int, eventCount: Int) {
        let burst = Burst(id: UUID(), emoji: emoji, seat: seat)
        bursts.append(burst)
        // 이미 지난 차례에 보낸 것이면 떠오르기만 하고 배지는 남기지 않는다.
        if eventCount >= turnChangedAt { badges[seat] = Badge(emoji: emoji, eventCount: eventCount) }
        let duration = burstDuration
        Task { [weak self] in
            try? await Task.sleep(for: duration)
            self?.bursts.removeAll { $0.id == burst.id }
        }
    }
}
