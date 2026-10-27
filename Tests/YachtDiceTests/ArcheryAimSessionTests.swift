import Testing
import Foundation
import GameCore
@testable import YachtDice

@Suite("활쏘기 당김")
struct ArcheryAimSessionTests {
    @Test("입력과 주기 갱신은 같은 단조 시계를 사용한다")
    func sharedMonotonicClock() {
        var aim = ArcheryAimSession(round: 2)
        aim.begin(at: .zero)
        aim.drag(to: CGPoint(x: 0, y: 118))
        aim.tick()
        #expect(aim.markerVisible)
        #expect((0..<1000).contains(aim.shot.holdMillis))
        let shot = aim.end()
        #expect(shot != nil && (shot?.holdMillis ?? 60_000) < 1000)
    }

    @Test("실제 당김 시간은 최소 거리를 넘은 순간부터 센다")
    func holdBeginsAfterMinimumPull() {
        var aim = ArcheryAimSession(round: 2)
        aim.begin(at: .zero, time: 10)
        aim.drag(to: CGPoint(x: 0, y: 13), time: 12)
        #expect(aim.shot.holdMillis == 0)
        aim.drag(to: CGPoint(x: 0, y: 14), time: 13)
        aim.drag(to: CGPoint(x: 0, y: 142), time: 13.3)
        let shot = aim.end(time: 15.5)
        #expect(shot?.holdMillis == 2500)
    }

