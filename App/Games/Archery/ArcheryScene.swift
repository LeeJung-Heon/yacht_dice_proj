import RealityKit
import UIKit
import GameCore

/// 정적인 들판 위에 카메라·화살·바람 조형을 움직인다. 규칙의 mm를 1m 단위로 옮긴다.
@MainActor
final class ArcheryScene {
    /// 실제로 붙인 자산의 이름에서 사로를 읽는다.
    var attachedVenue: ArcheryVenue? {
        ArcheryVenue.allCases.first { root.findEntity(named: $0.assetName) != nil }
    }
    let venue: ArcheryVenue
    let root = Entity()
    private let metrics = ProcessInfo.processInfo.arguments.contains("-archeryMetrics") ? ArcherySceneMetrics() : nil
    let camera = Entity()
    private let target = Entity()
    private let arrow = Entity()
    private var prediction: Archery.Impact?
    private var predictedGround: Archery.Frame?
    private let flag = ModelEntity()
    private var flagPoses: [ModelComponent] = []
    private var flagPose = -1
    private var buntings: [Entity] = []
    private var venueBackstop: Entity?
    private var windsocks: [(Entity, Transform)] = []
    private var wind = Archery.Wind(x: 0, z: 0)
    private var reduceMotion = false
    private var windTime: TimeInterval = 0
    private var meters: Float = 20
    static let targetHeight = Float(Archery.targetHeight) / 1000
    static let targetRadius: Float = 0.64
    static let faceRadius: Float = 0.61
    static let flightFieldOfView: Float = 40
    static let followBack: Float = 1.6
    static let followOffset: SIMD3<Float> = [0.18, 0.18, 0]
    static let followAhead: Float = 7
    static let impactBack: Float = 3.1
    static let groundEye: SIMD3<Float> = [0.8, 1.4, 2.4]
    static let groundFocus: SIMD3<Float> = [0, 0.2, 0]

    init(venue: ArcheryVenue = .dusk) {
        self.venue = venue
        root.name = "archery.field"
        camera.components.set(PerspectiveCameraComponent())
        let textures = ArcheryFieldTextures.current
        buildLandscape(venue: venue, sky: textures.sky)
        buildTarget(face: textures.face)
        buildArrow()
        setRound(1)
        showAim()
    }

    static func windsockRotation(wind: Archery.Wind, time: TimeInterval, reduceMotion: Bool) -> simd_quatf {
        let speed = hypot(Float(wind.x), Float(wind.z)) / 1000
        let strength = min(1, speed / 4)
        let yaw = speed > 0 ? atan2(Float(wind.z), Float(wind.x)) : 0
        let flutter: Float = reduceMotion || speed == 0 ? 0 : sin(Float(time) * (4 + strength * 5)) * 0.035 * strength
        return simd_quatf(angle: yaw + flutter, axis: [0,1,0]) *
            simd_quatf(angle: -(1 - strength) * .pi / 2, axis: [0,0,1])
    }

    static func flagRotation(wind: Archery.Wind) -> simd_quatf {
        simd_quatf(angle: atan2(Float(wind.z), Float(wind.x)), axis: [0,1,0])
    }

    static func flagFrame(wind: Archery.Wind, time: TimeInterval, reduceMotion: Bool) -> Int {
        let speed = hypot(Double(wind.x), Double(wind.z)) / 1000
        let strength = speed == 0 ? 0 : speed < 4 ? 1 : 2
        let frame = reduceMotion || strength == 0 ? 0 : Int(max(0, time) * (strength == 1 ? 6 : 10)) % 4
        return strength * 4 + frame
    }

    func setWind(_ value: Archery.Wind, reduceMotion: Bool) {
        wind = value
        self.reduceMotion = reduceMotion
        updateWind(deltaTime: 0)
    }

    func updateWind(deltaTime: TimeInterval) {
        metrics?.record(deltaTime)
        for bunting in buntings {
            let flutter: Float = reduceMotion || wind.x == 0 ? 0 : sin(Float(windTime) * 5) * 0.025
            bunting.orientation = simd_quatf(angle: Float(wind.x) / 4000 * 0.35 + flutter, axis: [0,0,1])
        }
        windTime += deltaTime
        let pose = Self.flagFrame(wind: wind, time: windTime, reduceMotion: reduceMotion)
        if pose != flagPose, flagPoses.indices.contains(pose) {
            flag.model = flagPoses[pose]
            flagPose = pose
        }
        flag.orientation = Self.flagRotation(wind: wind)
        let rotation = Self.windsockRotation(wind: wind, time: windTime, reduceMotion: reduceMotion)
        for (node, rest) in windsocks {
            node.transform = rest
            node.orientation = rest.rotation * rotation
        }
    }

