import Foundation

/// 저장 순서를 고정해 온라인 두 사람과 관전자가 같은 풍경을 본다.
enum ArcheryVenue: String, CaseIterable, Codable, Sendable {
    case dusk, forest, snow, coast

    var title: String {
        switch self {
        case .dusk: "해 질 녘"
        case .forest: "한낮 숲속"
        case .snow: "눈 덮인 아침"
        case .coast: "바닷가 절벽"
        }
    }
    var assetName: String { "range-\(rawValue)" }

    static func resolve(seed: UInt32, selected: String? = nil) -> Self {
        if let selected, let venue = Self(rawValue: selected) { return venue }
        return allCases[Int(seed % 4)]
    }
}
