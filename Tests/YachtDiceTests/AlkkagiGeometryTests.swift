import Testing
import Foundation
import GameCore
@testable import YachtDice

@Suite("알까기 기하")
struct AlkkagiGeometryTests {
    typealias P = Alkkagi.Point
    let size = CGSize(width: 390, height: 390)

    @Test("온라인 두 번째 좌석만 자기 진영이 화면 아래로 온다")
    func 기본_방향은_온라인_좌석을_따른다() {
        let cases: [(online: Bool, seat: Int?, turns: Int)] = [
            (true, 1, 2), (true, 0, 0), (true, nil, 0),
            (false, 1, 0), (false, 0, 0), (false, nil, 0)
        ]
        for item in cases {
            let turns = AlkkagiGeometry.baseQuarterTurns(isOnline: item.online, localSeat: item.seat)
            #expect(turns == item.turns)
            let black = AlkkagiGeometry.project(P(x: 8000, y: 3000), in: size, flipped: turns == 2)
            let white = AlkkagiGeometry.project(P(x: 8000, y: 13000), in: size, flipped: turns == 2)
            #expect(item.turns == 2 ? white.y > black.y : black.y > white.y)
        }
    }

    @Test("네 방향에서 판 안팎의 좌표가 정확히 왕복한다", arguments: 0..<4)
    func 사분_회전_왕복(quarterTurns: Int) {
        for size in [size, CGSize(width: 430, height: 600)] {
            for point in [P(x: 0, y: 0), P(x: 16000, y: 16000), P(x: 6500, y: 9100),
                          P(x: -3200, y: 8000), P(x: 8000, y: 19200)] {
                let screen = AlkkagiGeometry.project(point, in: size, quarterTurns: quarterTurns)
                #expect(AlkkagiGeometry.point(at: screen, in: size, quarterTurns: quarterTurns) == point)
            }
        }
    }

    @Test("왼쪽 가장자리가 한 번 돌면 아래로 세 번 돌면 위로 간다")
    func 가장자리_회전_방향() {
        let left = P(x: 0, y: 8000)
        let bottom = AlkkagiGeometry.project(left, in: size, quarterTurns: 1)
        let top = AlkkagiGeometry.project(left, in: size, quarterTurns: 3)
        #expect(abs(bottom.x - 195) < 0.001 && bottom.y > 380)
        #expect(abs(top.x - 195) < 0.001 && top.y < 10)
        // 아래쪽 화면 밖으로 당긴 손끝도 판의 왼쪽 바깥 좌표로 읽는다.
        let outside = AlkkagiGeometry.point(at: CGPoint(x: 195, y: 450), in: size, quarterTurns: 1)
        #expect(outside.x < -2000 && outside.y == 8000)
    }

    @Test("두 번 돌린 투영은 기존 온라인 뒤집기와 같다")
    func 기존_뒤집기_유지() {
        for point in [P(x: 0, y: 0), P(x: 16000, y: 16000), P(x: 6500, y: 9100)] {
            let old = AlkkagiGeometry.project(point, in: size, flipped: true)
            #expect(AlkkagiGeometry.project(point, in: size, quarterTurns: 2) == old)
            #expect(AlkkagiGeometry.point(at: old, in: size, quarterTurns: 2) == point)
        }
    }

    @Test("회전한 돌을 잡고 화면 아래로 당겨도 판 안쪽으로 튕긴다")
    func 회전한_돌_당김() throws {
        let origin = P(x: 0, y: 8000)
        let stones: [P?] = [origin, P(x: 8000, y: 8000), nil]
        // 390pt 판의 왼쪽 끝 돌은 반시계 90도 뒤 화면 아래 중앙에 온다.
        let start = CGPoint(x: 195, y: 390 - 390 * 400 / 16800)
        #expect(AlkkagiGeometry.stone(at: start, stones: stones, in: size, quarterTurns: 1) == 0)
        let finger = AlkkagiGeometry.point(at: CGPoint(x: 195, y: start.y + 390 * 3200 / 16800),
                                          in: size, quarterTurns: 1)
        let flick = try #require(AlkkagiGeometry.flick(stone: 0, from: origin, to: finger))
        #expect(flick.dx == 1000 && flick.dy == 0 && flick.power == 1000)
    }

    @Test("격자와 화면이 왕복하고 뒤집으면 대칭이다")
    func 왕복() {
        for p in [P(x: 0, y: 0), P(x: 16000, y: 16000), P(x: 14000, y: 2000), P(x: 6500, y: 9100)] {
            let s = AlkkagiGeometry.project(p, in: size, flipped: false)
            let back = AlkkagiGeometry.point(at: s, in: size, flipped: false)
            #expect(abs(back.x - p.x) <= 2 && abs(back.y - p.y) <= 2, "\(p) → \(back)")
            let f = AlkkagiGeometry.project(p, in: size, flipped: true)
            #expect(abs((f.x + s.x) - size.width) < 0.5 && abs((f.y + s.y) - size.height) < 0.5)
        }
        // 흑(y 작음)은 뒤집지 않으면 아래, 뒤집으면 위
        let black = AlkkagiGeometry.project(P(x: 6000, y: 2000), in: size, flipped: false)
        let white = AlkkagiGeometry.project(P(x: 6000, y: 10000), in: size, flipped: false)
        #expect(black.y > white.y)
    }

