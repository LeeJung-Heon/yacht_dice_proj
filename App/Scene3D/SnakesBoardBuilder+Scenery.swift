import RealityKit
import GameCore
import simd

/// 큰 소품은 판 뒤와 양옆에 두어 칸과 말의 이동을 가리지 않는다.
extension SnakesBoardBuilder {
    func gymProps() {
        let red = SnakesMaterial(color: 0xDC5136, roughness: 0.37, metal: 0.1)
        let blue = SnakesMaterial(color: 0x347994, roughness: 0.36, metal: 0.12)
        let yellow = SnakesMaterial(color: 0xF4BF39, roughness: 0.35)
        for (x,z,s): (Float,Float,Float) in [(-5.35,-4.2,1.25),(-5.6,-1.7,0.85),(5.4,-4.9,1.1),(5.5,2.8,0.7)] {
            fixed.cylinder([x,0.7*s,z], 0.12*s, 1.4*s, .init(color: 0x84654B, roughness: 0.92))
            for i in 0..<3 {
                let a = Float(i)*2.2
                fixed.ball([x+cos(a)*0.25*s,(1.4+Float(i)*0.16)*s,z+sin(a)*0.28*s], SIMD3(repeating: 0.6*s),
                           .init(color: [0x6A946B,0x91AF79,0xB4C88A][i], roughness: 0.92))
            }
        }
        for x: Float in [-3.9,-2.2,-0.5] { for z: Float in [-5.3,-4.85] { fixed.rod([x,0.65,z],[x,2.65,z],0.065,red) } }
        for y: Float in [1.15,1.85,2.65] { for z: Float in [-5.3,-4.85] { fixed.rod([-3.9,y,z],[-0.5,y,z],0.055,red) } }
        for i in 0...10 { let x = -3.9+Float(i)*0.34; fixed.rod([x,2.65,-5.3],[x,2.65,-4.85],0.035,blue) }
        fixed.box([-3.05,1.8,-5.12],[1.7,0.13,0.85],yellow)
        fixed.box([-0.5,2,-5.12],[0.9,0.12,0.95],blue)
        for i in 0..<6 { fixed.rod([-0.8,1.1+Float(i)*0.2,-4.75],[-0.2,1.1+Float(i)*0.2,-4.75],0.035,.white) }
        let rope = SnakesMaterial(color: 0xE9DFBE)
        for i in 0..<6 { let x = -3.8+Float(i)*0.3; fixed.rod([x,0.85,-4.8],[x,1.75,-4.8],0.018,rope) }
        for i in 0..<5 { let y = 0.9+Float(i)*0.22; fixed.rod([-3.8,y,-4.8],[-2.3,y,-4.8],0.018,rope) }
        fixed.trough(.init(points: [[-0.5,2,-5],[0.4,1.6,-5.2],[1.2,0.8,-5],[2,0.72,-4.9]]), width: 0.6, material: yellow, edge: yellow)
        for x: Float in [2.7,4.4] { fixed.rod([x,0.4,-5.25],[x,2.3,-5.25],0.065,blue) }
        fixed.rod([2.7,2.3,-5.25],[4.4,2.3,-5.25],0.07,blue)
        for x: Float in [3.25,3.85] { fixed.rod([x,2.3,-5.25],[x,1,-5.25],0.018,.steel) }
        fixed.box([3.55,1,-5.25],[0.8,0.1,0.35],red)
        fixed.box([-3,-0.01,5.25],[1.4,0.1,0.38],.init(color: 0xCF955F, roughness: 0.85, grain: "wood"))
        for x: Float in [-3.5,-2.5] { fixed.box([x,-0.25,5.25],[0.09,0.4,0.25],blue) }
    }

