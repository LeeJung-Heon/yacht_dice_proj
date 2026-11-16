import Foundation
import RealityKit

/// 구운 조명 텍스처를 그대로 표시하며 메뉴에서 읽은 원본을 복제한다.
@MainActor
enum ArcheryAssets {
    private static var originals: [String: Entity] = [:]
    private static var preparation: Task<Void, Error>?
    private(set) static var loadMilliseconds: [String: Double] = [:]

    static var retainedRanges: [String] { originals.keys.filter { $0.hasPrefix("range-") }.sorted() }

    static func prepare(venue: ArcheryVenue = .dusk) async throws {
        while let preparation { try await preparation.value }
        let task = Task<Void, Error> {
            defer { preparation = nil }
            for name in ["arrow", "target", venue.assetName] where originals[name] == nil {
                let start = ContinuousClock.now
                let entity = try await Entity(contentsOf: url(name))
                normalize(entity)
                originals[name] = entity
                let elapsed = start.duration(to: .now).components
                loadMilliseconds[name] = Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
            }
            originals = originals.filter { !$0.key.hasPrefix("range-") || $0.key == venue.assetName }
        }
        preparation = task
        try await task.value
    }

    private static func url(_ name: String) throws -> URL {
        guard let url = Bundle.main.url(forResource: name, withExtension: "usdz") else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "Archery3D/\(name).usdz"])
        }
        return url
    }

    static func copy(_ name: String) -> Entity {
        if let original = originals[name] {
            let copy = original.clone(recursive: true)
            copy.name = name
            return copy
        }
        preconditionFailure("미리 읽지 않은 활쏘기 모델이다: \(name)")
    }

    private static func normalize(_ entity: Entity) {
        for prefix in ["windsock", "tree", "distance", "bunting"] where entity.name.hasPrefix(prefix + "_") && !entity.name.contains("__") {
            entity.name = entity.name.replacingOccurrences(of: prefix + "_", with: prefix + ".")
        }
        if var model = entity.components[ModelComponent.self] {
            model.materials = model.materials.map { material in
                guard let pbr = material as? PhysicallyBasedMaterial else { return material }
                var unlit = UnlitMaterial()
                unlit.color = .init(tint: pbr.baseColor.tint, texture: pbr.baseColor.texture)
                unlit.faceCulling = .none
                unlit.blending = pbr.blending
                if case .opaque = pbr.blending,
                   pbr.name?.contains("shadow") == true || pbr.name?.contains("glow") == true {
                    unlit.blending = .transparent(opacity: .init(floatLiteral: 1))
                }
                return unlit
            }
            entity.components.set(model)
        }
        for child in entity.children { normalize(child) }
    }
}
