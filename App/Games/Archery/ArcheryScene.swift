import RealityKit
import UIKit
import GameCore

/// 정적인 들판 위에 카메라와 화살만 움직인다. 규칙의 mm를 1m 단위로 옮긴다.
@MainActor
final class ArcheryScene {
    let root = Entity()
    let camera = Entity()
    private let target = Entity()
    private let arrow = Entity()
    private var prediction: Archery.Impact?
    private var predictedGround: Archery.Frame?
    private var meters: Float = 20

    init() {
        root.name = "archery.field"
        camera.components.set(PerspectiveCameraComponent())
        let textures = ArcheryFieldTextures.current
        buildLandscape(sky: textures.sky)
        buildTarget(face: textures.face)
        buildArrow()
        setRound(1)
        showAim()
    }

    func setRound(_ round: Int) {
        meters = Float(Archery.distance(round: round)) / 1000
        target.position = [0, 1.5, -meters]
        root.findEntity(named: "stand")?.position.z = -meters
    }

    func showAim(elevatedTarget: Bool = false) {
        setCamera(fieldOfView: Self.aimFieldOfView, eye: Self.aimEye, at: Self.aimFocus(meters: meters, elevatedTarget: elevatedTarget))
        arrow.isEnabled = false
        prediction = nil; predictedGround = nil
    }

    private static let aimFieldOfView: Float = 35
    private static let aimEye: SIMD3<Float> = [0, 1.65, 0]
    private static func aimFocus(meters: Float, elevatedTarget: Bool) -> SIMD3<Float> {
        [0, 1.5 - (elevatedTarget ? meters * 0.064 : 0), -meters]
    }
    /// 조준 시점 계산에만 쓰고 화면에는 붙이지 않는 카메라다.
    private let aimViewer = Entity()

    /// 그 라운드의 조준 카메라로 본 과녁 사각형이다. 지금 카메라가 비행·탄착을 비추고 있어도 바꾸지 않고 따로 계산한다.
    /// 활·과녁 영역·바람 깃발은 조준 화면에만 있으므로, 카메라가 그린 뒤에야 조준으로 돌아와도 이 값으로 자리를 잡는다.
    func aimTargetRect(round: Int, elevatedTarget: Bool = false, in size: CGSize) -> CGRect {
        let meters = Float(Archery.distance(round: round)) / 1000
        aimViewer.look(at: Self.aimFocus(meters: meters, elevatedTarget: elevatedTarget), from: Self.aimEye, relativeTo: nil)
        let viewer = aimViewer.transformMatrix(relativeTo: nil)
        return Self.targetRect(meters: meters) { Self.project($0, viewer: viewer, fieldOfView: Self.aimFieldOfView, in: size) }
    }

    func showPrediction(_ impact: Archery.Impact?, ground: Archery.Frame? = nil) {
        prediction = impact; predictedGround = ground
    }

    /// 카메라의 실제 위치·회전·화각으로 SwiftUI의 점 좌표에 투영한다.
    private func project(_ position: SIMD3<Float>, in size: CGSize) -> CGPoint? {
        let fov = camera.components[PerspectiveCameraComponent.self]?.fieldOfViewInDegrees ?? Self.aimFieldOfView
        return Self.project(position, viewer: camera.transformMatrix(relativeTo: nil), fieldOfView: fov, in: size)
    }

    private static func project(_ position: SIMD3<Float>, viewer: float4x4, fieldOfView: Float, in size: CGSize) -> CGPoint? {
        guard size.width > 0, size.height > 0 else { return nil }
        let local = viewer.inverse * SIMD4<Float>(position, 1)
        guard local.z < -0.02 else { return nil }
        let focal = size.height / (2 * tan(CGFloat(fieldOfView) * .pi / 360))
        return CGPoint(x: size.width / 2 + CGFloat(local.x / -local.z) * focal,
                       y: size.height / 2 - CGFloat(local.y / -local.z) * focal)
    }

    func predictionPoint(in size: CGSize) -> CGPoint? {
        predictionPoint(impact: prediction, ground: predictedGround, in: size)
    }

