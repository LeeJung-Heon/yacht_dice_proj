/// 좌석의 정체를 유지한 채 첫 차례와 난수 씨앗을 정한다.
public struct Opening: Codable, Equatable, Sendable {
    public let firstSeat: Int
    public let seed: UInt32
    public init(firstSeat: Int, seed: UInt32) { self.firstSeat = firstSeat; self.seed = seed }
    public static let standard = Opening(firstSeat: 0, seed: 0)
}

public enum Hand: Int, Codable, CaseIterable, Sendable {
    case rock = 0, paper = 1, scissors = 2
    public static func winner(_ a: Hand, _ b: Hand) -> Int? {
        a == b ? nil : (a.rawValue - b.rawValue + 3) % 3 == 1 ? 0 : 1
    }
}
