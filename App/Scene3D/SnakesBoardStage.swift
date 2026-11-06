import RealityKit
import SwiftUI
import GameCore
import simd

@MainActor
final class SnakesBoardStage {
    let builder: SnakesBoardBuilder
    let camera = Entity()
    private(set) var tokens: [Int: Entity] = [:]
    private var motionID: Int?
    private var starts: [Int: SIMD3<Float>] = [:]
    private var subscription: EventSubscription?

    init(map: Snakes.MapID, seats: [SnakesTableModel.Seat]) {
        builder = SnakesBoardBuilder(map: map)
        for seat in seats {
            let token = SnakesTokenMesh.make(seat.token, seat: seat.seat)
            builder.root.addChild(token); tokens[seat.seat] = token
        }
        setCamera(top: false)
        update(model: .init(map: map, seats: seats, mySeat: 0, order: seats.map(\.seat), dice: nil, canRoll: false,
                            showsIntro: false, wavesIn: nil, round: 1, events: [], result: nil), motion: nil)
    }

    func attach(to content: some RealityViewContentProtocol) { content.add(builder.root); content.add(camera) }

    func observeFrames(in content: some RealityViewContentProtocol, metrics: SnakesSceneMetrics?) {
        guard let metrics else { return }
        subscription = content.subscribe(to: SceneEvents.Update.self) { [weak self,weak metrics] event in
            guard let self,let metrics else { return }
            metrics.record(event.deltaTime,builder: self.builder,moving: self.motionID != nil)
        }
    }

    func setCamera(top: Bool,aspect: Float = 1) {
        var lens = OrthographicCameraComponent()
        // RealityKit의 scale은 반폭이므로 시안의 가로 시야 16.6을 절반으로 넣는다.
        lens.scale = max(top ? 6.65 : 8.3,(top ? 7.1 : 6.5)/max(0.1,aspect))
        lens.scaleDirection = .horizontal; lens.near = 0.1; lens.far = 100
        camera.components.set(lens)
        camera.look(at: [0,0.4,0], from: top ? [0,28,0.01] : [9.5,18,22], relativeTo: nil)
    }

    func update(model: SnakesTableModel, motion: SnakesPlayback.Motion?) {
        let cells = Dictionary(uniqueKeysWithValues: model.seats.filter { !$0.left }.map { ($0.seat,$0.cell) })
        if let motion, motion.id != motionID {
            starts = tokens.mapValues(\.position); motionID = motion.id
        }
        for (seat, token) in tokens {
            token.isEnabled = cells[seat] != nil
            guard token.isEnabled else { continue }
            token.scale = SIMD3(repeating: cells.values.filter { $0 == cells[seat] }.count > 1 ? 0.74 : 1)
            token.orientation = simd_quatf(angle: 0,axis: [0,1,0])
            token.position = SnakesGeometry.tokenPoint(seat: seat, cells: cells, map: model.map)
        }
        for wave in builder.waves { wave.isEnabled = false }
        guard let motion else { motionID = nil; return }
        let u = motion.progress
        func move(_ seat: Int, path: [Int], hop: Float) {
            guard let token = tokens[seat], !path.isEmpty else { return }
            let points = [starts[seat] ?? token.position] + path.map { SnakesGeometry.point($0,map: model.map) + [0,0.035,0] }
            let progress = u * Float(points.count-1), index = min(points.count-2,Int(progress)), f = progress-Float(index)
            token.position = simd_mix(points[index],points[index+1],SIMD3(repeating: f)) + [0,sin(u * .pi)*hop,0]
        }
        switch motion.event {
        case .walked(let seat, let path): move(seat,path: path,hop: 0.18)
        case .climbed(let seat, let from, let to), .descended(let seat, let from, let to):
            let up = to > from, curve = SnakesGeometry.route(from: from,to: to,map: model.map,up: up)
            let p = curve.point(up ? u : u*u*(3-2*u))
            let lift = up && model.map == .ice
            tokens[seat]?.position = p + [0,lift ? 0.28 : 0.08,0]
            tokens[seat]?.scale = SIMD3(repeating: lift ? 0.55 : 1)
            tokens[seat]?.orientation = simd_quatf(angle: up ? 0 : sin(u * .pi)*0.12,axis: [0,0,1])
            if lift { builder.lifts[from]?.position = p }
            for (i,gear) in builder.gears.enumerated() { gear.orientation = simd_quatf(angle: u * .pi * (i.isMultiple(of: 2) ? 1 : -1),axis: [0,0,1]) }
        case .iceSlid(let seat, let path): move(seat,path: path,hop: 0)
        case .conveyed(let seat, let path):
            move(seat,path: path,hop: 0)
            for (i,gear) in builder.gears.enumerated() { gear.orientation = simd_quatf(angle: u * .pi * (i.isMultiple(of: 2) ? 1 : -1),axis: [0,0,1]) }
        case .cratered(let seat, _, let to): move(seat,path: [to],hop: 0.08)
        case .wave(let pushes):
            for wave in builder.waves { wave.isEnabled = true; wave.position.z = u*1.7 }
            for push in pushes { move(push.seat,path: [push.to],hop: 0.18) }
        case .stacked(_,let seats):
            for seat in seats { if let token = tokens[seat], let start = starts[seat] { token.position = simd_mix(start,token.position,SIMD3(repeating: u*u*(3-2*u))) } }
        case .left(let seat):
            tokens[seat]?.scale *= SIMD3(repeating: max(0,1-u))
            tokens[seat]?.position.y += 0.65*u
        case .won(let seat), .lastStanding(let seat):
            tokens[seat]?.scale *= SIMD3(repeating: 1+0.25*sin(u * .pi))
            tokens[seat]?.position.y += 0.5*sin(u * .pi)
        default: break
        }
    }
}
