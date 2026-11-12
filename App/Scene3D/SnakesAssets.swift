import Foundation
import RealityKit
import GameCore

/// 파일을 한 번 읽고 복제해 사용한다. 화면에서는 비동기로 미리 읽는다.
@MainActor
enum SnakesAssets {
    private static var originals: [String: Entity] = [:]
    private(set) static var loadMilliseconds: [String: Double] = [:]

    static func url(_ name: String) throws -> URL {
        guard let url = Bundle.main.url(forResource: name, withExtension: "usdz") else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "Snakes3D/\(name).usdz"])
        }
        return url
    }

    static func preload(_ names: [String]) async throws {
        for name in names where originals[name] == nil {
            let start = ContinuousClock.now
            let root = try await Entity(contentsOf: url(name))
            normalize(root)
            originals[name] = root
            let elapsed = start.duration(to: .now).components
            loadMilliseconds[name] = Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
        }
    }

    /// 동기 생성자는 시험과 이미 읽은 장면의 복제에 사용한다.
    static func copy(_ name: String) -> Entity {
        if let root = originals[name] { return root.clone(recursive: true) }
        do {
            let start = ContinuousClock.now
            let root = try Entity.load(contentsOf: url(name))
            normalize(root)
            originals[name] = root
            let elapsed = start.duration(to: .now).components
            loadMilliseconds[name] = Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
            return root.clone(recursive: true)
        } catch {
            preconditionFailure("검증된 뱀주사위 모델을 읽을 수 없다: \(name), \(error)")
        }
    }

    /// USD 식별자의 밑줄을 모델 스크립트의 역할 이름으로 읽는다.
    static func materialRole(_ material: any Material) -> String? {
        guard let name = (material as? PhysicallyBasedMaterial)?.name else { return nil }
        return String(name.split(separator: "/").last ?? Substring(name)).replacingOccurrences(of: "_", with: ".")
    }

    private static func normalize(_ entity: Entity) {
        for prefix in ["token", "lift", "gear", "wave"] where entity.name.hasPrefix(prefix + "_") && !entity.name.contains("__") {
            entity.name = entity.name.replacingOccurrences(of: prefix + "_", with: prefix + ".")
        }
        for child in entity.children { normalize(child) }
    }
}

/// RealityKit이 읽은 메시 부분과 실제 연결된 텍스처를 센다.
@MainActor
struct SnakesAssetMetrics {
    var triangles = 0
    var draws = 0
    private var textures: [ObjectIdentifier: TextureResource] = [:]
    var textureBytes: Int {
        textures.values.reduce(0) { total, texture in
            var width = texture.width, height = texture.height, bytes = 0
            for _ in 0..<texture.mipmapLevelCount {
                bytes += width * height * 4
                width = max(1, width / 2); height = max(1, height / 2)
            }
            return total + bytes
        }
    }

    mutating func include(_ root: Entity) {
        if let model = root.components[ModelComponent.self] {
            for mesh in model.mesh.contents.models {
                for part in mesh.parts {
                    triangles += (part.triangleIndices?.count ?? 0) / 3
                    draws += 1
                }
            }
            for material in model.materials {
                if let pbr = material as? PhysicallyBasedMaterial {
                    for texture in [pbr.baseColor.texture, pbr.normal.texture, pbr.roughness.texture, pbr.metallic.texture, pbr.ambientOcclusion.texture, pbr.emissiveColor.texture] {
                        if let resource = texture?.resource { textures[ObjectIdentifier(resource)] = resource }
                    }
                } else if let unlit = material as? UnlitMaterial, let texture = unlit.color.texture?.resource {
                    textures[ObjectIdentifier(texture)] = texture
                }
            }
        }
        for child in root.children { include(child) }
    }

    static func measure(_ root: Entity) -> Self {
        var result = Self(); result.include(root); return result
    }
}
