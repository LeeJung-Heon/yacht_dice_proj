import Foundation
import RealityKit

/// 구운 조명 텍스처를 그대로 표시하며 메뉴에서 읽은 원본을 복제한다.
@MainActor
enum ArcheryAssets {
    private static var originals: [String: Entity] = [:]
    private static var preparation: Task<Void, Error>?
    private(set) static var loadMilliseconds: [String: Double] = [:]

    static func prepare() async throws {
        if let preparation { return try await preparation.value }
        let task = Task<Void, Error> {
            for name in ["arrow", "target", "range"] where originals[name] == nil {
                let start = ContinuousClock.now
                let entity = try await Entity(contentsOf: url(name))
                normalize(entity)
                originals[name] = entity
                let elapsed = start.duration(to: .now).components
                loadMilliseconds[name] = Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
            }
        }
        preparation = task
        do { try await task.value; preparation = nil }
        catch { preparation = nil; throw error }
    }

    private static func url(_ name: String) throws -> URL {
        guard let url = Bundle.main.url(forResource: name, withExtension: "usdz") else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "Archery3D/\(name).usdz"])
        }
        return url
    }

    static func copy(_ name: String) -> Entity {
        if let original = originals[name] { return original.clone(recursive: true) }
        do {
            let entity = try Entity.load(contentsOf: url(name))
            normalize(entity)
            originals[name] = entity
            return entity.clone(recursive: true)
        } catch { preconditionFailure("활쏘기 모델을 읽지 못했다: \(name), \(error)") }
    }

    private static func normalize(_ entity: Entity) {
        for prefix in ["windsock", "tree", "distance"] where entity.name.hasPrefix(prefix + "_") && !entity.name.contains("__") {
            entity.name = entity.name.replacingOccurrences(of: prefix + "_", with: prefix + ".")
        }
        if var model = entity.components[ModelComponent.self] {
            model.materials = model.materials.map { material in
                guard let pbr = material as? PhysicallyBasedMaterial else { return material }
                var unlit = UnlitMaterial()
                unlit.color = .init(tint: pbr.baseColor.tint, texture: pbr.baseColor.texture)
                unlit.faceCulling = .none
                if pbr.name?.contains("shadow") == true || pbr.name?.contains("glow") == true {
                    unlit.blending = .transparent(opacity: .init(floatLiteral: 1))
                }
                return unlit
            }
            entity.components.set(model)
        }
        for child in entity.children { normalize(child) }
    }
}
