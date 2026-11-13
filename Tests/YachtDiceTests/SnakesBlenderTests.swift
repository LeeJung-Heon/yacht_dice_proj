import Foundation
import Testing
import RealityKit
import GameCore
import simd
@testable import YachtDice

@MainActor
struct SnakesBlenderTests {
    static let workspace = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// 엔진의 칸·특수 칸·경로가 바뀌면 모델 재생성을 요구한다.
    @Test func 모델_좌표_JSON은_엔진과_같다() throws {
        func xyz(_ p: SIMD3<Float>) -> [Float] { [p.x, p.y, p.z] }
        let maps: [[String: Any]] = Snakes.MapID.allCases.map { id in
            let map = SnakesMap.of(id), palette = SnakesPalette.of(id)
            let routes: [[String: Any]] = [true, false].flatMap { up in
                (up ? map.ups : map.downs).sorted { $0.key < $1.key }.map { from, to in
                    let curve = SnakesGeometry.route(from: from, to: to, map: id, up: up)
                    return ["from": from, "to": to, "up": up, "points": curve.points.map(xyz),
                            "samples": (0...100).map { xyz(curve.point(Float($0) / 100)) },
                            "rest": xyz(curve.point(0.48))]
                }
            }
            return ["id": id.rawValue, "rowHeight": SnakesGeometry.height(id), "finish": 100,
                    "cells": (1...100).map { ["number": $0, "row": Snakes.grid($0).row, "column": Snakes.grid($0).column, "point": xyz(SnakesGeometry.point($0, map: id))] as [String: Any] },
                    "routes": routes, "water": (1...100).filter(map.isWater), "ice": map.iceRuns.flatMap { $0 },
                    "conveyors": map.conveyors.sorted(), "craters": map.craters.sorted(),
                    "palette": ["base": palette.base, "tiles": palette.tiles, "ink": palette.ink, "up": palette.up, "down": palette.down]]
        }
        let data = try JSONSerialization.data(withJSONObject: ["version": 1, "maps": maps], options: [.sortedKeys, .prettyPrinted])
        let url = Self.workspace.appendingPathComponent("Tools/Blender/data/snakes-maps.json")
        if ProcessInfo.processInfo.environment["SNAKES_EXPORT_JSON"] == "1" {
            try data.write(to: url, options: .atomic)
        }
        #expect(FileManager.default.fileExists(atPath: url.path), "좌표 JSON을 먼저 생성해야 한다.")
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        #expect(try Data(contentsOf: url) == data)
    }

    /// 축 변환에서 판이 뒤집히거나 뿌리 회전이 남는 회귀를 잡는다.
    @Test func USDZ_표지는_엔진의_월드_좌표와_일치한다() async throws {
        let url = Self.workspace.appendingPathComponent("Tools/Blender/data/snakes-axis.usdz")
        #expect(FileManager.default.fileExists(atPath: url.path), "축 시험 장면이 있어야 한다.")
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let root = try await Entity(contentsOf: url)
        #expect(abs(root.orientation.real) > 0.99999)
        for n in [1, 10, 91, 100] {
            let marker = try #require(root.findEntity(named: "cell_\(n)"))
            #expect(simd_distance(marker.position(relativeTo: nil), SnakesGeometry.point(n, map: .gym)) < 0.001)
        }
    }
}
