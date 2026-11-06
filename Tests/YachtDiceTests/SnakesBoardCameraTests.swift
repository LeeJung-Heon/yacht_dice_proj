import Testing
import simd
@testable import YachtDice

@Suite("뱀주사위 판 카메라: 확대·회전·이동")
struct SnakesBoardCameraTests {
    private func close(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Bool { simd_distance(a, b) < 0.001 }

    @Test func 기본_자세는_지금의_시안_카메라와_같다() {
        let camera = SnakesBoardCamera()
        #expect(camera.isDefault)
        let oblique = camera.pose(top: false, aspect: 1)
        #expect(oblique.scale == max(8.3, 6.5) && close(oblique.eye, [9.5, 18, 22]) && close(oblique.target, [0, 0.4, 0]))
        let top = camera.pose(top: true, aspect: 2)
        #expect(top.scale == max(6.65, 7.1 / 2) && close(top.eye, [0, 28, 0.01]))
    }

    @Test func 핀치는_1에서_3배_사이로_확대하고_시야가_그만큼_좁아진다() {
        var camera = SnakesBoardCamera()
        camera.setZoom(2)
        #expect(camera.pose(top: false, aspect: 1).scale == 8.3 / 2 && !camera.isDefault)
        camera.setZoom(10)
        #expect(camera.zoom == 3)
        camera.setZoom(0.2)
        #expect(camera.zoom == 1)
    }

    @Test func 회전은_판_가운데를_축으로_눈을_돌리고_거리와_높이는_그대로다() {
        var camera = SnakesBoardCamera()
        camera.yaw = .pi / 2
        let pose = camera.pose(top: false, aspect: 1)
        #expect(close(pose.eye, [22, 18, -9.5]) && close(pose.target, [0, 0.4, 0]))
        #expect(abs(simd_distance(pose.eye, pose.target) - simd_distance(SIMD3<Float>(9.5, 18, 22), SIMD3<Float>(0, 0.4, 0))) < 0.001)
    }

    @Test func 확대한_판을_끌면_보는_곳이_따라_움직이고_판_밖으로_나가지_않는다() {
        var camera = SnakesBoardCamera()
        camera.setZoom(2)
        let start = camera
        camera.pan(from: start, screen: [100, 0], viewWidth: 400, top: true, aspect: 1)
        // 손가락을 오른쪽으로 끌면 판이 오른쪽으로 따라오므로 보는 곳은 왼쪽(−x)으로 간다.
        #expect(camera.pose(top: true, aspect: 1).target.x < 0)
        camera.pan(from: start, screen: [-100_000, 100_000], viewWidth: 400, top: true, aspect: 1)
        let target = camera.pose(top: true, aspect: 1).target
        #expect(abs(target.x) <= 4.5 && abs(target.z) <= 4.5)
    }

    @Test func 원래대로는_기본_자세다() {
        var camera = SnakesBoardCamera()
        camera.setZoom(2.5); camera.yaw = 1; camera.pan(from: camera, screen: [50, 50], viewWidth: 400, top: false, aspect: 1)
        camera.reset()
        #expect(camera.isDefault && camera == SnakesBoardCamera())
    }
}