    @Test("모서리 돌 전체가 보이며 확대된 판은 화면을 거의 다 쓴다")
    func 여백() {
        let u = AlkkagiGeometry.unit(in: size)
        let corner = AlkkagiGeometry.project(P(x: 0, y: 0), in: size, flipped: false)
        let far = AlkkagiGeometry.project(P(x: 16000, y: 0), in: size, flipped: false)
        let radius = AlkkagiGeometry.stoneRadius(in: size)
        #expect(corner.x - radius >= -0.5 && far.x + radius <= size.width + 0.5)
        #expect(far.x - corner.x >= size.width * 0.95)
        #expect(u > 0)
    }

    @Test("놓은 자리는 가장 가까운 교차점으로 붙고 판 안에 묶인다")
    func 교차점_붙이기() {
        #expect(AlkkagiGeometry.snap(P(x: 4499, y: 5501)) == P(x: 4000, y: 6000))
        #expect(AlkkagiGeometry.snap(P(x: -300, y: 16800)) == P(x: 0, y: 16000))
    }

    @Test("누른 자리의 돌을 찾는다")
    func 돌_찾기() {
        let stones = Alkkagi.standardStart().stones[0]
        let on = AlkkagiGeometry.project(P(x: 7000, y: 3000), in: size, flipped: false)
        #expect(AlkkagiGeometry.stone(at: on, stones: stones, in: size, flipped: false) == 1)
        let off = AlkkagiGeometry.project(P(x: 5000, y: 5000), in: size, flipped: false)
        #expect(AlkkagiGeometry.stone(at: off, stones: stones, in: size, flipped: false) == nil)
        // 돌 1(7000)과 돌 2(8000) 사이지만 2에 더 가깝다.
        let between = AlkkagiGeometry.project(P(x: 7505, y: 3000), in: size, flipped: false)
        #expect(AlkkagiGeometry.stone(at: between, stones: stones, in: size, flipped: false) == 2)
    }

    @Test("당김 → 힘: 반대 방향, 길이 비례, 범위와 최소 길이")
    func 당김() throws {
        let origin = P(x: 6000, y: 2000)
        let up = try #require(AlkkagiGeometry.flick(stone: 2, from: origin, to: P(x: 6000, y: 400)))   // 아래로 1600 당김
        #expect(up.stone == 2 && up.dx == 0 && up.dy == 1000 && up.power == 500)
        let diag = try #require(AlkkagiGeometry.flick(stone: 2, from: origin, to: P(x: 6000 + 3200, y: 2000 + 3200)))
        #expect(diag.dx == -707 && diag.dy == -707 && diag.power == 1000)   // 4525 > 3200 → 최대
        #expect(AlkkagiGeometry.flick(stone: 0, from: origin, to: P(x: 6100, y: 2000)) == nil)   // 100 < 200
        let tiny = try #require(AlkkagiGeometry.flick(stone: 0, from: origin, to: P(x: 6200, y: 2000)))
        #expect(tiny.power == 62 && tiny.dx == -1000 && tiny.dy == 0)
    }

    @Test("강한 샷도 예상선은 최대 두 칸 반까지만 보인다")
    func 강한_샷_미리보기() throws {
        let state = Alkkagi.standardStart()
        let path = AlkkagiGeometry.preview(state: state, flick: .init(stone: 0, dx: 0, dy: 1000, power: 1000))
        let first = try #require(path.first), last = try #require(path.last)
        #expect(first == P(x: 6000, y: 3000))
        #expect((2000...2500).contains(last.y - first.y))
        #expect(path.allSatisfy { $0.x == 6000 && $0.y <= 5500 })
    }

    @Test("중간 세기의 예상선은 첫 0.2초 이후 위치를 보여주지 않는다")
    func 미리보기_시간_제한() throws {
        let state = Alkkagi.State(stones: [[P(x: 8000, y: 3000), nil, nil, nil, nil],
                                          [P(x: 14000, y: 13000), nil, nil, nil, nil]], nextSeat: 0, outcome: nil)
        let path = AlkkagiGeometry.preview(state: state, flick: .init(stone: 0, dx: 0, dy: 1000, power: 450))
        // 초기 속도 13500에서 마찰 100/스텝을 적용한 첫 24스텝의 정수 이동 합은 2460이다.
        let last = try #require(path.last)
        #expect(last == P(x: 8000, y: 5460))
    }

    @Test("최소 당김에 가까운 약한 샷도 최종 정지점까지 노출하지 않는다")
    func 약한_샷_미리보기() throws {
        let state = Alkkagi.standardStart()
        let flick = Alkkagi.Flick(stone: 0, dx: 0, dy: 1000, power: 62)
        let path = AlkkagiGeometry.preview(state: state, flick: flick)
        let last = try #require(path.last)
        let final = try #require(Alkkagi.simulate(state, flick).final[0][0])
        #expect(last.y > 3000)
        #expect((last.y - 3000) * 3 <= final.y - 3000)
        #expect(last != final)
    }