    func iceProps() {
        let materials: [SnakesMaterial] = [0x68AFC9,0xA1D9E7,0x4C94B3,0xBCE5ED].map { .init(color: $0, roughness: 0.25, metal: 0.13, grain: "grain") }
        for i in 0..<12 {
            let x = -5.45+Float(i)*0.91, h = 1.5+Float((i*7)%11)*0.2, z: Float = -5.25+Float(i%3)*0.08
            let rotation = simd_quatf(angle: Float(i)*0.7, axis: [0,1,0])
            fixed.cylinder([x,h/2-0.15,z],0.65,h,materials[i%4],top: 0.43,segments: 5,rotation: rotation)
            fixed.cylinder([x,h-0.04,z],0.49,0.24,.white,top: 0,segments: 5,rotation: rotation)
        }
        for i in 0..<7 { fixed.ball([-5.35,0.3+Float(i%3)*0.1,-3.8+Float(i)*1.28],[0.4,0.7+Float(i%3)*0.3,0.64],materials[i%4]) }
        for i in 0..<9 { fixed.box([-4.5+Float(i)*1.1,-0.55,5.65],[0.55,1.35,0.53],materials[i%4],rotation: simd_quatf(angle: Float(i%3-1)*0.12, axis: [0,0,1])) }
        let station = SnakesMaterial(color: 0xE56351, roughness: 0.32, metal: 0.14)
        for x: Float in [1.9,3.8] { fixed.rod([x,0.6,-5],[x,3.1,-5],0.1,.steel) }
        fixed.box([2.85,3,-5],[2.2,0.23,0.8],station)
        fixed.box([2.85,3.17,-5],[2.4,0.1,1],.white)
        fixed.pipe([[2.2,2.7,-5],[3.6,2,-4.8],[5.3,1.5,-2.5]],0.028,.steel,curved: true)
        fixed.box([4.5,1.7,-3.8],[0.62,0.6,0.6],station)
        fixed.box([4.5,1.83,-3.49],[0.47,0.24,0.02],.init(color: 0x24576E, roughness: 0.15, metal: 0.4))
        fixed.rod([4.5,2,-3.8],[4.5,2.45,-3.8],0.035,.steel)
        for z: Float in [-2.05,1.95] { fixed.pipe([[-5.7,-0.1,z],[-5.05,0.1,z-0.3],[-4.9,0.14,z-0.65]],0.05,.init(color: 0x1B5675, roughness: 0.3),curved: true) }
    }

    func poolProps() {
        let cream = SnakesMaterial(color: 0xFFF6DF, roughness: 0.4)
        let coral = SnakesMaterial(color: 0xEE7655, roughness: 0.27)
        let aqua = SnakesMaterial(color: 0x259DB5, roughness: 0.24)
        for x: Float in [-5.2,5.2] { fixed.box([x,0.2,0],[0.28,0.35,10.5],cream) }
        for z: Float in [-5.25,5.25] { fixed.box([0,0.2,z],[10.5,0.35,0.28],cream) }
        for range in board.water {
            let row = Snakes.grid(range.lowerBound).row
            let y = 0.1+Float(row)*SnakesGeometry.height(map), z = 4-Float(row)
            fixed.box([0,y-0.17,z],[10.1,0.08,2.1],.init(color: 0x168FA9, roughness: 0.15, metal: 0.25, grain: "tile"))
            for j in 0..<7 {
                let points = (0...28).map { k -> SIMD3<Float> in
                    [-5+Float(k)*10/28,y-0.1+sin(Float(k+j))*0.025,z-0.85+Float(j)*0.28+sin(Float(k)*0.7+Float(j))*0.045]
                }
                fixed.pipe(points,0.01,.init(color: 0xB5F2ED, roughness: 0.2))
            }
            let batch = SnakesMeshBatch()
            for k in 0..<3 {
                let points = (0...30).map { i -> SIMD3<Float> in [-5+Float(i)/3,y+0.16+sin(Float(i)*0.3)*0.07,z-0.75+Float(k)*0.17] }
                batch.pipe(points,0.045-Float(k)*0.01,.init(color: 0xD8FFF0, roughness: 0.25))
            }
            let wave = addEffect(batch, name: "wave.\(row)"); wave.isEnabled = false; waves.append(wave)
        }
        for x: Float in [-3.3,-2.2] { for z: Float in [-5.4,-4.9] { fixed.rod([x,0.25,z],[x,2.65,z],0.065,.steel) } }
        fixed.box([-2.75,2.65,-5.15],[1.5,0.16,1.1],aqua)
        for i in 0..<10 { let y = 0.4+Float(i)*0.23; fixed.rod([-3.25,y,-4.75],[-2.8,y,-4.75],0.028,.steel) }
        fixed.trough(.init(points: [[-2.5,2.7,-5.15],[-1.2,2.4,-5.3],[0.2,1.8,-5.65],[1.15,1.25,-5.1],[0.3,0.65,-4.9]]), width: 0.62, material: coral, edge: .init(color: 0xF5C556, roughness: 0.32))
        for (x,z): (Float,Float) in [(1.9,-5.2),(4.1,-5.1)] {
            fixed.rod([x,0.3,z],[x,1.9,z],0.035,.white)
            fixed.cylinder([x,1.9,z],0.77,0.37,.init(color: 0xF1C751, roughness: 0.65),top: 0,segments: 10)
            fixed.box([x,0.55,z+0.4],[0.8,0.12,0.9],.white)
        }
        for (x,z): (Float,Float) in [(-5.45,-3.8),(5.55,-2.9)] {
            fixed.rod([x,0.3,z],[x-0.16,2.5,z],0.1,.init(color: 0xAD8652))
            for i in 0..<6 {
                let a = Float(i) * .pi / 3
                fixed.ball([x+cos(a)*0.4,2.6,z+sin(a)*0.4],[0.48,0.086,0.22],.init(color: i.isMultiple(of: 2) ? 0x70B67B : 0x4E9B78))
            }
        }
        fixed.ring([-4.3,0.32,5.17],0.29,0.1,coral)
        fixed.box([3.3,0.32,5.25],[1.3,0.12,0.48],.white)
    }

