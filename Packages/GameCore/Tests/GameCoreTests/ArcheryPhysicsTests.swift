import Testing
@testable import GameCore

@Suite("활쏘기 결정적 비행")
struct ArcheryPhysicsTests {
    private let calm = Archery.Wind(x: 0, z: 0)
    private let still = Archery.Jitter(yaw: 0, pitch: 0)

    private func centered() throws -> Archery.Shot {
        for pitch in 0...3000 {
            let shot = Archery.Shot(yaw: 0, pitch: pitch, power: 300, holdMillis: 1000)
            if let impact = Archery.predictedImpact(shot, round: 1, wind: calm), abs(impact.y) < 10 {
                return shot
            }
        }
        throw CenterNotFound()
    }
    private struct CenterNotFound: Error {}

    @Test("20m 중심을 겨눌 수 있고 프레임 끝은 과녁 면의 탄착점이다")
    func center() throws {
        let flight = Archery.simulate(try centered(), distance: 20_000, wind: calm, jitter: still)
        #expect(Archery.score(impact: flight.impact).points == 10)
        #expect(flight.frames.last?.z == 20_000)
        #expect(flight.frames.last?.x == flight.impact?.x)
        #expect(flight.frames.last?.y == (flight.impact?.y ?? 0) + Archery.targetHeight)
        #expect(flight.frames.count > 10)
    }

    @Test("같은 수는 바람과 손떨림을 넣어도 모든 프레임이 같다")
    func deterministic() {
        let shot = Archery.Shot(yaw: -100, pitch: 800, power: 750, holdMillis: 3300)
        let wind = Archery.wind(seed: 29, round: 3, turn: 14)
        let jitter = Archery.jitter(seed: 29, turn: 14, holdMillis: 3300)
        let flight = Archery.simulate(shot, distance: 60_000, wind: wind, jitter: jitter)
        #expect(flight == Archery.simulate(shot, distance: 60_000, wind: wind, jitter: jitter))
        #expect(flight.steps <= 2400)
    }

    @Test("옆바람은 탄착점을 바람 방향으로 민다")
    func crosswind() throws {
        let shot = try centered()
        let a = try #require(Archery.predictedImpact(shot, round: 1, wind: calm))
        let b = try #require(Archery.predictedImpact(shot, round: 1, wind: .init(x: 2000, z: 0)))
        #expect(b.x > a.x + 50)
    }

    @Test("약한 화살은 60m 전에 땅에 닿고 충분한 세기는 60m를 넘는다")
    func range() {
        let weak = Archery.Shot(yaw: 0, pitch: 1000, power: 100, holdMillis: 1000)
        #expect(Archery.simulate(weak, distance: 60_000, wind: calm, jitter: still).impact == nil)
        let strong = Archery.Shot(yaw: 0, pitch: 1000, power: 1000, holdMillis: 1000)
        #expect(Archery.simulate(strong, distance: 60_000, wind: calm, jitter: still).impact != nil)
        let short = Archery.Shot(yaw: 0, pitch: 2000, power: 200, holdMillis: 1000)
        #expect(Archery.simulate(short, distance: 20_000, wind: calm, jitter: still).impact != nil)
    }

    @Test("2초 뒤 흔들림이 커지지만 상한을 넘지 않고 중심 조준도 늘 만점은 아니다")
    func jitter() throws {
        let shot = try centered()
        var perfect = 0
        var earlyMagnitude = 0
        var lateMagnitude = 0
        for seed in UInt32(0)..<100 {
            let early = Archery.jitter(seed: seed, turn: 0, holdMillis: 1000)
            let late = Archery.jitter(seed: seed, turn: 0, holdMillis: 3000)
            #expect(late == Archery.jitter(seed: seed, turn: 0, holdMillis: 3000))
            earlyMagnitude += abs(early.yaw) + abs(early.pitch)
            lateMagnitude += abs(late.yaw) + abs(late.pitch)
            let limit = Archery.jitter(seed: seed, turn: 0, holdMillis: 60_000)
            #expect(abs(limit.yaw) <= 130 && abs(limit.pitch) <= 130)
            let flight = Archery.simulate(shot, distance: 20_000, wind: calm, jitter: early)
            if Archery.score(impact: flight.impact).points == 10 { perfect += 1 }
        }
        #expect(lateMagnitude > earlyMagnitude)
        #expect(perfect < 100)
        #expect(perfect > 0)
    }

    @Test("적용한 수의 결과는 같은 씨앗의 비행 결과이고 예상점에는 손떨림이 없다")
    func resolve() throws {
        let state = Archery.apply(.start(seed: 7, firstSeat: 0), to: Archery.initial())
        let shot = try centered()
        let result = Archery.resolve(shot, in: state)
        let next = Archery.apply(.shoot(shot), to: state)
        #expect(next.lastResult?.impact == result.flight.impact)
        #expect(next.lastResult?.points == result.points)
        #expect(Archery.predictedImpact(shot, round: 1, wind: calm)
                == Archery.simulate(shot, distance: 20_000, wind: calm, jitter: still).impact)
    }
}
