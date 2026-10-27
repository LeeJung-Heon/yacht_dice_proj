import Foundation

/// 가장 짧은 왕복의 가운데로 서버 시각을 맞춘 뒤 단조 시계에 고정한다.
/// 동기화 뒤 기기의 벽시계를 바꿔도 이미 받은 마감은 움직이지 않는다.
struct ServerTime: Sendable {
    private(set) var offset: Duration = .zero
    private var bestRoundTrip = Double.infinity
    var isSynchronized: Bool { bestRoundTrip.isFinite }
    private var serverAnchor = Date()
    private var instantAnchor = ContinuousClock.now

    mutating func observe(serverNow: Date, sentAt: Date, receivedAt: Date, receivedInstant: ContinuousClock.Instant = .now) {
        let roundTrip = receivedAt.timeIntervalSince(sentAt)
        guard roundTrip >= 0, roundTrip < bestRoundTrip else { return }
        bestRoundTrip = roundTrip
        let midpoint = sentAt.addingTimeInterval(roundTrip / 2)
        offset = .seconds(serverNow.timeIntervalSince(midpoint))
        serverAnchor = serverNow.addingTimeInterval(roundTrip / 2)
        instantAnchor = receivedInstant
    }
    func instant(for date: Date) -> ContinuousClock.Instant {
        instantAnchor + .seconds(date.timeIntervalSince(serverAnchor))
    }
}