    func workshopProps() {
        let iron = SnakesMaterial(color: 0x314D49, roughness: 0.5, metal: 0.55, grain: "grain")
        fixed.box([0,-0.75,5.65],[9.6,0.66,0.2],.init(color: 0x89613C, roughness: 0.65, grain: "wood"))
        for x: Float in [-4.3,-2.2,0,2.2,4.3] { fixed.cylinder([x,-0.7,5.78],0.06,0.04,.gold,rotation: simd_quatf(angle: .pi/2,axis: [1,0,0])) }
        for (x,y,z,r): (Float,Float,Float,Float) in [(-3.5,1.35,-5.3,1.2),(-1.5,1,-5.3,0.78),(0.05,1.85,-5.5,1.05)] {
            let batch = SnakesMeshBatch()
            batch.cylinder(.zero,r,0.14,.gold,segments: 24,rotation: simd_quatf(angle: .pi/2,axis: [1,0,0]))
            batch.cylinder([0,0,0.1],r*0.24,0.26,.gold,rotation: simd_quatf(angle: .pi/2,axis: [1,0,0]))
            for i in 0..<16 {
                let a = Float(i) * .pi / 8
                batch.box([cos(a)*r,sin(a)*r,0],[r*0.24,r*0.19,0.19],.gold,rotation: simd_quatf(angle: a,axis: [0,0,1]))
            }
            let gear = addEffect(batch,name: "gear.\(gears.count)"); gear.position = [x,y,z]; gears.append(gear)
            fixed.rod([x,-0.1,z],[x,y,z],0.14,iron)
        }
        for x: Float in [3.1,4.45] {
            fixed.cylinder([x,1.25,-5.2],0.42,2.5,iron)
            for y: Float in [0.4,1,1.8,2.4] { fixed.cylinder([x,y,-5.2],0.45,0.09,.gold) }
            fixed.cylinder([x,2.6,-5.2],0.53,0.17,iron)
        }
        fixed.pipe([[3.1,2.8,-5.2],[3.1,3.15,-5.2],[4.45,3.15,-5.2],[4.45,2.8,-5.2]],0.1,.gold,curved: true)
        fixed.box([-5.3,0.55,0],[0.65,1.5,3.2],iron)
        for z: Float in [-1.1,0,1.1] { fixed.ring([-5.3,0.7,z],0.33,0.08,.gold,vertical: true) }
        let rotation = simd_quatf(angle: .pi/2,axis: [1,0,0])
        fixed.cylinder([5.2,0.9,0.1],0.43,0.15,.gold,rotation: rotation)
        fixed.cylinder([5.2,0.9,0.2],0.34,0.03,.white,rotation: rotation)
        fixed.rod([5.2,0.9,0.23],[5.1,1.15,0.23],0.025,iron)
        fixed.rod([5.25,0.1,-2.8],[5.25,2.6,-2.8],0.055,iron)
        fixed.rod([5.25,2.6,-2.8],[4.7,2.9,-2.8],0.06,iron)
        fixed.cylinder([4.7,2.8,-2.8],0.35,0.24,iron,top: 0.12)
        fixed.cylinder([4.7,2.66,-2.8],0.28,0.02,.init(color: 0xFFE5A1,roughness: 0.4))
    }