    func predictionPoint(impact: Archery.Impact?, ground: Archery.Frame?, in size: CGSize) -> CGPoint? {
        if let prediction = impact {
            return project([Float(prediction.x) / 1000, 1.5 + Float(prediction.y) / 1000, -meters], in: size)
        }
        if let ground {
            return project([Float(ground.x) / 1000, Float(ground.y) / 1000, -Float(ground.z) / 1000], in: size)
        }
        return nil
    }

    func targetRect(in size: CGSize) -> CGRect {
        Self.targetRect(meters: meters) { project($0, in: size) }
    }

    private static func targetRect(meters: Float, project: (SIMD3<Float>) -> CGPoint?) -> CGRect {
        guard let upperLeft = project([-0.64, 2.14, -meters]),
              let lowerRight = project([0.64, 0.86, -meters]) else { return .zero }
        return CGRect(x: upperLeft.x, y: upperLeft.y, width: lowerRight.x - upperLeft.x, height: lowerRight.y - upperLeft.y)
    }

    func follow(_ frame: Archery.Frame) {
        prediction = nil; predictedGround = nil
        arrow.isEnabled = true
        let p = SIMD3<Float>(Float(frame.x) / 1000, Float(frame.y) / 1000, -Float(frame.z) / 1000)
        let velocity = SIMD3<Float>(Float(frame.dx), Float(frame.dy), -Float(frame.dz))
        let direction = simd_length(velocity) > 0 ? simd_normalize(velocity) : SIMD3<Float>(0, 0, -1)
        arrow.position = p
        arrow.orientation = simd_quatf(from: [0, 0, -1], to: direction)
        setCamera(fieldOfView: 40, eye: p - direction * 1.6 + [0.18, 0.18, 0], at: p + direction * 7)
    }

    func showImpact(_ impact: Archery.Impact?, terminal: Archery.Frame? = nil) {
        prediction = nil; predictedGround = nil
        arrow.isEnabled = impact != nil || terminal != nil
        if let impact {
            let offset = SIMD3<Float>(Float(impact.x) / 1000, Float(impact.y) / 1000, 0)
            arrow.position = [offset.x, 1.5 + offset.y, -meters]
            arrow.orientation = simd_quatf(angle: -0.18, axis: [1, 0, 0])
            // 과녁 밖의 화살도 과녁과 함께 화면 안에 둔다.
            let focus = SIMD3<Float>(offset.x / 2, 1.5 + offset.y / 2, -meters)
            let back = max(3.1, max(abs(offset.x), abs(offset.y)) * 2)
            setCamera(fieldOfView: 40, eye: focus + [0, 0, back], at: focus)
        } else if let terminal {
            arrow.position = [Float(terminal.x) / 1000, max(0, Float(terminal.y) / 1000), -Float(terminal.z) / 1000]
            let velocity = SIMD3<Float>(Float(terminal.dx), Float(terminal.dy), -Float(terminal.dz))
            let direction = simd_length(velocity) > 0 ? simd_normalize(velocity) : SIMD3<Float>(0, -1, 0)
            arrow.orientation = simd_quatf(from: [0, 0, -1], to: direction)
            setCamera(fieldOfView: 40, eye: arrow.position + [0.8, 1.4, 2.4], at: arrow.position + [0, 0.2, 0])
        }
    }

    private func setCamera(fieldOfView: Float, eye: SIMD3<Float>, at: SIMD3<Float>) {
        var component = PerspectiveCameraComponent()
        component.fieldOfViewInDegrees = fieldOfView
        component.far = 500
        component.near = 0.02
        camera.components.set(component)
        camera.look(at: at, from: eye, relativeTo: nil)
    }

