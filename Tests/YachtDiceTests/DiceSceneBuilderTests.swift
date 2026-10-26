import Testing
import RealityKit
import DiceTrajectory
@testable import YachtDice

/// IBL 배선 구조를 검증한다. `ImageBasedLightComponent`는 광원에, `ImageBasedLightReceiverComponent`는
/// 비출 대상의 조상에 붙어 광원 엔티티를 가리켜야 한다. 둘 다 같은 leaf 엔티티에 붙이면
/// 광원이 자기 자신만 비추고, 화면에 보이는 지오메트리(tray/dice)는 아무것도
/// 이 IBL을 받지 못한다 (코드 리뷰에서 지적된 결함).
@Suite("씬 구성 - IBL 배선")
struct DiceSceneBuilderTests {

    @Test("요트 장면에는 보이는 나무 테이블 평면이 없다")
    @MainActor
    func 테이블_없음() {
        let root = DiceSceneBuilder.makeRoot()
        let table = root.findEntity(named: "table")
        #expect(table == nil || table?.isEnabled == false)
    }

    @Test("root가 IBL 수신 컴포넌트를 갖고, 그 컴포넌트는 IBL 소스를 가진 별도 엔티티를 가리킨다")
    @MainActor
    func iBL_수신_배선() throws {
        let root = DiceSceneBuilder.makeRoot()

        let receiver = try #require(
            root.components[ImageBasedLightReceiverComponent.self],
            "root에 ImageBasedLightReceiverComponent가 없다 — IBL 수신이 비출 대상의 조상에 배선되지 않았다")

        let source = receiver.imageBasedLight
        #expect(
            source.components[ImageBasedLightComponent.self] != nil,
            "수신 컴포넌트가 가리키는 엔티티에 ImageBasedLightComponent가 없다 — 광원 엔티티를 가리키지 않는다")
        #expect(
            source !== root,
            "광원 엔티티와 수신 엔티티(root)가 같으면 안 된다 — 그러면 광원이 자기 자신만 비추고 tray/dice는 아무것도 이 IBL을 받지 못한다")
    }
}

@Suite("씬 구성 - 비용")
struct DiceSceneBuildCostTests {
    /// 씬은 앱 시작 시 동기로 조립된다. 절차적 텍스처가 무거워지면 첫 화면이 늦게 뜬다.
    /// Debug 빌드(최적화 없음) 기준 상한이라 Release에서는 훨씬 빠르다.
    @Test("씬 조립이 2초 안에 끝난다 (Debug)")
    @MainActor
    func 조립_시간() {
        let start = ContinuousClock.now
        _ = DiceSceneBuilder.makeRoot()
        let elapsed = ContinuousClock.now - start
        #expect(elapsed < .seconds(2), "씬 조립에 \(elapsed) 걸렸다")
    }
}

@Suite("씬 구성 - 탭 히트테스트")
struct DiceHitTestTests {
    @Test("주사위 다섯 개가 전부 탭 대상이고, 엔티티에서 슬롯을 되찾는다")
    @MainActor
    func 히트테스트_컴포넌트() {
        let root = DiceSceneBuilder.makeRoot()
        let dice = DiceSceneBuilder.dice(in: root)
        #expect(dice.count == 5)
        for (slot, die) in dice.enumerated() {
            #expect(die.components[InputTargetComponent.self] != nil, "die\(slot)에 InputTargetComponent가 없다")
            #expect(die.components[CollisionComponent.self] != nil, "die\(slot)에 히트테스트용 CollisionComponent가 없다")
            #expect(DiceSceneBuilder.slot(of: die) == slot)
        }
        #expect(DiceSceneBuilder.slot(of: root) == nil)
    }
}

@Suite("씬 구성 - 고정 구역 표시")
struct KeepMarkerTests {
    @Test("선반 앞 모서리에 황동 띠가 있고, 선반 윗면보다 살짝 높으며 주사위가 멈추는 띠 밖에 있다")
    @MainActor
    func 황동_띠() throws {
        let root = DiceSceneBuilder.makeRoot()
        let marker = try #require(root.findEntity(named: "keepMarker"))
        let position = marker.position(relativeTo: nil)
        #expect(position.y > TrayGeometry.shelfTop, "띠가 선반 패드에 묻힌다")
        #expect(position.z < TrayGeometry.shelfFrontZ, "띠가 굴러간 주사위가 멈추는 영역에 걸친다")
    }
}
