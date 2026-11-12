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
    let fixed = SnakesMeshBatch()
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
        if [.gym, .ice, .pool, .workshop, .moon].contains(map) {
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
        } else { buildBase() }
        if ![.gym, .ice, .pool, .workshop, .moon].contains(map) { buildCells() }
        if map == .moon { for (from, to) in board.ups.sorted(by: { $0.key < $1.key }) { buildRoute(from: from, to: to, up: true) } }
        if map == .moon { for (from, to) in board.downs.sorted(by: { $0.key < $1.key }) { buildRoute(from: from, to: to, up: false) } }
        switch map { case .gym: break; case .ice: break; case .pool: break; case .workshop: break; case .moon: moonProps() }
        root.addChild(fixed.entity(name: "static"))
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

    func point(_ cell: Int) -> SIMD3<Float> { SnakesGeometry.point(cell, map: map) }

    private func buildBase() {
        let material = SnakesMaterial(color: palette.base, roughness: map == .moon ? 0.95 : 0.8, metal: map == .workshop ? 0.08 : 0,
                                      grain: map == .workshop ? "wood" : "grain")
        if map == .ice || map == .moon {
            var outline: [SIMD3<Float>] = []
            for side in 0..<4 { for i in 0..<8 {
                let angle = Float(side) * .pi / 2
                let p = SIMD3<Float>(-5.6 + Float(i)*1.6, 0, -5.6 - (i.isMultiple(of: 2) ? 0 : 0.24))
                outline.append(simd_quatf(angle: angle, axis: [0,1,0]).act(p))
            } }
            fixed.add(material) { mesh in
                for i in outline.indices {
                    let a = outline[i], b = outline[(i + 1) % outline.count]
                    mesh.add([[0,-0.1,0],a + [0,-0.1,0],b + [0,-0.1,0]], [0,2,1])
                    mesh.add([a + [0,-0.1,0],a + [0,-1.2,0],b + [0,-1.2,0],b + [0,-0.1,0]], [0,1,2,0,2,3])
                }
            }
        } else {
            // 네 모서리의 짧은 호를 상하로 이어 두꺼운 받침의 모서리를 부드럽게 만든다.
            fixed.add(material) { mesh in
                var outline: [SIMD3<Float>] = []
                for corner in 0..<4 { for i in 0...4 {
                    let angle = (Float(corner) + Float(i)/4) * .pi / 2
                    let x: Float = corner == 0 || corner == 3 ? 5.45 : -5.45
                    let z: Float = corner < 2 ? 5.45 : -5.45
                    outline.append([x + cos(angle)*0.3,0,z + sin(angle)*0.3])
                } }
                for i in outline.indices {
                    let a = outline[i], b = outline[(i+1)%outline.count]
                    mesh.add([[0,-0.075,0],a + [0,-0.075,0],b + [0,-0.075,0]], [0,2,1])
                    mesh.add([a + [0,-0.075,0],a + [0,-1.16,0],b + [0,-1.16,0],b + [0,-0.075,0]], [0,1,2,0,2,3])
                }
            }
        }
        fixed.box([0,-1.2,0], [10.9,0.16,10.9], .init(color: map == .ice ? 0x183F52 : map == .moon ? 0x3C454D : 0x4C5145, roughness: 0.8))
    }

    private func buildCells() {
        for n in 1...100 {
            let v = point(n), row = Snakes.grid(n).row
            let water = board.isWater(n), icy = board.iceRun(containing: n) != nil
            let h = 0.18 + Float(row) * SnakesGeometry.height(map)
            let material = SnakesMaterial(color: icy ? 0xEEFBFF : water ? 0xB4E8DF : palette.tiles[(row + (n-1)%10)%2],
                                          roughness: icy ? 0.12 : map == .pool ? 0.3 : 0.75, metal: icy ? 0.25 : 0,
                                          grain: map == .workshop ? "wood" : map == .pool ? "tile" : "grain")
            fixed.box(v - [0,h/2,0], [water ? 0.65 : 0.96,h,water ? 0.65 : 0.96], material)
            if water { fixed.box(v - [0,0.12,0], [1,0.035,1], .init(color: 0x1A9DB8, roughness: 0.12, metal: 0.32)) }
            if icy {
                for dx: Float in [-0.12,0.12] {
                    let m = SnakesMaterial(color: 0x65AAC7)
                    fixed.rod(v + [dx-0.09,0.022,0.12], v + [dx,0.022,-0.02], 0.014, m)
                    fixed.rod(v + [dx,0.022,-0.02], v + [dx+0.09,0.022,0.12], 0.014, m)
                }
            }
            if board.conveyors.contains(n) {
                fixed.box(v + [0,0.028,0.08], [0.63,0.05,0.48], .init(color: 0x314D49, roughness: 0.8))
                for i in 0..<4 { fixed.rod(v + [-0.21+Float(i)*0.14,0.08,-0.12], v + [-0.21+Float(i)*0.14,0.08,0.28], 0.032, .steel) }
            }
            if board.craters.contains(n) { crater(v + [0,0.018,0.08], radius: 0.25, height: 0.1) }
            if n == 100 { fixed.ring(v + [0.17,0.035,0.14], 0.2, 0.025, .gold) }
        }
    }

    private func buildRoute(from: Int, to: Int, up: Bool) {
        let curve = SnakesGeometry.route(from: from, to: to, map: map, up: up)
        let start = curve.point(0), end = curve.point(1), v = end-start
        let side = simd_normalize(SIMD3(-v.z,0,v.x))
        let material = SnakesMaterial(color: up ? palette.up : palette.down, roughness: map == .workshop ? 0.35 : 0.3, metal: map == .workshop ? 0.65 : 0.08)
        if up {
            if map == .ice {
                fixed.pipe((0...30).map { curve.point(Float($0)/30) + [0,0.63,0] }, 0.022, .steel)
                for p in [start,end] {
                    fixed.rod(p - [0,0.15,0], p + [0,0.83,0], 0.055, .steel)
                    fixed.rod(p + [-0.23,0.8,0], p + [0.23,0.8,0], 0.045, .steel)
                }
                let car = SnakesMeshBatch()
                car.box([0,0.15,0], [0.47,0.38,0.43], material)
                car.rod([0,0.34,0], [0,0.66,0], 0.027, material)
                let vehicle = addEffect(car, name: "lift.\(from)")
                vehicle.position = curve.point(0.48); lifts[from] = vehicle
            } else if map == .moon {
                for sign: Float in [-1,1] { fixed.pipe((0...30).map { curve.point(Float($0)/30) + side*sign*0.15 }, 0.024, .init(color: 0xC7E6E8, roughness: 0.3, metal: 0.3)) }
                platform(start, height: 0.35, material: .gold)
                fixed.cylinder(start + [0,0.19,0], 0.13, 0.32, .white)
                fixed.cylinder(start + [0,0.42,0], 0.13, 0.18, .gold, top: 0)
                for d: Float in [-1,1] { fixed.box(start + [d*0.16,0.1,0], [0.08,0.18,0.16], .gold) }
            } else {
                for sign: Float in [-1,1] { fixed.pipe((0...30).map { curve.point(Float($0)/30) + side*sign*0.22 }, 0.038, material) }
                let steps = max(6, Int(simd_length(v)*4))
                for i in 0...steps { let p = curve.point(Float(i)/Float(steps)); fixed.rod(p-side*0.22, p+side*0.22, map == .workshop ? 0.065 : 0.027, map == .pool ? .steel : material) }
                for p in [start,end] { platform(p, height: 0.55, material: map == .gym ? .init(color: 0xE45736, roughness: 0.35, metal: 0.12) : material) }
                if map == .pool { fixed.box(end + [0,0.08,-0.15], [0.6,0.09,0.9], material) }
                if map == .workshop { for p in [start,end] { fixed.ring(p, 0.19, 0.065, .gold) } }
            }
            fixed.cylinder(start + [0,0.045,0], 0.12, 0.04, material, top: 0, segments: 3)
        } else {
            fixed.trough(curve, width: map == .moon ? 0.5 : 0.48, material: material, edge: map == .ice ? .white : map == .workshop ? .gold : material)
            for u: Float in [0.25,0.65] {
                let p = curve.point(u)
                fixed.rod([p.x,max(-0.1,p.y-0.7),p.z], p, 0.045, map == .gym ? .init(color: 0xE45736, roughness: 0.4) : .steel)
            }
            if map == .moon { crater(start, radius: 0.32, height: 0.17) }
            fixed.ring(start + [0,0.04,0], 0.14, 0.025, material)
        }
    }

    func platform(_ v: SIMD3<Float>, height: Float, material: SnakesMaterial) {
        for dx: Float in [-0.29,0.29] { for dz: Float in [-0.28,0.28] {
            fixed.rod([v.x+dx,max(-0.2,v.y-height),v.z+dz], v + [dx,0,dz], 0.045, material)
        } }
        fixed.box(v + [0,0.025,0], [0.75,0.1,0.72], material)
    }

    func addEffect(_ batch: SnakesMeshBatch, name: String) -> Entity {
        effectTriangles += batch.triangles; effectDraws += batch.draws
        let entity = batch.entity(name: name); root.addChild(entity); return entity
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
