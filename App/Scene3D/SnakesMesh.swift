import RealityKit
import UIKit
import simd

/// 숫자 글리프와 기본 도형의 정점·법선·UV를 하나의 메시로 만든다.
struct SnakesMesh {
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var uv: [SIMD2<Float>] = []
    var indices: [UInt32] = []

    mutating func add(_ vertices: [SIMD3<Float>], _ triangles: [UInt32], uv texture: [SIMD2<Float>]? = nil) {
        let offset = UInt32(positions.count)
        var local = Array(repeating: SIMD3<Float>.zero, count: vertices.count)
        for i in stride(from: 0, to: triangles.count, by: 3) {
            let a = Int(triangles[i]), b = Int(triangles[i + 1]), c = Int(triangles[i + 2])
            let normal = simd_cross(vertices[b] - vertices[a], vertices[c] - vertices[a])
            local[a] += normal; local[b] += normal; local[c] += normal
        }
        positions += vertices
        normals += local.map { simd_length_squared($0) > 0.0000001 ? simd_normalize($0) : [0, 1, 0] }
        uv += texture ?? vertices.map { [$0.x, $0.z] }
        indices += triangles.map { $0 + offset }
    }

    mutating func box(_ center: SIMD3<Float>, _ size: SIMD3<Float>, rotation: simd_quatf = simd_quatf(angle: 0,axis: [0,1,0])) {
        let corners: [SIMD3<Float>] = [[-1,-1,-1],[1,-1,-1],[1,1,-1],[-1,1,-1],[-1,-1,1],[1,-1,1],[1,1,1],[-1,1,1]]
        for face in [[0,3,2,1],[4,5,6,7],[0,4,7,3],[1,2,6,5],[3,7,6,2],[0,1,5,4]] {
            add(face.map { center + rotation.act(corners[$0] * size / 2) }, [0,1,2,0,2,3], uv: [[0,0],[0,1],[1,1],[1,0]])
        }
    }

    @MainActor func resource(_ name: String) throws -> MeshResource {
        var descriptor = MeshDescriptor(name: name)
        descriptor.positions = .init(positions); descriptor.normals = .init(normals)
        descriptor.textureCoordinates = .init(uv); descriptor.primitives = .triangles(indices)
        return try MeshResource.generate(from: [descriptor])
    }
}

extension UIColor {
    convenience init(snakesHex value: UInt32) {
        self.init(red: CGFloat((value >> 16) & 255)/255, green: CGFloat((value >> 8) & 255)/255, blue: CGFloat(value & 255)/255, alpha: 1)
    }
}