    func setRound(_ round: Int) {
        meters = Float(Archery.distance(round: round)) / 1000
        if root.findEntity(named: "target.distance.\(Int(meters))") == nil {
            for child in target.children where child.name.hasPrefix("target.distance.") { child.removeFromParent() }
            let mesh = MeshResource.generateText("\(Int(meters)) m", extrusionDepth: 0.001,
                font: .systemFont(ofSize: 0.19, weight: .bold))
            let label = ModelEntity(mesh: mesh, materials: [Self.ink(0xD7C8A8)])
            label.name = "target.distance.\(Int(meters))"
            label.position = [-mesh.bounds.center.x, -1.1, 0.10]
            target.addChild(label)
        }
        target.position = [0, Self.targetHeight, -meters]
        root.findEntity(named: "stand")?.position.z = -meters
        for distance in [20,40,60] {
            root.findEntity(named: "distance.\(distance)")?.isEnabled = Int(meters) == distance
        }
    }

    func showAim(elevatedTarget: Bool = false) {
        metrics?.aiming = true
        setCamera(fieldOfView: Self.aimFieldOfView, eye: Self.aimEye, at: Self.aimFocus(meters: meters, elevatedTarget: elevatedTarget))
        arrow.isEnabled = false
        prediction = nil; predictedGround = nil
    }

    static let aimFieldOfView: Float = 35
    static let aimEye: SIMD3<Float> = [0, 1.65, 0]
    private static func aimFocus(meters: Float, elevatedTarget: Bool) -> SIMD3<Float> {
        [0, Self.targetHeight - (elevatedTarget ? meters * 0.064 : 0), -meters]
    }
    /// 조준 시점 계산에만 쓰고 화면에는 붙이지 않는 카메라다.
    private let aimViewer = Entity()

