import RealityKit
import UIKit
import simd

/// 같은 재질의 정적 도형을 한 메시로 합쳐 작은 부품 수가 draw call 수가 되지 않게 한다.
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

    mutating func cylinder(_ center: SIMD3<Float>, radius: Float, height: Float, top: Float? = nil, segments: Int = 12,
                           rotation: simd_quatf = simd_quatf(angle: 0,axis: [0,1,0])) {
        let upper = top ?? radius
        for i in 0..<segments {
            let a = Float(i) / Float(segments) * 2 * .pi, b = Float(i + 1) / Float(segments) * 2 * .pi
            let v: [SIMD3<Float>] = [[cos(a)*radius,-height/2,sin(a)*radius],[cos(a)*upper,height/2,sin(a)*upper],
                                    [cos(b)*upper,height/2,sin(b)*upper],[cos(b)*radius,-height/2,sin(b)*radius]]
            add(v.map { center + rotation.act($0) }, [0,1,2,0,2,3])
            add([[0,height/2,0],v[2],v[1]].map { center + rotation.act($0) }, [0,1,2])
            add([[0,-height/2,0],v[0],v[3]].map { center + rotation.act($0) }, [0,1,2])
        }
    }

    mutating func rod(_ a: SIMD3<Float>, _ b: SIMD3<Float>, radius: Float, segments: Int = 8) {
        guard simd_distance(a, b) > 0.00001 else { return }
        cylinder((a + b) / 2, radius: radius, height: simd_distance(a, b), segments: segments,
                 rotation: simd_quatf(from: [0,1,0], to: simd_normalize(b-a)))
    }

    mutating func surface(rows: Int, columns: Int, point: (Int, Int) -> SIMD3<Float>) {
        var v: [SIMD3<Float>] = [], t: [SIMD2<Float>] = [], ix: [UInt32] = []
        for row in 0...rows { for col in 0...columns {
            v.append(point(row, col)); t.append([Float(col)/Float(columns), Float(row)/Float(rows)])
            if row < rows && col < columns {
                let k = UInt32(row * (columns + 1) + col), next = UInt32(columns + 1)
                ix += [k,k+1,k+next,k+1,k+next+1,k+next]
            }
        } }
        add(v, ix, uv: t)
    }

    mutating func ball(_ center: SIMD3<Float>, _ size: SIMD3<Float>, segments: Int = 10) {
        surface(rows: 6, columns: segments) { row, col in
            let lat = Float(row) / 6 * .pi, lon = Float(col) / Float(segments) * 2 * .pi
            return center + SIMD3(sin(lat) * cos(lon), cos(lat), sin(lat) * sin(lon)) * size
        }
    }

    mutating func tube(_ points: [SIMD3<Float>], radius: Float, sides: Int = 6) {
        guard points.count >= 2 else { return }
        surface(rows: points.count - 1, columns: sides) { row, col in
            let tangent = simd_normalize(points[min(points.count - 1, row + 1)] - points[max(0, row - 1)])
            let side = simd_normalize(simd_cross(tangent, abs(tangent.y) > 0.99 ? SIMD3(1,0,0) : SIMD3(0,1,0)))
            let up = simd_cross(side, tangent), angle = Float(col) / Float(sides) * 2 * .pi
            return points[row] + radius * (cos(angle) * side + sin(angle) * up)
        }
    }

    mutating func ring(_ center: SIMD3<Float>, radius: Float, tube: Float, vertical: Bool = false, segments: Int = 24) {
        let points = (0...segments).map { i -> SIMD3<Float> in
            let a = Float(i) / Float(segments) * 2 * .pi
            return center + (vertical ? [cos(a)*radius,sin(a)*radius,0] : [cos(a)*radius,0,sin(a)*radius])
        }
        self.tube(points, radius: tube)
    }

    @MainActor func resource(_ name: String) throws -> MeshResource {
        var descriptor = MeshDescriptor(name: name)
        descriptor.positions = .init(positions); descriptor.normals = .init(normals)
        descriptor.textureCoordinates = .init(uv); descriptor.primitives = .triangles(indices)
        return try MeshResource.generate(from: [descriptor])
    }
}

struct SnakesMaterial: Hashable {
    let color: UInt32
    var roughness: Float = 0.6
    var metal: Float = 0
    var grain = ""
    static let white = Self(color: 0xF8F3DF, roughness: 0.42)
    static let steel = Self(color: 0x52656A, roughness: 0.32, metal: 0.75)
    static let gold = Self(color: 0xC89B50, roughness: 0.28, metal: 0.72)
}

@MainActor
final class SnakesMeshBatch {
    var meshes: [SnakesMaterial: SnakesMesh] = [:]
    private var textures: [String: MaterialParameters.Texture] = [:]
    var triangles: Int { meshes.values.reduce(0) { $0 + $1.indices.count / 3 } }
    var draws: Int { meshes.count }

