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
    private let effectRests: [String: Transform]
    private var activeLift: Int?
    private var liftProgress: [Int: Float] = [:]
    private var liftReturns: [Int: Task<Void, Never>] = [:]

    init(map: Snakes.MapID, seats: [SnakesTableModel.Seat]) {
        builder = SnakesBoardBuilder(map: map)
        effectRests = Dictionary(uniqueKeysWithValues: (Array(builder.lifts.values) + builder.gears + builder.waves).map { ($0.name, $0.transform) })
        for seat in seats {
            let token = SnakesTokenMesh.make(seat.token, seat: seat.seat)
            builder.root.addChild(token); tokens[seat.seat] = token
        }
        setCamera(top: false)
        update(model: .init(map: map, seats: seats, mySeat: 0, order: seats.map(\.seat), dice: nil, canRoll: false,
                            showsIntro: false, wavesIn: nil, round: 1, events: [], result: nil), motion: nil)
    }

    deinit { for task in liftReturns.values { task.cancel() } }

    func attach(to content: some RealityViewContentProtocol) { content.add(builder.root); content.add(camera) }

    func observeFrames(in content: some RealityViewContentProtocol, metrics: SnakesSceneMetrics?, onReady: @escaping @MainActor () -> Void = {}) {
        var frames = 0
        var ready: (@MainActor () -> Void)? = onReady
        subscription = content.subscribe(to: SceneEvents.Update.self) { [weak self,weak metrics] event in
            guard let self else { return }
            frames += 1
            if frames == 3 { ready?(); ready = nil }
            metrics?.record(event.deltaTime,builder: self.builder,moving: self.motionID != nil)
        }
    }

    func setCamera(top: Bool,aspect: Float = 1,view: SnakesBoardCamera = SnakesBoardCamera()) {
        let pose = view.pose(top: top, aspect: aspect)
        var lens = OrthographicCameraComponent()
        lens.scale = pose.scale
        lens.scaleDirection = .horizontal; lens.near = 0.1; lens.far = 100
        camera.components.set(lens)
        camera.look(at: pose.target, from: pose.eye, relativeTo: nil)
    }

    func update(model: SnakesTableModel, motion: SnakesPlayback.Motion?, reduced: Bool = false) {
        let riding: Int? = if !reduced, model.map == .ice, let motion, case .climbed(_, let from, _) = motion.event { from } else { nil }
        if reduced {
            for from in builder.lifts.keys { returnLift(from, immediately: true) }
        } else if let activeLift, activeLift != riding {
            returnLift(activeLift, immediately: false)
        }
        if let riding { liftReturns.removeValue(forKey: riding)?.cancel() }
        activeLift = riding
        let cells = Dictionary(uniqueKeysWithValues: model.seats.filter { !$0.left }.map { ($0.seat,$0.cell) })
        if let motion, motion.id != motionID {
            starts = tokens.mapValues(\.position); motionID = motion.id
        }
        for (seat, token) in tokens {
            token.isEnabled = cells[seat] != nil
            guard token.isEnabled else { continue }
            token.scale = .one
            token.orientation = simd_quatf(angle: 0,axis: [0,1,0])
            token.position = SnakesGeometry.tokenPoint(seat: seat, cells: cells, map: model.map)
        }
        for wave in builder.waves { wave.isEnabled = false }
        guard !reduced, let motion else { motionID = nil; return }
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
            // 두 좌석 미끄럼틀은 중앙 받침을 타고, 나머지 내리막은 홈 바닥에 붙인다.
            let rideHeight: Float = lift ? 0.12 : up || (model.map == .gym && from == 30) ? 0.08 : 0
            tokens[seat]?.position = p + [0,rideHeight,0]
            tokens[seat]?.scale = SIMD3(repeating: lift ? 0.55 : 1)
            tokens[seat]?.orientation = simd_quatf(angle: up ? 0 : sin(u * .pi)*0.12,axis: [0,0,1])
            if lift, let vehicle = builder.lifts[from], let rest = effectRests[vehicle.name] {
                vehicle.position = rest.translation + p - curve.point(0.48); liftProgress[from] = u
            }
            for (i,gear) in builder.gears.enumerated() { gear.orientation = effectRests[gear.name]!.rotation * simd_quatf(angle: u * .pi * (i.isMultiple(of: 2) ? 1 : -1),axis: [0,0,1]) }
        case .iceSlid(let seat, let path): move(seat,path: path,hop: 0)
        case .conveyed(let seat, let path):
            move(seat,path: path,hop: 0)
            for (i,gear) in builder.gears.enumerated() { gear.orientation = effectRests[gear.name]!.rotation * simd_quatf(angle: u * .pi * (i.isMultiple(of: 2) ? 1 : -1),axis: [0,0,1]) }
        case .cratered(let seat, _, let to): move(seat,path: [to],hop: 0.08)
        case .wave(let pushes):
            for wave in builder.waves { wave.isEnabled = true; wave.position = effectRests[wave.name]!.translation + [0, 0, u*1.7] }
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

    private func returnLift(_ from: Int, immediately: Bool) {
        liftReturns.removeValue(forKey: from)?.cancel()
        guard let vehicle = builder.lifts[from], let to = builder.board.ups[from], let resting = effectRests[vehicle.name] else { return }
        let curve = SnakesGeometry.route(from: from, to: to, map: .ice, up: true)
        let rest: Float = 0.48
        guard !immediately else {
            vehicle.transform = resting; liftProgress[from] = rest
            return
        }
        let start = liftProgress[from] ?? rest
        liftReturns[from] = Task { [weak self, weak vehicle] in
            let began = ContinuousClock.now
            do {
                while true {
                    try Task.checkCancellation()
                    guard let vehicle else { return }
                    let elapsed = began.duration(to: .now)
                    let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
                    let u = Float(min(1, seconds / 0.32))
                    vehicle.position = resting.translation + curve.point(start + (rest - start) * u * u * (3 - 2 * u)) - curve.point(rest)
                    if u >= 1 { self?.liftReturns[from] = nil; return }
                    try await Task.sleep(for: .milliseconds(16))
                }
            } catch { }
        }
    }
}