    private static func color(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    private static func ink(_ hex: UInt32) -> UnlitMaterial {
        var material = UnlitMaterial(color: color(hex))
        material.faceCulling = .none
        return material
    }

    /// 불규칙한 능선과 나뭇잎도 한 번 만든 평면 메시로 남긴다.
    private static func polygon(_ points: [SIMD3<Float>], name: String, material: UnlitMaterial) -> ModelEntity {
        var descriptor = MeshDescriptor(name: name)
        descriptor.positions = .init(points)
        descriptor.normals = .init(Array(repeating: [0, 0, 1], count: points.count))
        descriptor.primitives = .triangles((1..<(points.count - 1)).flatMap { [UInt32(0), UInt32($0), UInt32($0 + 1)] })
        let mesh = try! MeshResource.generate(from: [descriptor])
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.name = name
        return entity
    }

    private func box(_ name: String, size: SIMD3<Float>, at: SIMD3<Float>, hex: UInt32, parent: Entity? = nil) {
        let entity = ModelEntity(mesh: .generateBox(size: size), materials: [Self.ink(hex)])
        entity.name = name; entity.position = at
        (parent ?? root).addChild(entity)
    }

    private func buildLandscape(sky: TextureResource?) {
        var skyMaterial = Self.ink(0x142139)
        if let sky { skyMaterial.color = .init(tint: .white, texture: .init(sky)) }
        let backdrop = ModelEntity(mesh: .generatePlane(width: 500, height: 220), materials: [skyMaterial])
        backdrop.name = "sky"; backdrop.position = [0, 70, -180]
        root.addChild(backdrop)
        let ground = ModelEntity(mesh: .generatePlane(width: 500, depth: 500), materials: [Self.ink(0x203940)])
        ground.name = "field"; ground.position = [0, -0.03, -80]
        root.addChild(ground)
        root.addChild(Self.polygon([[-180,-2,-160],[-180,6,-160],[-100,14,-160],[-55,7,-160],
            [-15,12,-160],[40,6,-160],[90,15,-160],[180,4,-160],[180,-2,-160]], name: "ridge.far", material: Self.ink(0x435B72)))
        root.addChild(Self.polygon([[-120,-1,-130],[-120,3,-130],[-50,6,-130],[5,3,-130],
            [60,8,-130],[120,4,-130],[120,-1,-130]], name: "ridge.near", material: Self.ink(0x304C5A)))
        for (index, z): (Int, Float) in [(0,-6),(1,-18),(2,-38),(3,-75)] {
            root.addChild(Self.polygon([[-70,0.002,z-18],[-22,0.002,z-10],[8,0.002,z-13],
                [60,0.002,z-3],[70,0.002,z+4],[-8,0.002,z+8]], name: "field.band.\(index)",
                material: Self.ink(index.isMultiple(of: 2) ? 0x29454D : 0x243F46)))
        }
        for (index, x): (Int, Float) in [(0,-4.8),(1,4.8)] {
            let tree = Entity(); tree.name = "tree.\(index)"; tree.position = [x, 0, -30]
            box("trunk", size: [0.20, 2.5, 0.20], at: [0,1.25,0], hex: 0x162F3B, parent: tree)
            let leaves = Self.polygon([[0,7,0],[-0.75,5.2,0],[-0.9,3.8,0],[-0.65,2.7,0],
                [-0.75,1.5,0],[0,0.9,0],[0.75,1.5,0],[0.62,3,0],[0.8,4,0],[0.5,5.5,0]],
                name: "foliage", material: Self.ink(0x19333F))
            tree.addChild(leaves)
            tree.addChild(Self.polygon([[0,6.8,0.01],[-0.48,4.5,0.01],[-0.5,2.0,0.01],[0,1.2,0.01],[-0.12,3.8,0.01]],
                name: "foliage.light", material: Self.ink(0x294652)))
            root.addChild(tree)
        }
        var moonMesh = MeshDescriptor(name: "moon.crescent")
        var moonPoints: [SIMD3<Float>] = []
        for row in 0...64 {
            let y = Float(row) / 64 * 4.4 - 2.2
            let edge = max(0, 2.2 * 2.2 - y * y).squareRoot()
            moonPoints.append([-edge, y, 0])
            moonPoints.append([min(edge, 1.2 - edge), y, 0])
        }
        moonMesh.positions = .init(moonPoints)
        moonMesh.normals = .init(Array(repeating: [0,0,1], count: moonPoints.count))
        moonMesh.primitives = .triangles((0..<64).flatMap { row -> [UInt32] in
            let i = UInt32(row * 2)
            return [i, i+1, i+2, i+1, i+3, i+2]
        })
        let moon = ModelEntity(mesh: try! MeshResource.generate(from: [moonMesh]), materials: [Self.ink(0xE4E0CA)])
        moon.name = "moon"; moon.position = [11, 17, -100]
        moon.orientation = simd_quatf(angle: 0.25, axis: [0,0,1])
        root.addChild(moon)
    }

    private func buildTarget(face texture: TextureResource?) {
        target.name = "target"
        let disk = ModelEntity(mesh: .generateCylinder(height: 0.09, radius: 0.64), materials: [Self.ink(0xA9B4AE)])
        disk.orientation = simd_quatf(angle: .pi / 2, axis: [1,0,0])
        target.addChild(disk)
        var material = Self.ink(0xEEEBDD)
        if let texture { material.color = .init(tint: .white, texture: .init(texture)) }
        var descriptor = MeshDescriptor(name: "target.disc")
        var points: [SIMD3<Float>] = [[0,0,0]]
        var uv: [SIMD2<Float>] = [[0.5,0.5]]
        for i in 0...96 {
            let a = Float(i) / 96 * 2 * .pi
            points.append([cos(a) * 0.61, sin(a) * 0.61, 0])
            uv.append([0.5 + cos(a) * 0.5, 0.5 - sin(a) * 0.5])
        }
        descriptor.positions = .init(points); descriptor.textureCoordinates = .init(uv)
        descriptor.normals = .init(Array(repeating: [0,0,1], count: points.count))
        descriptor.primitives = .triangles((1...96).flatMap { [UInt32(0), UInt32($0), UInt32($0 + 1)] })
        let face = ModelEntity(mesh: try! MeshResource.generate(from: [descriptor]), materials: [material])
        face.name = "target.face"; face.position.z = 0.051
        target.addChild(face); root.addChild(target)
        let stand = Entity(); stand.name = "stand"
        for x: Float in [-0.36, 0.36] {
            let leg = ModelEntity(mesh: .generateBox(size: [0.08, 1.6, 0.09]), materials: [Self.ink(0x152E37)])
            leg.position = [x, 0.77, 0]
            leg.orientation = simd_quatf(angle: x > 0 ? 0.22 : -0.22, axis: [0,0,1])
            stand.addChild(leg)
        }
        box("stand.brace", size: [0.95, 0.08, 0.1], at: [0,0.35,0.02], hex: 0x152E37, parent: stand)
        root.addChild(stand)
    }

    private func buildArrow() {
        arrow.name = "arrow"
        let shaft = ModelEntity(mesh: .generateCylinder(height: 0.72, radius: 0.009), materials: [Self.ink(0xD9C59C)])
        shaft.orientation = simd_quatf(angle: .pi / 2, axis: [1,0,0]); shaft.position.z = 0.31
        arrow.addChild(shaft)
        let tip = ModelEntity(mesh: .generateCone(height: 0.08, radius: 0.025), materials: [Self.ink(0xE3E6DC)])
        tip.orientation = simd_quatf(angle: -.pi / 2, axis: [1,0,0]); tip.position.z = -0.04
        arrow.addChild(tip)
        for angle: Float in [0, .pi / 2] {
            let feather = Self.polygon([[0,0,0.47],[0.075,0,0.60],[0.07,0,0.70],[0,0,0.64]],
                                      name: "feather", material: Self.ink(0xF79F79))
            feather.orientation = simd_quatf(angle: angle, axis: [0,0,1])
            arrow.addChild(feather)
        }
        arrow.isEnabled = false
        root.addChild(arrow)
    }
}

/// 하늘과 과녁 면 텍스처는 판마다 같으므로 처음 한 번 그려 두고 판과 판 사이에 다시 쓴다.
@MainActor
enum ArcheryFieldTextures {
    struct Textures {
        let sky: TextureResource?
        let face: TextureResource?
    }

