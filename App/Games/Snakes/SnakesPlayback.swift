import Foundation
import Observation
import GameCore

/// 규칙 사건의 순서와 소리를 지키며 한 묶음이 끝날 때 세션에 한 번 알린다.
@MainActor @Observable
final class SnakesPlayback {
    struct Motion: Equatable {
        let id: Int
        let event: Snakes.Event
        var progress: Float
    }
    private(set) var model: SnakesTableModel
    private(set) var isPlaying = false
    private(set) var motion: Motion?
    private(set) var reduceMotion = false
    private(set) var waveWarning = false
    private var lastReceived: SnakesTableModel?
    private var queue: [(target: SnakesTableModel, speed: Double)] = []
    private var task: Task<Void,Never>?
    private var generation = 0
    private var serial = 0
    private let onSound: (SnakesSound) -> Void
    private let onPresented: () -> Void

    init(model: SnakesTableModel, onSound: @escaping (SnakesSound) -> Void = { SnakesSounds.play($0) }, onPresented: @escaping () -> Void = {}) {
        self.model = Self.rewind(model); self.onSound = onSound; self.onPresented = onPresented
    }

    func setReduceMotion(_ value: Bool) { reduceMotion = value; if value { motion = nil } }

    func receive(_ target: SnakesTableModel, reduced: Bool, speed: Double = 1) {
        setReduceMotion(reduced)
        if let lastReceived, Self.identity(lastReceived) == Self.identity(target) {
            self.lastReceived = target
            if !isPlaying { model = target }
            return
        }
        if lastReceived == nil { model = Self.rewind(target) }
        lastReceived = target
        queue.append((target,max(0,speed)))
        guard !isPlaying else { return }
        isPlaying = true; generation += 1
        let run = generation
        task = Task { [weak self] in await self?.drain(run) }
    }

    /// 덮개 뒤의 사건은 현재 상태로 바로 반영하고 재생 대기열을 비운다.
    func synchronize(_ target: SnakesTableModel, notify: Bool = false) {
        cancel()
        model = target; lastReceived = target
        if notify { onPresented() }
    }

    func cancel() {
        generation += 1; task?.cancel(); task = nil; queue = []
        isPlaying = false; motion = nil; waveWarning = false; lastReceived = nil
    }
    func waitUntilIdle() async { await task?.value }

    private static func identity(_ value: SnakesTableModel) -> SnakesTableModel {
        var copy = value
        // 접속·정산·입력 잠금·좌석 보유금은 같은 사건의 새 굴림이 아니다. 최신 값은 완료할 때도 반영한다.
        copy.result = nil; copy.online = nil; copy.canRoll = false; copy.showsIntro = false
        for index in copy.seats.indices { copy.seats[index].money = nil }
        return copy
    }

    private func drain(_ run: Int) async {
        do {
            while !queue.isEmpty {
                try Task.checkCancellation()
                guard run == generation else { return }
                let job = queue.removeFirst()
                model.result = nil; model.canRoll = false
                for event in job.target.events {
                    try Task.checkCancellation()
                    switch event {
                    case .rolled(let seat,let dice):
                        for i in model.seats.indices { model.seats[i].isTurn = model.seats[i].seat == seat }
                        model.dice = dice
                        onSound(.rollA)
                        try await animate(event,seconds: 0.86*job.speed)
                        onSound(.land)
                    case .walked(let seat,let path):
                        for cell in path {
                            let step = Snakes.Event.walked(seat: seat,path: [cell])
                            emit(step,job.target)
                            try await animate(step,seconds: 0.125*job.speed)
                            place(seat,cell)
                        }
                    case .climbed(let seat,_,let to), .descended(let seat,_,let to):
                        emit(event,job.target)
                        try await animate(event,seconds: Self.duration(event,map: job.target.map)*job.speed)
                        place(seat,to)
                    case .iceSlid(let seat,let path), .conveyed(let seat,let path):
                        emit(event,job.target)
                        try await animate(event,seconds: Self.duration(event,map: job.target.map)*job.speed)
                        if let cell = path.last { place(seat,cell) }
                    case .cratered(let seat,_,let to):
                        emit(event,job.target)
                        try await animate(event,seconds: 0.65*job.speed)
                        place(seat,to)
                    case .wave(let pushes):
                        waveWarning = true
                        try await pause(0.65*job.speed)
                        waveWarning = false
                        emit(event,job.target)
                        try await animate(event,seconds: 1.2*job.speed)
                        let before = Dictionary(uniqueKeysWithValues: model.seats.map { ($0.seat, $0.cell) })
                        for push in pushes { place(push.seat,push.to) }
                        // 규칙 사건은 굴린 말이 내린 칸에서만 겹침을 내므로, 파도에 밀려 새로 겹친 말은 여기서 겹침을 낸다.
                        for stack in Self.newStacks(after: pushes, before: before, seats: model.seats) {
                            emit(stack,job.target)
                            try await animate(stack,seconds: Self.duration(stack,map: job.target.map)*job.speed)
                        }
                    case .roundEnded(let round): model.round = round+1
                    case .turn(let seat):
                        for i in model.seats.indices { model.seats[i].isTurn = model.seats[i].seat == seat }
                    case .left(let seat):
                        emit(event,job.target)
                        try await animate(event,seconds: Self.duration(event,map: job.target.map)*job.speed)
                        if let i = model.seats.firstIndex(where: { $0.seat == seat }) {
                            model.seats[i].left = true; model.seats[i].isTurn = false
                        }
                    default:
                        emit(event,job.target)
                        try await animate(event,seconds: Self.duration(event,map: job.target.map)*job.speed)
                    }
                    motion = nil
                }
                try Task.checkCancellation()
                guard run == generation else { return }
                model = lastReceived.map { Self.identity($0) == Self.identity(job.target) ? $0 : job.target } ?? job.target
                motion = nil
                // 동작 줄이기는 말을 곧바로 결과 칸에 놓지만, 소리는 한 줄로 이어 나므로 사건 길이만큼 기다린 뒤에 알린다.
                // 그러지 않으면 컴퓨터가 곧바로 이어 굴려 소리가 판보다 점점 늦어진다.
                if reduceMotion {
                    let total = job.target.events.map { Self.duration($0, map: job.target.map) }.reduce(0, +) * job.speed
                    if total > 0 { try await Task.sleep(for: .seconds(total)) }
                    guard run == generation else { return }
                }
                onPresented()
            }
        } catch { }
        guard run == generation else { return }
        isPlaying = false; motion = nil; waveWarning = false; task = nil
    }