    /// 그 라운드의 조준 카메라로 본 과녁 사각형이다. 지금 카메라가 비행·탄착을 비추고 있어도 바꾸지 않고 따로 계산한다.
    /// 활·과녁 영역은 조준 화면에만 있으므로, 카메라가 그린 뒤에야 조준으로 돌아와도 이 값으로 자리를 잡는다.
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
            return project([Float(prediction.x) / 1000, Self.targetHeight + Float(prediction.y) / 1000, -meters], in: size)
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
        guard let upperLeft = project([-Self.targetRadius, Self.targetHeight + Self.targetRadius, -meters]),
              let lowerRight = project([Self.targetRadius, Self.targetHeight - Self.targetRadius, -meters]) else { return .zero }
        return CGRect(x: upperLeft.x, y: upperLeft.y, width: lowerRight.x - upperLeft.x, height: lowerRight.y - upperLeft.y)
    }

    func follow(_ frame: Archery.Frame) {
        metrics?.aiming = false
        metrics?.flying = true
        prediction = nil; predictedGround = nil
        arrow.isEnabled = true
        let p = SIMD3<Float>(Float(frame.x) / 1000, Float(frame.y) / 1000, -Float(frame.z) / 1000)
        let velocity = SIMD3<Float>(Float(frame.dx), Float(frame.dy), -Float(frame.dz))
        let direction = simd_length(velocity) > 0 ? simd_normalize(velocity) : SIMD3<Float>(0, 0, -1)
        arrow.position = p
        arrow.orientation = simd_quatf(from: [0, 0, -1], to: direction)
        setCamera(fieldOfView: Self.flightFieldOfView, eye: p - direction * Self.followBack + Self.followOffset, at: p + direction * Self.followAhead)
    }

    func showImpact(_ impact: Archery.Impact?, terminal: Archery.Frame? = nil) {
        metrics?.aiming = false
        metrics?.flying = false
        metrics?.save(root: root, venue: venue)
        prediction = nil; predictedGround = nil
        arrow.isEnabled = impact != nil || terminal != nil
        if let impact {
            let offset = SIMD3<Float>(Float(impact.x) / 1000, Float(impact.y) / 1000, 0)
            arrow.position = [offset.x, Self.targetHeight + offset.y, -meters]
            arrow.orientation = simd_quatf(angle: -0.18, axis: [1, 0, 0])
            // 과녁 밖의 화살도 과녁과 함께 화면 안에 둔다.
            let focus = SIMD3<Float>(offset.x / 2, Self.targetHeight + offset.y / 2, -meters)
            let back = max(Self.impactBack, max(abs(offset.x), abs(offset.y)) * 2)
            setCamera(fieldOfView: Self.flightFieldOfView, eye: focus + [0, 0, back], at: focus)
        } else if let terminal {
            arrow.position = [Float(terminal.x) / 1000, max(0, Float(terminal.y) / 1000), -Float(terminal.z) / 1000]
            let velocity = SIMD3<Float>(Float(terminal.dx), Float(terminal.dy), -Float(terminal.dz))
            let direction = simd_length(velocity) > 0 ? simd_normalize(velocity) : SIMD3<Float>(0, -1, 0)
            arrow.orientation = simd_quatf(from: [0, 0, -1], to: direction)
            setCamera(fieldOfView: Self.flightFieldOfView, eye: arrow.position + Self.groundEye, at: arrow.position + Self.groundFocus)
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

    private func buildLandscape(venue: ArcheryVenue, sky: TextureResource?) {
        let range = ArcheryAssets.copy(venue.assetName)
        let skyRoot = range.findEntity(named: "static__sky")
        if let backdrop = (skyRoot as? ModelEntity) ?? skyRoot?.children.compactMap({ $0 as? ModelEntity }).first,
           (backdrop.model?.materials.first as? UnlitMaterial)?.color.texture == nil {
            var material = Self.ink(0x142139)
            if let sky { material.color = .init(tint: .white, texture: .init(sky)) }
            backdrop.model?.materials = [material]
        }
        venueBackstop = range.findEntity(named: "venue_backstop")
        venueBackstop?.removeFromParent()
        venueBackstop?.position = .zero
        root.addChild(range)
        buntings = (0..<2).compactMap { range.findEntity(named: "bunting.\($0)") }
        windsocks = (0..<6).compactMap { range.findEntity(named: "windsock.\($0)") }.map { ($0, $0.transform) }
    }

    private func buildTarget(face texture: TextureResource?) {
        target.name = "target"
        var material = Self.ink(0xEEEBDD)
        if let texture { material.color = .init(tint: .white, texture: .init(texture)) }
        var descriptor = MeshDescriptor(name: "target.disc")
        var points: [SIMD3<Float>] = [[0,0,0]]
        var uv: [SIMD2<Float>] = [[0.5,0.5]]
        for i in 0...96 {
            let a = Float(i) / 96 * 2 * .pi
            points.append([cos(a) * Self.faceRadius, sin(a) * Self.faceRadius, 0])
            uv.append([0.5 + cos(a) * 0.5, 0.5 - sin(a) * 0.5])
        }
        descriptor.positions = .init(points); descriptor.textureCoordinates = .init(uv)
        descriptor.normals = .init(Array(repeating: [0,0,1], count: points.count))
        descriptor.primitives = .triangles((1...96).flatMap { [UInt32(0), UInt32($0), UInt32($0 + 1)] })
        let face = ModelEntity(mesh: try! MeshResource.generate(from: [descriptor]), materials: [material])
        face.name = "target.face"; face.position.z = 0.051
        target.addChild(face); root.addChild(target)
        let stand = ArcheryAssets.copy("target"); stand.name = "stand"
        root.addChild(stand)
        if let venueBackstop { stand.addChild(venueBackstop) }
        // 자세 원본은 장면에서 빼고 천 하나의 메시만 교체한다.
        func cloth(in node: Entity) -> ModelComponent? {
            node.components[ModelComponent.self] ?? node.children.compactMap { cloth(in: $0) }.first
        }
        for i in 0..<12 {
            guard let pose = stand.findEntity(named: "flag_pose_\(i)"), let model = cloth(in: pose) else {
                preconditionFailure("깃발 자세가 없다: \(i)")
            }
            if i == 0 { flag.position = pose.position(relativeTo: stand) }
            flagPoses.append(model)
            pose.removeFromParent()
        }
        flag.name = "flag"
        stand.addChild(flag)
        updateWind(deltaTime: 0)
    }

    private func buildArrow() {
        arrow.name = "arrow"
        arrow.addChild(ArcheryAssets.copy("arrow"))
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
            let colors = [color(0x142139), color(0x27334E), color(0x6C576E), color(0xB37D79), color(0xCFAD85)] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 0.35, 0.64, 0.85, 1]) else { return }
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
