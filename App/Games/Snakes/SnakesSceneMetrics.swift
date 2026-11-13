import SwiftUI
import Observation

/// RealityKit의 장면 갱신 간격을 기록한다. GPU 작업 시간과는 다른 계측값이다.
@MainActor @Observable
final class SnakesSceneMetrics {
    private(set) var report = ""
    private var intervals: [Double] = []
    private var movingIntervals: [Double] = []
    private var warmup = 0
    private var loading: [String: Double] = [:]

    func noteLoadingCover(_ visible: Bool) { loading["coverShown"] = visible ? 1 : 0 }

    func noteLoading(_ phase: String, since start: ContinuousClock.Instant) {
        let parts = start.duration(to: .now).components
        loading[phase] = Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15
    }

    func record(_ seconds: Double, builder: SnakesBoardBuilder, moving: Bool) {
        guard report.isEmpty, seconds.isFinite, seconds > 0 else { return }
        warmup += 1
        guard warmup > 30 else { return }
        intervals.append(seconds*1000)
        if moving { movingIntervals.append(seconds*1000) }
        guard intervals.count == 180 else { return }
        let sorted = intervals.sorted()
        var data: [String: Any] = [
            "map": builder.map.rawValue, "frames": intervals.count,
            "meanMs": intervals.reduce(0,+)/Double(intervals.count), "p50Ms": sorted[90], "p95Ms": sorted[170],
            "staticTriangles": builder.staticTriangles, "staticDraws": builder.staticDraws,
            "effectTriangles": builder.effectTriangles + SnakesTokenMesh.triangles*4,
            "effectDraws": builder.effectDraws + 4, "textureBytes": builder.textureBytes,
            "assetLoadMs": SnakesAssets.loadMilliseconds, "loading": loading
        ]
        if !movingIntervals.isEmpty {
            let moving = movingIntervals.sorted()
            data["movingFrames"] = moving.count
            data["movingMeanMs"] = moving.reduce(0,+)/Double(moving.count)
            data["movingP95Ms"] = moving[min(moving.count-1,Int(Double(moving.count)*0.95))]
        }
        if let bytes = try? JSONSerialization.data(withJSONObject: data,options: [.sortedKeys]), let text = String(data: bytes,encoding: .utf8) {
            report = text
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-snakesMeasureFrames"),
               let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                try? bytes.write(to: directory.appendingPathComponent("snakes-scene-metrics.json"), options: .atomic)
            }
            #endif
        }
    }
}

private struct SnakesSceneMetricsKey: EnvironmentKey {
    static let defaultValue: SnakesSceneMetrics? = nil
}

extension EnvironmentValues {
    var snakesSceneMetrics: SnakesSceneMetrics? {
        get { self[SnakesSceneMetricsKey.self] }
        set { self[SnakesSceneMetricsKey.self] = newValue }
    }
}