    /// 과녁 면 그림의 한 변 픽셀이다. 탄착 화면에서 과녁 면이 가장 크게 머무는 지름(iPhone 17 Pro 캡처에서 약 870px)보다 커서 늘여 보이지 않으며,
    /// 화면 배율을 곱해 그리던 3072px는 그 화면에서도 쓰지 못하는 픽셀까지 아홉 배로 그리고 올렸다.
    nonisolated static let faceSide = 1024
    private static var cached: Textures?
    private static var preparation: Task<Void, Never>?
    /// 텍스처를 실제로 만들어 둔 횟수다. 판을 다시 열어도 늘지 않아야 한다.
    private(set) static var builds = 0

    /// 장면이 쓸 텍스처다. 미리 준비되지 않았으면 이 자리에서 만든다.
    static var current: Textures {
        if let cached { return cached }
        let images = ArcheryFieldImages.draw()
        return store(sky: images.sky.flatMap { try? TextureResource(image: $0, options: .init(semantic: .color)) },
                     face: images.face.flatMap { try? TextureResource(image: $0, options: .init(semantic: .color)) })
    }

    /// 메뉴가 열릴 때 불러 첫 판이 열리기 전에 준비한다. 그림은 메인 스레드 밖에서 그리고 텍스처는 비동기로 올린다.
    static func prepare() async {
        if cached != nil { return }
        if let preparation { return await preparation.value }
        let task = Task {
            let images = await Task.detached(priority: .userInitiated) { ArcheryFieldImages.draw() }.value
            var sky: TextureResource?, face: TextureResource?
            if let image = images.sky { sky = try? await TextureResource(image: image, options: .init(semantic: .color)) }
            if let image = images.face { face = try? await TextureResource(image: image, options: .init(semantic: .color)) }
            if cached == nil { _ = store(sky: sky, face: face) }
        }
        preparation = task
        await task.value
        preparation = nil
    }