    @Test("사람의 곧은 당김을 2.5~3초 유지해도 2R과 3R 평균이 5점 이상이다", arguments: [2, 3])
    func humanPull(round: Int) throws {
        // 과녁 중심 부근을 향하는 실제 입력 길이를 찾아 명중 범위에서 세 인접 길이를 쓴다.
        let calm = Archery.Wind(x: 0, z: 0)
        let center = try #require((14...150).min(by: { lhs, rhs in
            func miss(_ length: Int) -> Int {
                let shot = Archery.Shot(yaw: 0, pitch: length * 4, power: Int((Double(length) / 150 * 1000).rounded()), holdMillis: 0)
                return abs(Archery.predictedImpact(shot, round: round, wind: calm)?.y ?? 99999)
            }
            return miss(lhs) < miss(rhs)
        }))
        var total = 0
        for seed in UInt32(0)..<100 {
            var aim = ArcheryAimSession(round: round)
            aim.begin(at: .zero, time: 0)
            aim.drag(to: CGPoint(x: 0, y: 14), time: 0.1)
            aim.drag(to: CGPoint(x: 0, y: center + Int(seed % 3) - 1), time: 0.3)
            let fired = aim.end(time: seed.isMultiple(of: 2) ? 2.6 : 3.1)
            let shot = try #require(fired)
            let wind = Archery.wind(seed: seed, round: round, turn: (round - 1) * 6)
            let flight = Archery.simulate(shot, distance: Archery.distance(round: round), wind: wind,
                jitter: Archery.jitter(seed: seed, turn: (round - 1) * 6, holdMillis: shot.holdMillis, distance: Archery.distance(round: round)))
            total += Archery.score(impact: flight.impact).points
        }
        #expect(total >= 500, "\(round)R, \(center)pt 부근 평균 \(Double(total) / 100)점")
    }

    @Test("모든 라운드와 연장에서 오래 당겨도 조준점을 보인다", arguments: [1, 2, 3, 4, 12])
    func everyRound(round: Int) {
        var aim = ArcheryAimSession(round: round)
        aim.begin(at: .zero, time: 10)
        aim.drag(to: CGPoint(x: 0, y: 142), time: 10)
        aim.tick(time: 14)
        #expect(aim.markerVisible)
        _ = aim.end(time: 14)
        #expect(!aim.markerVisible)
    }

    @Test("취소하거나 같은 발을 다시 열어도 조준점을 보인다")
    func retryMarker() {
        var aim = ArcheryAimSession(round: 2)
        aim.begin(at: .zero, time: 0)
        aim.cancel()
        aim.begin(at: .zero, time: 1)
        #expect(aim.markerVisible)
        var reopened = ArcheryAimSession(round: 2)
        reopened.begin(at: .zero, time: 2)
        #expect(reopened.markerVisible)
    }

    @Test("첫 접촉이 빗나가도 당김점에서 손가락까지 재고 큰 글자 배율을 적용한다", arguments: [CGFloat(1), CGFloat(0.5)])
    func fixedAnchor(scale: CGFloat) {
        var aim = ArcheryAimSession(round: 2)
        let anchor = CGPoint(x: 200, y: 300)
        aim.begin(at: CGPoint(x: 200 + 20 * scale, y: 300 + 30 * scale), anchor: anchor, scale: scale, time: 1)
        #expect(aim.translation == CGSize(width: 20, height: 30))
        aim.drag(to: CGPoint(x: 200 - 10 * scale, y: 300 + 100 * scale), time: 2)
        #expect(aim.translation == CGSize(width: -10, height: 100))
        #expect(aim.origin == anchor)
        #expect(aim.shot.yaw == 40 && aim.shot.pitch == 400)
    }

    @Test("흔들림은 무풍 조준점에만 더하고 당김점과 발사 입력은 움직이지 않는다")
    func swayOnlyOnMarker() throws {
        var aim = ArcheryAimSession(round: 3)
        aim.begin(at: .zero, time: 0)
        aim.drag(to: CGPoint(x: 0, y: 142), time: 0)
        let steady = try #require(aim.prediction(seed: 7, turn: 12).impact)
        let calm = Archery.predictedImpact(aim.shot, round: 3, wind: .init(x: 0, z: 0))
        #expect(steady == calm)
        aim.tick(time: 4)
        let drift = Archery.sway(seed: 7, turn: 12, holdMillis: 4000)
        let moving = try #require(aim.prediction(seed: 7, turn: 12).impact)
        #expect(moving.x - steady.x == drift.x && moving.y - steady.y == drift.y)
        #expect(moving != steady)
        #expect(aim.origin == .zero && aim.translation == CGSize(width: 0, height: 142))
        #expect(aim.shot.yaw == 0 && aim.shot.pitch == 568 && aim.shot.power == 947)
    }

    @Test("조준점의 시간만 갱신해도 입력 상태를 바꾸지 않고 흔들린다")
    func timedPredictionDoesNotMutateInput() throws {
        var aim = ArcheryAimSession(round: 3)
        aim.begin(at: .zero, time: 0)
        aim.drag(to: CGPoint(x: 0, y: 142), time: 0)
        let steady = try #require(aim.prediction(seed: 7, turn: 12).impact)
        let moving = try #require(aim.prediction(seed: 7, turn: 12, time: 4).impact)
        let drift = Archery.sway(seed: 7, turn: 12, holdMillis: 4000)
        #expect(moving.x - steady.x == drift.x && moving.y - steady.y == drift.y)
        #expect(aim.elapsed == 0 && aim.shot.holdMillis == 0)
        #expect(aim.end(time: 4)?.holdMillis == 4000)
    }

    @Test("과녁에 못 닿는 당김은 무풍 낙하지점을 남긴다")
    func shortPullGround() throws {
        var aim = ArcheryAimSession(round: 3)
        aim.begin(at: .zero, time: 0)
        aim.drag(to: CGPoint(x: 0, y: 20), time: 0)
        let prediction = aim.prediction(seed: 1, turn: 12)
        #expect(prediction.impact == nil)
        let ground = try #require(prediction.ground)
        #expect(ground.y == 0 && ground.z > 0 && ground.z < 60000)
        #expect(aim.markerVisible)
    }

    @Test("아래 오른쪽 당김은 위 왼쪽 조준이며 세기와 선 길이는 최대에서 묶인다")
    func directionAndClamp() throws {
        var aim = ArcheryAimSession(round: 1)
        aim.begin(at: CGPoint(x: 200, y: 300), anchor: CGPoint(x: 200, y: 300), time: 1)
        aim.drag(to: CGPoint(x: 500, y: 700), time: 1.4)
        #expect(abs(hypot(aim.translation.width, aim.translation.height) - 150) < 0.01)
        let fired = aim.end(time: 2.25)
        let shot = try #require(fired)
        #expect(shot.yaw < 0 && shot.pitch > 0)
        #expect(shot.power == 1000)
        #expect(shot.holdMillis == 850)
    }

    @Test("최소 당김 전이나 시작 전에는 발사하지 않고 비정상 좌표를 거부한다")
    func cancel() {
        var aim = ArcheryAimSession(round: 1)
        #expect(aim.end(time: 1) == nil)
        aim.begin(at: .zero, time: 2)
        aim.drag(to: CGPoint(x: 5, y: 5), time: 2.2)
        #expect(aim.end(time: 2.5) == nil)
        aim.begin(at: .zero, time: 3)
        aim.drag(to: CGPoint(x: Double.infinity, y: 5), time: 4)
        #expect(aim.end(time: 4) == nil)
    }
}