    func crater(_ center: SIMD3<Float>, radius: Float, height: Float) {
        let profile: [SIMD2<Float>] = [[0.01,0],[radius*0.45,0.03],[radius*0.76,height*0.74],[radius,height],[radius*1.22,0.05]]
        fixed.add(.init(color: 0x7C878D,roughness: 0.95,grain: "grain")) { mesh in
            mesh.surface(rows: profile.count-1,columns: 24) { row,col in
                let a = Float(col)/24 * 2 * .pi, p = profile[row]
                return center + [cos(a)*p.x,p.y,sin(a)*p.x]
            }
        }
        fixed.cylinder(center + [0,0.015,0],radius*0.45,0.02,.init(color: 0x414F5A,roughness: 0.93))
    }

    func moonProps() {
        let rock = SnakesMaterial(color: 0x7C878D,roughness: 0.95,grain: "grain")
        let dark = SnakesMaterial(color: 0x414F5A,roughness: 0.93)
        let foil = SnakesMaterial(color: 0xC7A357,roughness: 0.26,metal: 0.8,grain: "grain")
        for (x,z,r,h): (Float,Float,Float,Float) in [(-3.1,-6,0.75,0.65),(5.65,-3.8,0.48,0.45),(5.65,2.7,0.45,0.3),(-5.6,2.3,0.36,0.25)] { crater([x,0.17,z],radius: r,height: h) }
        let c = SIMD3<Float>(0.3,1,-5.1)
        fixed.cylinder(c + [0,0.3,0],0.63,0.55,foil,top: 0.58,segments: 8)
        fixed.box(c + [0,0.98,0],[0.83,0.8,0.78],.white)
        fixed.box(c + [0,1.05,0.41],[0.5,0.26,0.025],.init(color: 0x203E55,roughness: 0.15,metal: 0.5))
        fixed.cylinder(c + [0,1.5,0],0.17,0.3,.steel,top: 0.11)
        for dx: Float in [-1,1] { for dz: Float in [-1,1] {
            fixed.rod(c + [dx*0.42,0.65,dz*0.42],c + [dx*0.91,-0.25,dz*0.85],0.055,foil)
            fixed.cylinder(c + [dx*0.91,-0.27,dz*0.85],0.24,0.07,foil)
            fixed.rod(c + [dx*0.2,0.13,dz*0.2],c + [dx*0.85,-0.18,dz*0.8],0.03,.steel)
        } }
        fixed.rod(c + [0.25,1.38,0],c + [0.25,2,0],0.025,.steel)
        fixed.ball(c + [0.25,1.9,0],[0.3,0.1,0.3],.white)
        for x: Float in [2.1,3.4] {
            fixed.rod([x,0.3,-5.15],[x,1.35,-5.15],0.05,.steel)
            let rotation = simd_quatf(angle: 0.38,axis: [1,0,0])
            fixed.box([x,1.5,-5.15],[1.05,0.06,1.3],.init(color: 0x274859,roughness: 0.22,metal: 0.55),rotation: rotation)
            for i in 0..<4 { fixed.box([x-0.42+Float(i)*0.28,1.56,-5.15],[0.014,0.014,1.3],.init(color: 0x7898A3,roughness: 0.5),rotation: rotation) }
        }
        for i in 0..<22 {
            let x = (i.isMultiple(of: 2) ? Float(-1) : 1)*(5.1+Float(i%5)*0.07), z = -4.4+Float((i*7)%23)*0.39, r = 0.08+Float(i%6)*0.03
            fixed.ball([x,0.05+r*0.4,z],[r,r*0.55,r],rock)
        }
        fixed.box([5.35,0.45,-0.9],[0.65,0.25,0.9],.white)
        for dx: Float in [-0.39,0.39] { for dz: Float in [-0.3,0.3] {
            fixed.cylinder([5.35+dx,0.24,-0.9+dz],0.18,0.13,dark,rotation: simd_quatf(angle: .pi/2,axis: [0,0,1]))
        } }
        fixed.rod([5.35,0.6,-0.9],[5.35,1.2,-0.9],0.025,.steel)
        fixed.ball([5.35,1.2,-0.9],SIMD3(repeating: 0.08),.white)
    }
}
