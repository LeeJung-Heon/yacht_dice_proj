import Foundation
import GameCore

/// 한 발의 당김과 보조 표시 사용 여부를 함께 보관한다.
struct ArcheryAimSession {
    /// 상대에게는 조준 여부만 공유하고 예상점·각도·세기는 보내지 않는다.
    struct Live: Codable, Equatable { let aiming: Bool }
    var live: Live? { isDragging ? Live(aiming: true) : nil }

    let round: Int
    private(set) var markerShownThisShot: Bool
    private(set) var canceled = false
    private(set) var isDragging = false
    private(set) var translation = CGSize.zero
    private(set) var origin = CGPoint.zero
    private(set) var elapsed: TimeInterval = 0
    private var pullBeganAt: TimeInterval?
    private var allowsMarker = false

    init(round: Int, markerShownThisShot: Bool) {
        self.round = round; self.markerShownThisShot = markerShownThisShot
    }

    var markerVisible: Bool {
        isDragging && (round == 1 || (round == 2 && allowsMarker && elapsed < 1))
    }

    var shot: Archery.Shot {
        let length = hypot(translation.width, translation.height)
        return .init(yaw: Int((-translation.width * 4).rounded()),
                     pitch: Int((translation.height * 4).rounded()),
                     power: min(1000, Int((length / 150 * 1000).rounded())),
                     holdMillis: min(60_000, Int((max(0, elapsed) * 1000).rounded())))
    }

    // 제스처의 Date와 벽시계를 섞지 않고 입력·타이머·발사에 같은 단조 시계를 쓴다.
    mutating func begin(at point: CGPoint, time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard !isDragging, point.x.isFinite, point.y.isFinite, time.isFinite else { return }
        origin = point; pullBeganAt = nil; elapsed = 0; translation = .zero
        canceled = false; isDragging = true
        allowsMarker = !markerShownThisShot
        if round == 2 { markerShownThisShot = true }
    }

    mutating func drag(to point: CGPoint, time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard isDragging, point.x.isFinite, point.y.isFinite, time.isFinite else { return }
        let dx = point.x - origin.x, dy = point.y - origin.y
        let length = hypot(dx, dy)
        guard length.isFinite else { return }
        let scale = length > 150 ? 150 / length : 1
        translation = CGSize(width: dx * scale, height: dy * scale)
        if pullBeganAt == nil && length >= 14 { pullBeganAt = time }
        tick(time: time)
    }

    mutating func tick(time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard isDragging, time.isFinite else { return }
        elapsed = pullBeganAt.map { min(60, max(0, time - $0)) } ?? 0
    }

    mutating func end(time: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Archery.Shot? {
        guard isDragging else { return nil }
        tick(time: time)
        isDragging = false
        canceled = hypot(translation.width, translation.height) < 14
        return canceled ? nil : shot
    }

    mutating func cancel() {
        isDragging = false; canceled = true; translation = .zero
    }
}

/// 취소 뒤 메뉴를 거쳐 돌아와도 같은 발의 보조 표시를 되살리지 않는다.
struct ArcheryAimMemory {
    var defaults: UserDefaults = .standard
    private let key = "archery.usedMarkers"
    private func token(seed: UInt32, seat: Int) -> String { "\(seed).\(seat)" }
    func wasShown(seed: UInt32, turn: Int, seat: Int) -> Bool {
        let turns = defaults.dictionary(forKey: key) as? [String: Int] ?? [:]
        return (turns[token(seed: seed, seat: seat)] ?? -1) >= turn
    }
    func markShown(seed: UInt32, turn: Int, seat: Int) {
        var turns = defaults.dictionary(forKey: key) as? [String: Int] ?? [:]
        turns[token(seed: seed, seat: seat)] = turn
        defaults.set(turns, forKey: key)
    }
    func clear(seed: UInt32) {
        var turns = defaults.dictionary(forKey: key) as? [String: Int] ?? [:]
        for seat in 0..<2 { turns.removeValue(forKey: token(seed: seed, seat: seat)) }
        defaults.set(turns, forKey: key)
    }
}
