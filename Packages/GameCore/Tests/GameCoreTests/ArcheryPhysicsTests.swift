import Testing
@testable import GameCore

@Suite("활쏘기 결정적 비행")
struct ArcheryPhysicsTests {
    @Test("60m 정중앙을 3초 당겨도 100발 중 90발 이상 과녁에 맞는다")
    func longHoldAtSixtyMeters() throws {
        let wind = Archery.Wind(x: 0, z: 0)
        let shot = try #require((0...2000).map {
            Archery.Shot(yaw: 0, pitch: $0, power: 950, holdMillis: 3000)
        }.first { abs(Archery.predictedImpact($0, round: 3, wind: wind)?.y ?? 9999) <= 5 })
        var hits = 0
        for seed in UInt32(0)..<100 {
            // 정중앙과 당김 오차만 비교하도록 무풍 비행에 실제 발사 오차를 넣는다.
            let flight = Archery.simulate(shot, distance: 60_000, wind: wind,
                jitter: Archery.jitter(seed: seed, turn: 12, holdMillis: 3000, distance: 60_000))
            if Archery.score(impact: flight.impact).points > 0 { hits += 1 }
        }
        #expect(hits >= 90, "60m 3초: \(hits)/100발 명중")
    }

    @Test("보이는 흔들림은 결정적으로 천천히 움직이고 과녁 위 180mm에서 제한된다")
    func visibleSway() {
        #expect(Archery.sway(seed: 7, turn: 12, holdMillis: 2000) == .init(x: 0, y: 0))
        for time in stride(from: 2000, through: 60_000, by: 50) {
            let a = Archery.sway(seed: 7, turn: 12, holdMillis: time)
            let b = Archery.sway(seed: 7, turn: 12, holdMillis: time + 50)
            #expect(abs(a.x) <= 180 && abs(a.y) <= 180)
            #expect(abs(a.x - b.x) <= 30 && abs(a.y - b.y) <= 30)
            #expect(a == Archery.sway(seed: 7, turn: 12, holdMillis: time))
        }
    }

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
        let jitter = Archery.jitter(seed: 29, turn: 14, holdMillis: 3300, distance: 60_000)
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
            let early = Archery.jitter(seed: seed, turn: 0, holdMillis: 1000, distance: 20_000)
            let late = Archery.jitter(seed: seed, turn: 0, holdMillis: 3000, distance: 20_000)
            #expect(late == Archery.jitter(seed: seed, turn: 0, holdMillis: 3000, distance: 20_000))
            earlyMagnitude += abs(early.yaw) + abs(early.pitch)
            lateMagnitude += abs(late.yaw) + abs(late.pitch)
            let limit = Archery.jitter(seed: seed, turn: 0, holdMillis: 60_000, distance: 20_000)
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