    func add(_ material: SnakesMaterial, _ build: (inout SnakesMesh) -> Void) { build(&meshes[material, default: SnakesMesh()]) }
    func box(_ c: SIMD3<Float>, _ size: SIMD3<Float>, _ m: SnakesMaterial, rotation: simd_quatf = simd_quatf(angle: 0,axis: [0,1,0])) { add(m) { $0.box(c, size, rotation: rotation) } }
    func rod(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ radius: Float, _ m: SnakesMaterial) { add(m) { $0.rod(a, b, radius: radius) } }
    func cylinder(_ c: SIMD3<Float>, _ radius: Float, _ height: Float, _ m: SnakesMaterial, top: Float? = nil, segments: Int = 12, rotation: simd_quatf = simd_quatf(angle: 0,axis: [0,1,0])) {
        add(m) { $0.cylinder(c, radius: radius, height: height, top: top, segments: segments, rotation: rotation) }
    }
    func ball(_ c: SIMD3<Float>, _ size: SIMD3<Float>, _ m: SnakesMaterial) { add(m) { $0.ball(c, size) } }
    func ring(_ c: SIMD3<Float>, _ radius: Float, _ thickness: Float, _ m: SnakesMaterial, vertical: Bool = false) { add(m) { $0.ring(c, radius: radius, tube: thickness, vertical: vertical) } }
    func pipe(_ points: [SIMD3<Float>], _ radius: Float, _ m: SnakesMaterial, curved: Bool = false) {
        let curve = SnakesCurve(points: points)
        let path = curved ? (0...30).map { curve.point(Float($0)/30) } : points
        add(m) { $0.tube(path, radius: radius) }
    }
    func trough(_ curve: SnakesCurve, width: Float, material: SnakesMaterial, edge: SnakesMaterial) {
        add(material) { mesh in
            mesh.surface(rows: 32, columns: 8) { row, col in
                let u = Float(row)/32, a = Float(col)/8 * .pi, v = curve.point(u), t = curve.tangent(u)
                return v + simd_normalize(SIMD3(-t.z,0,t.x)) * cos(a) * width/2 + [0,(1-sin(a))*width*0.42,0]
            }
        }
        for sign: Float in [-1,1] {
            let path = (0...32).map { i -> SIMD3<Float> in
                let u = Float(i)/32, v = curve.point(u), t = curve.tangent(u)
                return v + simd_normalize(SIMD3(-t.z,0,t.x)) * sign * width/2 + [0,width*0.42,0]
            }
            pipe(path, 0.035, edge)
        }
    }

    func entity(name: String) -> Entity {
        let root = Entity(); root.name = name
        for (index, pair) in meshes.sorted(by: { String(describing: $0.key) < String(describing: $1.key) }).enumerated() {
            guard let mesh = try? pair.value.resource("\(name).\(index)") else { continue }
            let model = ModelEntity(mesh: mesh, materials: [material(pair.key)])
            model.name = "\(name).\(index)"
            root.addChild(model)
        }
        return root
    }

    private func material(_ value: SnakesMaterial) -> PhysicallyBasedMaterial {
        var result = PhysicallyBasedMaterial()
        result.baseColor = .init(tint: UIColor(snakesHex: value.color))
        result.roughness = .init(floatLiteral: value.roughness)
        result.metallic = .init(floatLiteral: value.metal)
        result.faceCulling = .none
        if !value.grain.isEmpty {
            if textures[value.grain] == nil {
                let kind = value.grain
                let canvas = PixelCanvas.normalMap(from: { u, v in
                    if kind == "wood" { return sin(v * 240 + sin(u * 10) * 3) * 0.35 + sin(v * 690 + u * 8) * 0.15 }
                    if kind == "tile" { return (u * 8).truncatingRemainder(dividingBy: 1) < 0.06 || (v * 8).truncatingRemainder(dividingBy: 1) < 0.06 ? 0 : 0.6 }
                    return sin(u * 971 + sin(v * 813)) * cos(v * 1139 + u * 531) * 0.35
                }, size: 256, strength: kind == "tile" ? 0.003 : 0.0018)
                if let cg = canvas.makeImage(), let texture = try? TextureResource(image: cg, options: .init(semantic: .normal)) {
                    textures[kind] = .init(texture)
                }
            }
            result.normal = .init(texture: textures[value.grain])
        }
        return result
    }
}

extension UIColor {
    convenience init(snakesHex value: UInt32) {
        self.init(red: CGFloat((value >> 16) & 255)/255, green: CGFloat((value >> 8) & 255)/255, blue: CGFloat(value & 255)/255, alpha: 1)
    }
}