    private func emit(_ event: Snakes.Event, _ target: SnakesTableModel) {
        for sound in SnakesSounds.sounds(for: event,map: target.map,mySeat: target.mySeat) { onSound(sound) }
    }

    /// 파도 뒤 밀린 말이 선 칸마다, 파도 전 서로 다른 칸에 있던 말이 함께 서게 되었으면 그 칸의 겹침(나간 좌석 빼고 오름차순).
    static func newStacks(after pushes: [Snakes.Push], before: [Int: Int], seats: [SnakesTableModel.Seat]) -> [Snakes.Event] {
        var cells: [Int] = []
        for push in pushes where !cells.contains(push.to) { cells.append(push.to) }
        return cells.compactMap { cell in
            let together = seats.filter { $0.cell == cell && !$0.left }.map(\.seat).sorted()
            guard together.count > 1, Set(together.compactMap { before[$0] }).count > 1 else { return nil }
            return .stacked(cell: cell, seats: together)
        }
    }

    private func place(_ seat: Int, _ cell: Int) {
        if let i = model.seats.firstIndex(where: { $0.seat == seat }) { model.seats[i].cell = cell }
    }

    private func animate(_ event: Snakes.Event, seconds: Double) async throws {
        serial += 1
        if reduceMotion || seconds <= 0 { try Task.checkCancellation(); return }
        let start = ContinuousClock.now
        motion = .init(id: serial,event: event,progress: 0)
        while !reduceMotion {
            try Task.checkCancellation()
            let elapsed = start.duration(to: .now)
            let time = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds)/1e18
            let progress = Float(min(1,time/seconds))
            motion = .init(id: serial,event: event,progress: progress)
            if progress >= 1 { break }
            try await Task.sleep(for: .seconds(min(1.0/60,seconds-time)))
        }
    }

    private func pause(_ seconds: Double) async throws {
        if !reduceMotion && seconds > 0 { try await Task.sleep(for: .seconds(seconds)) }
        else { try Task.checkCancellation() }
    }

    static func duration(_ event: Snakes.Event, map: Snakes.MapID) -> Double {
        switch event {
        case .rolled: 0.86
        case .walked(_,let path): Double(path.count)*0.125
        case .climbed:
            switch map { case .gym: 1.08; case .ice: 1.12; case .pool: 1.05; case .workshop: 1.25; case .moon: 1.4 }
        case .descended:
            switch map { case .gym: 1.25; case .ice: 1.32; case .pool: 1.38; case .workshop: 1.1; case .moon: 1.5 }
        case .iceSlid: 0.75
        case .conveyed: 0.56
        case .cratered: 0.65
        case .wave: 1.2
        case .stacked: 0.18
        case .double: 0.37
        case .bounced: 0.27
        case .won, .lastStanding: 0.65
        case .left: 0.32
        case .roundEnded, .turn: 0
        }
    }

    /// 완료 모형을 처음 받았을 때만 공개 경로를 역으로 풀어 출발 칸을 복원한다.
    private static func rewind(_ target: SnakesTableModel) -> SnakesTableModel {
        var copy = target
        copy.result = nil
        func place(_ seat: Int,_ cell: Int) {
            if let i = copy.seats.firstIndex(where: { $0.seat == seat }) { copy.seats[i].cell = cell }
        }
        for event in target.events.reversed() {
            switch event {
            case .climbed(let seat,let from,_), .descended(let seat,let from,_), .cratered(let seat,let from,_): place(seat,from)
            case .iceSlid(let seat,let path), .conveyed(let seat,let path): if let first = path.first { place(seat,first-1) }
            case .wave(let pushes): for push in pushes { place(push.seat,push.from) }
            case .walked(let seat,let path):
                if let first = path.first {
                    // 끝나지 않은 판은 99칸 이하에서 출발하므로 첫걸음은 항상 앞으로 간다.
                    place(seat,first-1)
                }
            case .rolled(let seat,_):
                copy.dice = nil
                for i in copy.seats.indices { copy.seats[i].isTurn = copy.seats[i].seat == seat }
            case .left(let seat):
                if let i = copy.seats.firstIndex(where: { $0.seat == seat }) { copy.seats[i].left = false }
            default: break
            }
        }
        return copy
    }
}
