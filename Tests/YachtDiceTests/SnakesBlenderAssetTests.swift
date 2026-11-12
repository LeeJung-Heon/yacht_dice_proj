import Foundation
import Testing
import RealityKit
import UIKit
import GameCore
import simd
@testable import YachtDice

@MainActor
struct SnakesBlenderAssetTests {
    static func meshes(_ root: Entity) -> [ModelEntity] {
        ((root as? ModelEntity).map { [$0] } ?? []) + root.children.flatMap { meshes($0) }
    }

    @Test func 말은_파일의_네_꼴을_읽고_자리별로_채색한다() throws {
        for (seat, token) in SnakesToken.allCases.enumerated() {
            let entity = SnakesTokenMesh.make(token, seat: seat)
            let triangles = Self.meshes(entity).flatMap { $0.model!.mesh.contents.models }.flatMap { $0.parts }.reduce(0) { $0 + ($1.triangleIndices?.count ?? 0) / 3 }
            #expect(triangles >= 1_200 && triangles <= 1_800)
            #expect(entity.position == .zero)
            #expect(abs(entity.orientation.real) > 0.99999)
            #expect(Self.meshes(entity).count == 1)
            let material = try #require(Self.meshes(entity).first?.model?.materials.first as? PhysicallyBasedMaterial)
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            material.baseColor.tint.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            let hex: UInt32 = [0xD3B26D,0x82A4ED,0x65C49A,0xBD91DF][seat]
            #expect(abs(red - CGFloat((hex >> 16) & 255) / 255) < 0.001)
            #expect(abs(green - CGFloat((hex >> 8) & 255) / 255) < 0.001)
            #expect(abs(blue - CGFloat(hex & 255) / 255) < 0.001)
        }
    }

}
