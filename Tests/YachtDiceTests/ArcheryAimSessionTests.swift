import Testing
import Foundation
@testable import YachtDice

@Suite("활쏘기 당김")
struct ArcheryAimSessionTests {
    @Test("메뉴를 거쳐 같은 발을 열어도 보조 표시 사용 기록이 남는다")
    func markerMemory() throws {
        let suite = "archery-marker-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let memory = ArcheryAimMemory(defaults: defaults)
        #expect(!memory.wasShown(seed: 7, turn: 6, seat: 1))
        memory.markShown(seed: 7, turn: 6, seat: 1)
        let reopened = ArcheryAimMemory(defaults: defaults)
        #expect(reopened.wasShown(seed: 7, turn: 6, seat: 1))
        #expect(!reopened.wasShown(seed: 7, turn: 7, seat: 0))
        #expect(!reopened.wasShown(seed: 8, turn: 6, seat: 1))
        reopened.clear(seed: 7)
        #expect(!reopened.wasShown(seed: 7, turn: 6, seat: 1))
    }

    @Test("1R 표시는 당기는 내내 보이고 놓으면 사라진다")
    func firstRound() {
        var aim = ArcheryAimSession(round: 1, markerShownThisShot: false)
        aim.begin(at: .zero, time: 10)
        aim.drag(to: CGPoint(x: 0, y: 90), time: 20)
        #expect(aim.markerVisible)
        let shot = aim.end(time: 21)
        #expect(shot?.holdMillis == 11_000)
        #expect(!aim.markerVisible)
    }

    @Test("2R 표시는 첫 당김 1초만 보이고 취소하거나 복원해도 충전되지 않는다")
    func once() {
        var aim = ArcheryAimSession(round: 2, markerShownThisShot: false)
        aim.begin(at: .zero, time: 10)
        aim.drag(to: CGPoint(x: 0, y: 3), time: 10.9)
        #expect(aim.markerVisible)
        aim.drag(to: CGPoint(x: 0, y: 3), time: 11.01)
        #expect(!aim.markerVisible)
        let canceled = aim.end(time: 11.1)
        #expect(canceled == nil && aim.canceled && aim.markerShownThisShot)
        aim.begin(at: .zero, time: 12)
        #expect(!aim.markerVisible)
        var restored = ArcheryAimSession(round: 2, markerShownThisShot: aim.markerShownThisShot)
        restored.begin(at: .zero, time: 13)
        #expect(!restored.markerVisible)
    }

    @Test("첫 1초 안에 취소해도 두 번째 당김에는 보조 표시가 없다")
    func immediateCancel() {
        var aim = ArcheryAimSession(round: 2, markerShownThisShot: false)
        aim.begin(at: .zero, time: 0)
        _ = aim.end(time: 0.1)
        aim.begin(at: .zero, time: 0.2)
        #expect(!aim.markerVisible)
    }

    @Test("3R과 연장에는 예상점이 없다", arguments: [3, 4, 12])
    func noMarker(round: Int) {
        var aim = ArcheryAimSession(round: round, markerShownThisShot: false)
        aim.begin(at: .zero, time: 0)
        aim.drag(to: CGPoint(x: 10, y: 100), time: 0.5)
        #expect(!aim.markerVisible)
    }

    @Test("아래 오른쪽 당김은 위 왼쪽 조준이며 세기와 선 길이는 최대에서 묶인다")
    func directionAndClamp() throws {
        var aim = ArcheryAimSession(round: 1, markerShownThisShot: false)
        aim.begin(at: CGPoint(x: 200, y: 300), time: 1)
        aim.drag(to: CGPoint(x: 500, y: 700), time: 1.4)
        #expect(abs(hypot(aim.translation.width, aim.translation.height) - 150) < 0.01)
        let fired = aim.end(time: 2.25)
        let shot = try #require(fired)
        #expect(shot.yaw < 0 && shot.pitch > 0)
        #expect(shot.power == 1000)
        #expect(shot.holdMillis == 1250)
    }

    @Test("최소 당김 전이나 시작 전에는 발사하지 않고 비정상 좌표를 거부한다")
    func cancel() {
        var aim = ArcheryAimSession(round: 1, markerShownThisShot: false)
        #expect(aim.end(time: 1) == nil)
        aim.begin(at: .zero, time: 2)
        aim.drag(to: CGPoint(x: 5, y: 5), time: 2.2)
        #expect(aim.end(time: 2.5) == nil)
        aim.begin(at: .zero, time: 3)
        aim.drag(to: CGPoint(x: Double.infinity, y: 5), time: 4)
        #expect(aim.end(time: 4) == nil)
    }
}
