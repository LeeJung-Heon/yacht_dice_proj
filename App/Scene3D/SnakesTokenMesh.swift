import RealityKit
import UIKit
import simd

/// 낮은 토큰의 윤곽 자체가 원·네모·세모·마름모다. 작은 겹침에서도 색 없이 구별한다.
@MainActor
enum SnakesTokenMesh {
    static let triangles = 384
    static func make(_ token: SnakesToken, seat: Int) -> Entity {
        var mesh = SnakesMesh()
        let segments = token == .circle ? 24 : token == .triangle ? 3 : 4
        let angle: Float = token == .square ? .pi/4 : token == .triangle ? -.pi/2 : 0
        let rotation = simd_quatf(angle: angle,axis: [0,1,0])
        mesh.cylinder([0,0.085,0],radius: 0.27,height: 0.15,top: 0.23,segments: segments,rotation: rotation)
        let points = (0...segments).map { i -> SIMD3<Float> in
            let a = Float(i)/Float(segments)*2 * .pi + angle
            return [cos(a)*0.20,0.165,sin(a)*0.20]
        }
        mesh.tube(points,radius: 0.014)
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: UIColor(snakesHex: [0xD3B26D,0x82A4ED,0x65C49A,0xBD91DF][max(0,min(3,seat))]))
        material.roughness = 0.3; material.metallic = 0.16; material.faceCulling = .none
        guard let resource = try? mesh.resource("token.\(token.rawValue)") else { return Entity() }
        let entity = ModelEntity(mesh: resource,materials: [material]); entity.name = "token.\(seat)"
        entity.components.set(GroundingShadowComponent(castsShadow: true))
        return entity
    }
}