    private static func store(sky: TextureResource?, face: TextureResource?) -> Textures {
        let textures = Textures(sky: sky, face: face)
        cached = textures
        builds += 1
        return textures
    }
}

/// 메인 스레드 밖에서도 그릴 수 있게 UIKit 없이 sRGB 비트맵에 그린다. UIKit처럼 왼쪽 위가 원점이 되도록 뒤집는다.
private struct ArcheryFieldImages: Sendable {
    let sky: CGImage?
    let face: CGImage?

    static func draw() -> ArcheryFieldImages {
        let sky = canvas(width: 8, height: 512) { context in
            let colors = [color(0x142139), color(0x142139), color(0x62788D)] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 0.5, 1]) else { return }
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: 512), options: [])
        }
        let side = ArcheryFieldTextures.faceSide
        let face = canvas(width: side, height: side) { context in
            // 그림은 1024 단위로 적고 한 변 픽셀에 맞춰 늘이거나 줄인다.
            context.scaleBy(x: CGFloat(side) / 1024, y: CGFloat(side) / 1024)
            let colors: [UInt32] = [0xEEEBDD,0xEEEBDD,0x23313A,0x23313A,0x438DB0,0x438DB0,0xD85D60,0xD85D60,0xF2D56D,0xF2D56D]
            context.setLineWidth(3)
            for ring in 0..<10 {
                let inset = CGFloat(ring) * 51.2
                let rect = CGRect(x: inset, y: inset, width: 1024 - inset * 2, height: 1024 - inset * 2)
                context.setFillColor(color(colors[ring])); context.fillEllipse(in: rect)
                context.setStrokeColor(color(ring == 2 || ring == 3 ? 0xAAB6B9 : 0x23313A))
                context.strokeEllipse(in: rect.insetBy(dx: 1.5, dy: 1.5))
            }
            context.setStrokeColor(color(0x423F30))
            context.move(to: CGPoint(x: 500, y: 512)); context.addLine(to: CGPoint(x: 524, y: 512))
            context.move(to: CGPoint(x: 512, y: 500)); context.addLine(to: CGPoint(x: 512, y: 524))
            context.strokePath()
        }
        return ArcheryFieldImages(sky: sky, face: face)
    }

    private static func canvas(width: Int, height: Int, draw: (CGContext) -> Void) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        draw(context)
        return context.makeImage()
    }

    private static func color(_ hex: UInt32) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}
