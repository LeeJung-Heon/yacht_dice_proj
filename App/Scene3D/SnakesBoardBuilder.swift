import RealityKit
import UIKit
import GameCore
import simd

struct SnakesPalette {
    let base: UInt32
    let tiles: [UInt32]
    let ink: UInt32
    let up: UInt32
    let down: UInt32
    static func of(_ map: Snakes.MapID) -> Self {
        switch map {
        case .gym: .init(base: 0x9CB58A, tiles: [0xE7D8B3,0xD6C7A1], ink: 0x4E5342, up: 0x347994, down: 0xF2B82F)
        case .ice: .init(base: 0x367E99, tiles: [0xD1EDF1,0xB9DFE8], ink: 0x315E72, up: 0xED614D, down: 0x70C5E0)
        case .pool: .init(base: 0xF3E7C9, tiles: [0xF5EFDC,0xD9ECE1], ink: 0x347278, up: 0x248C9B, down: 0xED7454)
        case .workshop: .init(base: 0x64452E, tiles: [0xA47E4E,0xC09C67], ink: 0x56402B, up: 0xC09955, down: 0x75503B)
        case .moon: .init(base: 0x596269, tiles: [0xB6BBB8,0xA0AAA9], ink: 0x424E54, up: 0xD8B469, down: 0x727D83)
        }
    }
}

/// 재질별로 합친 정적 판과 리프트·기어·파면을 한 장면으로 만든다.
@MainActor
final class SnakesBoardBuilder {
    let map: Snakes.MapID
    let board: SnakesMap
    let palette: SnakesPalette
    let root = Entity()
    var lifts: [Int: Entity] = [:]
    var gears: [Entity] = []
    var waves: [Entity] = []
    private(set) var staticTriangles = 0
    private(set) var staticDraws = 0
    private(set) var effectTriangles = 0
    private(set) var effectDraws = 0
    /// 판의 모델·숫자·접지 그림자에 연결된 텍스처의 실제 크기와 밉을 센다.
    private(set) var textureBytes = 0

    init(map: Snakes.MapID) {
        self.map = map; board = SnakesMap.of(map); palette = .of(map)
        root.name = "snakes.\(map.rawValue)"
        let model = SnakesAssets.copy(map.rawValue); model.name = "asset.\(map.rawValue)"
        root.addChild(model)
        if map == .ice {
            for from in board.ups.keys.sorted() {
                guard let lift = model.findEntity(named: "lift.\(from)") else { preconditionFailure("얼음 모델에 리프트가 없다.") }
                root.addChild(lift, preservingWorldTransform: true); lifts[from] = lift
            }
        }
        if map == .pool {
            for range in board.water {
                let row = Snakes.grid(range.lowerBound).row
                guard let wave = model.findEntity(named: "wave.\(row)") else { preconditionFailure("물놀이장 모델에 파도가 없다.") }
                root.addChild(wave, preservingWorldTransform: true); waves.append(wave)
            }
        }
        if map == .workshop {
            for index in 0..<3 {
                guard let gear = model.findEntity(named: "gear.\(index)") else { preconditionFailure("공방 모델에 기어가 없다.") }
                root.addChild(gear, preservingWorldTransform: true); gears.append(gear)
            }
        }

        root.addChild(numbers())
        let shadow = ModelEntity(mesh: .generatePlane(width: 13.3,depth: 13.3),materials: [SceneMaterials.boardContactShadow])
        shadow.position = [0.18,-1.3,0.18]; shadow.name = "boardContactShadow"; root.addChild(shadow)
        root.addChild(lighting())
        var stationary = SnakesAssetMetrics(), moving = SnakesAssetMetrics()
        for child in root.children {
            if ["lift.", "gear.", "wave."].contains(where: child.name.hasPrefix) { moving.include(child) }
            else { stationary.include(child) }
        }
        staticTriangles = stationary.triangles; staticDraws = stationary.draws
        effectTriangles = moving.triangles; effectDraws = moving.draws
        textureBytes = SnakesAssetMetrics.measure(root).textureBytes
    }

    private func numbers() -> Entity {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256), format: format).image { _ in
            for n in 0...9 {
                let text = "\(n)" as NSString
                text.draw(at: CGPoint(x: CGFloat(n%4)*64+4,y: CGFloat(n/4)*64+3),
                          withAttributes: [.font: UIFont.monospacedDigitSystemFont(ofSize: 40,weight: .bold),.foregroundColor: UIColor(snakesHex: palette.ink)])
            }
        }
        let mesh = Self.numberGlyphs(map: map)
        guard let cg = image.cgImage, let texture = try? TextureResource(image: cg, options: .init(semantic: .color)), let resource = try? mesh.resource("numbers") else { return Entity() }
        var material = UnlitMaterial()
        material.color = .init(tint: .white, texture: .init(texture)); material.blending = .transparent(opacity: .init(floatLiteral: 1))
        material.faceCulling = .none
        let entity = ModelEntity(mesh: resource, materials: [material]); entity.name = "numbers"
        return entity
    }

    static func numberGlyphs(map: Snakes.MapID) -> SnakesMesh {
        var mesh = SnakesMesh()
        for n in 1...100 {
            for (i,character) in String(n).enumerated() {
                let digit = character.wholeNumberValue ?? 0
                // 글리프의 왼쪽 32픽셀만 써서 같은 평면의 투명 사각형이 겹치지 않게 한다.
                let p = SnakesGeometry.point(n,map: map) + [-0.46+Float(i)*0.29,0.015,-0.46]
                let x = Float(digit%4)/4, y = Float(digit/4)/4
                mesh.add([p,p+[0,0,0.58],p+[0.29,0,0.58],p+[0.29,0,0]],[0,1,2,0,2,3],
                         uv: [[x,1-y],[x,0.75-y],[x+0.125,0.75-y],[x+0.125,1-y]])
            }
        }
        return mesh
    }

    private func lighting() -> Entity {
        let rig = Entity()
        let key = Entity()
        key.components.set(DirectionalLightComponent(color: UIColor(snakesHex: map == .ice ? 0xE1F5FF : 0xFFF1D7), intensity: map == .moon ? 3000 : 2500))
        key.components.set(DirectionalLightComponent.Shadow(maximumDistance: 40, depthBias: 0.035))
        key.look(at: [0,0,0], from: [-7,map == .moon ? 8 : 15,8], relativeTo: nil); rig.addChild(key)
        let fill = Entity()
        fill.components.set(DirectionalLightComponent(color: UIColor(snakesHex: 0xB2DFFF), intensity: map == .moon ? 300 : 650))
        fill.look(at: [0,0,0], from: [8,6,-10], relativeTo: nil); rig.addChild(fill)
        if let ibl = SceneLighting.makeImageBasedLight() {
            var component = ibl.components[ImageBasedLightComponent.self]!
            component.intensityExponent = map == .moon ? -1.1 : -0.4
            ibl.components.set(component); rig.addChild(ibl)
            root.components.set(ImageBasedLightReceiverComponent(imageBasedLight: ibl))
        }
        return rig
    }
}