    @Test("첫 프레임 전에 돌이나 범퍼에 닿으면 반사 궤적을 드러내지 않는다", arguments: [false, true])
    func 접촉_뒤_미리보기_숨김(bumper: Bool) {
        let state = Alkkagi.State(stones: [[P(x: 8000, y: bumper ? 5900 : 3000), nil, nil, nil, nil],
                                          [P(x: bumper ? 14000 : 8000, y: bumper ? 13000 : 3800), nil, nil, nil, nil]],
                                  nextSeat: 0, outcome: nil, roundNumber: bumper ? 3 : 1)
        let flick = Alkkagi.Flick(stone: 0, dx: 0, dy: 1000, power: 1000)
        let sim = Alkkagi.simulate(state, flick)
        #expect(sim.events.first?.step == 1, "첫 접촉이 첫 프레임보다 빠른 실제 물리 사례")
        #expect(AlkkagiGeometry.preview(state: state, flick: flick).isEmpty)
    }

    @Test("실제 이동이 없는 아주 작은 힘과 무효 입력에는 예상선을 그리지 않는다")
    func 미리보기_없는_입력() {
        let state = Alkkagi.standardStart()
        #expect(AlkkagiGeometry.preview(state: state, flick: .init(stone: 0, dx: 0, dy: 1000, power: 1)).isEmpty)
        #expect(AlkkagiGeometry.preview(state: state, flick: .init(stone: 0, dx: 0, dy: 0, power: 500)).isEmpty)
    }
}

@Suite("알까기 터치 세션")
struct AlkkagiBoardInputTests {
    @Test("배치가 끝난 세대의 손가락은 활성 상태에서도 튕기거나 회전할 수 없다")
    func 세대가_바뀌면_기존_접촉_전체를_무효화한다() {
        var session = AlkkagiTouchSession()
        session.update(enabled: true, generation: 0)
        session.begin(touches: 1, enabled: true)
        #expect(session.allowsDrag && session.allowsRotation)

        // 판 밖의 배치 완료가 눌려도 판의 입력면은 계속 활성 상태다.
        session.update(enabled: true, generation: 1)
        #expect(!session.allowsDrag && !session.allowsRotation)
        session.begin(touches: 2, enabled: true)
        #expect(!session.allowsDrag && !session.allowsRotation)
        session.end(remaining: 1)
        session.update(enabled: true, generation: 1)
        #expect(!session.allowsDrag && !session.allowsRotation)

        session.end(remaining: 0)
        session.begin(touches: 1, enabled: true)
        #expect(session.allowsDrag && session.allowsRotation)
    }

    @Test("같은 세대로 화면만 갱신하면 진행 중인 조준을 유지한다")
    func 같은_세대_갱신은_조준을_유지한다() {
        var session = AlkkagiTouchSession()
        session.update(enabled: true, generation: 4)
        session.begin(touches: 1, enabled: true)
        session.update(enabled: true, generation: 4)
        #expect(session.allowsDrag && session.allowsRotation)
    }

    @Test("둘째 손가락 뒤에는 마지막 손가락을 뗄 때까지 튕길 수 없다")
    func 두_손가락_취소() {
        var session = AlkkagiTouchSession()
        session.begin(touches: 1, enabled: true)
        #expect(session.allowsDrag)
        session.begin(touches: 2, enabled: true)
        #expect(!session.allowsDrag && session.allowsRotation)
        session.end(remaining: 1)
        #expect(!session.allowsDrag)
        session.end(remaining: 0)
        session.begin(touches: 1, enabled: true)
        #expect(session.allowsDrag)
    }

    @Test("앱 비활성화 뒤 늦은 터치나 재활성화가 같은 조준을 되살리지 않는다")
    func 비활성화_취소() {
        var session = AlkkagiTouchSession()
        session.begin(touches: 1, enabled: true)
        session.updateEnabled(false)
        #expect(!session.allowsDrag && !session.allowsRotation)
        session.updateEnabled(true)
        session.begin(touches: 2, enabled: true)
        #expect(!session.allowsDrag && !session.allowsRotation)
        session.end(remaining: 1)
        #expect(!session.allowsDrag)
        session.end(remaining: 0)
        session.begin(touches: 1, enabled: true)
        #expect(session.allowsDrag && session.allowsRotation)
    }

    @Test("스냅 중 닿은 손가락은 스냅이 끝나도 새 입력이 되지 않는다")
    func 스냅_중_시작한_접촉() {
        var session = AlkkagiTouchSession()
        session.begin(touches: 1, enabled: false)
        session.updateEnabled(true)
        #expect(!session.allowsDrag && !session.allowsRotation)
        session.end(remaining: 0)
        session.begin(touches: 1, enabled: true)
        #expect(session.allowsDrag)
    }
}
