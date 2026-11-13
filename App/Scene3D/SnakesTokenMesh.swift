import RealityKit
import UIKit

/// Blender에서 만든 원·네모·세모·마름모의 윤곽을 읽고 자리 색을 입힌다.
@MainActor
enum SnakesTokenMesh {
    static let triangles: Int = {
        let root = SnakesAssets.copy("tokens")
        return SnakesToken.allCases.map { token in
            root.findEntity(named: "token.\(token.rawValue)").map { SnakesAssetMetrics.measure($0).triangles } ?? 0
        }.max() ?? 0
    }()

    static func make(_ token: SnakesToken, seat: Int) -> Entity {
        let root = SnakesAssets.copy("tokens")
        guard let shape = root.findEntity(named: "token.\(token.rawValue)") else {
            preconditionFailure("말 모델에 \(token.rawValue) 꼴이 없다.")
        }
        shape.removeFromParent()
        shape.name = "token.\(seat)"
        let tint = UIColor(snakesHex: [0xD3B26D,0x82A4ED,0x65C49A,0xBD91DF][max(0,min(3,seat))])
        func paint(_ entity: Entity) {
            if var model = entity.components[ModelComponent.self] {
                model.materials = model.materials.map { original in
                    guard SnakesAssets.materialRole(original) == "token.seat",
                          var material = original as? PhysicallyBasedMaterial else { return original }
                    material.baseColor = .init(tint: tint)
                    return material
                }
                entity.components.set(model)
                entity.components.set(GroundingShadowComponent(castsShadow: true))
            }
            for child in entity.children { paint(child) }
        }
        paint(shape)
        return shape
    }
}
