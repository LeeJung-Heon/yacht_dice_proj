import Foundation
import RealityKit

/// 검토 실행에서 비행 중 실제 장면 갱신 간격을 기록한다. GPU 실행 시간은 아니다.
@MainActor
final class ArcherySceneMetrics {
    private var intervals: [Double] = []
    var flying = false

    func record(_ seconds: Double) {
        guard flying, seconds.isFinite, seconds > 0 else { return }
        intervals.append(seconds * 1000)
    }

    func save(root: Entity, venue: ArcheryVenue) {
        guard !intervals.isEmpty else { return }
        let sorted = intervals.sorted()
        let metrics = SnakesAssetMetrics.measure(root)
        let report: [String: Any] = [
            "frames": sorted.count, "meanMs": sorted.reduce(0,+) / Double(sorted.count),
            "p50Ms": sorted[sorted.count / 2], "p95Ms": sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.95))],
            "assetLoadMs": ArcheryAssets.loadMilliseconds,
            "triangles": metrics.triangles, "draws": metrics.draws, "textureBytes": metrics.textureBytes
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]),
              let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        try? data.write(to: folder.appendingPathComponent("archery-metrics.json"), options: .atomic)
        try? data.write(to: folder.appendingPathComponent("archery-metrics-\(venue.rawValue).json"), options: .atomic)
    }
}
