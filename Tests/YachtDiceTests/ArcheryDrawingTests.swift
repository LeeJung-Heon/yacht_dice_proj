import Testing
import Foundation
import GameCore
@testable import YachtDice

@Suite("활쏘기 활과 바람 표현")
struct ArcheryDrawingTests {
    @Test("화살은 손가락에서 고정 손잡이를 지나고 림은 화살에 수직이다", arguments: [CGSize(width: 0, height: 90), CGSize(width: 60, height: 80), CGSize(width: -60, height: 80)])
    func bowDirection(pull: CGSize) {
        let bow = ArcheryBowGeometry(anchor: CGPoint(x: 200, y: 300), pull: pull, scale: 1)
        #expect(bow.handle == CGPoint(x: 200, y: 300))
        #expect(bow.nock == CGPoint(x: 200 + pull.width, y: 300 + pull.height))
        let arrow = CGSize(width: bow.tip.x - bow.nock.x, height: bow.tip.y - bow.nock.y)
        #expect(abs(arrow.width * pull.height - arrow.height * pull.width) < 0.001)
        #expect(arrow.width * pull.width + arrow.height * pull.height < 0)
        let limb = CGSize(width: bow.limbEnd.x - bow.limbStart.x, height: bow.limbEnd.y - bow.limbStart.y)
        #expect(abs(limb.width * arrow.width + limb.height * arrow.height) < 0.001)
    }

    @Test("대기 중 화살은 위를 향하고 강한 당김일수록 림 끝이 뒤로 휜다")
    func bowFlex() {
        let idle = ArcheryBowGeometry(anchor: .zero, pull: .zero, scale: 1)
        let weak = ArcheryBowGeometry(anchor: .zero, pull: CGSize(width: 0, height: 30), scale: 1)
        let strong = ArcheryBowGeometry(anchor: .zero, pull: CGSize(width: 0, height: 150), scale: 1)
        #expect(idle.tip.x == 0 && idle.tip.y < 0)
        #expect(strong.limbStart.y > weak.limbStart.y)
        let small = ArcheryBowGeometry(anchor: CGPoint(x: 10, y: 20), pull: CGSize(width: 0, height: 100), scale: 0.5)
        #expect(small.handle == CGPoint(x: 10, y: 20) && small.nock == CGPoint(x: 10, y: 70))
    }

    @Test("바람의 x와 반대 z 방향으로 깃발과 줄이 흐른다")
    func windDirection() {
        let wind = ArcheryWindVisual(wind: .init(x: 3000, z: -4000), reduceMotion: false)
        #expect(abs(wind.direction.dx - 0.6) < 0.001 && abs(wind.direction.dy - 0.8) < 0.001)
        let first = wind.streaks(in: CGSize(width: 400, height: 500), time: 0)
        let next = wind.streaks(in: CGSize(width: 400, height: 500), time: 0.1)
        #expect(first.count == 8)
        #expect(next[0].start.x > first[0].start.x && next[0].start.y > first[0].start.y)
        #expect(first[0].end.x > first[0].start.x && first[0].end.y > first[0].start.y)
        let reverse = ArcheryWindVisual(wind: .init(x: -3000, z: 4000), reduceMotion: false)
        #expect(reverse.flagTip.x < 0 && reverse.flagTip.y < 0)
    }

    @Test("강한 바람은 더 많은 줄과 길이·속도·펄럭임을 만든다")
    func windStrength() {
        let weak = ArcheryWindVisual(wind: .init(x: 1200, z: 0), reduceMotion: false)
        let strong = ArcheryWindVisual(wind: .init(x: 3600, z: 0), reduceMotion: false)
        #expect((4...8).contains(weak.streakCount) && strong.streakCount > weak.streakCount)
        #expect(strong.speed > weak.speed && strong.length > weak.length)
        #expect(strong.flutterFrequency > weak.flutterFrequency && strong.flagTip.x > weak.flagTip.x)
        #expect(strong.flag(time: 0) != strong.flag(time: 0.13))
    }

    @Test("바람 줄은 4–8개 모두 들판 안에서 보인다", arguments: [-3200, 3200])
    func streaksStayVisible(x: Int) {
        let visual = ArcheryWindVisual(wind: .init(x: x, z: 450), reduceMotion: false)
        let size = CGSize(width: 402, height: 520)
        let field = CGRect(x: 0, y: 520 * 0.45, width: 402, height: 520 * 0.55)
        for time in [0.0, 1, 17, 100000000.0] {
            let streaks = visual.streaks(in: size, time: time)
            #expect((4...8).contains(streaks.count))
            #expect(streaks.allSatisfy { field.contains($0.start) && field.contains($0.end) })
        }
    }

    @Test("좌우 어느 바람에서도 깃발 천의 외곽선이 교차하지 않는다", arguments: [-3200, 3200])
    func clothDoesNotCross(x: Int) {
        let visual = ArcheryWindVisual(wind: .init(x: x, z: 450), reduceMotion: false)
        for time in [0.0, 0.13, 0.4] {
            let points = visual.flag(time: time)
            func cross(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> CGFloat {
                (b.x-a.x)*(c.y-a.y) - (b.y-a.y)*(c.x-a.x)
            }
            for i in points.indices {
                for j in points.indices where j > i + 1 && !(i == 0 && j == points.count - 1) {
                    let a = points[i], b = points[(i+1) % points.count]
                    let c = points[j], d = points[(j+1) % points.count]
                    #expect(!(cross(a,b,c)*cross(a,b,d) < 0 && cross(c,d,a)*cross(c,d,b) < 0))
                }
            }
        }
    }

    @Test("큰 글자 바람 칩이 좌우로 펴진 깃발을 가리지 않는다", arguments: [-3200, 3200])
    func flagClearsLargeWindChip(x: Int) {
        let visual = ArcheryWindVisual(wind: .init(x: x, z: 450), reduceMotion: false)
        let base = ArcheryWindVisual.flagBase(target: CGRect(x: 195, y: 90, width: 12, height: 12),
                                             in: CGSize(width: 402, height: 240), largeType: true)
        let chip = CGRect(x: 16, y: 10, width: 274, height: 70)
        for time in [0.0, 0.13, 0.4] {
            let cloth = visual.flag(time: time).map { CGPoint(x: base.x + $0.x, y: base.y - 58 + $0.y) }
            #expect(cloth.allSatisfy { !chip.contains($0) && $0.x > chip.maxX })
        }
    }

    @Test("무풍은 늘어진 깃발만 두고 동작 줄이기에서는 깃발도 움직이지 않는다")
    func calmAndReduced() {
        let calm = ArcheryWindVisual(wind: .init(x: 0, z: 0), reduceMotion: false)
        #expect(!calm.animates && calm.streakCount == 0)
        #expect(calm.flagTip.x == 0 && calm.flagTip.y > 0)
        #expect(calm.flag(time: 0) == calm.flag(time: 1))
        let reduced = ArcheryWindVisual(wind: .init(x: 3200, z: 500), reduceMotion: true)
        #expect(!reduced.animates && reduced.streaks(in: CGSize(width: 400, height: 500), time: 1).isEmpty)
        #expect(reduced.flag(time: 0) == reduced.flag(time: 1) && reduced.flagTip.x > 0)
    }
}
