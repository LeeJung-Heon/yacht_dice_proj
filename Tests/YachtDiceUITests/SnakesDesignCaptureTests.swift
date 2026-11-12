import XCTest

/// 같은 카메라와 초기 상태로 모델 교체 전후를 비교한다.
final class SnakesDesignCaptureTests: XCTestCase {
    @MainActor func test_다섯_맵의_기본_위_세배_화면을_남긴다() throws {
        continueAfterFailure = false
        for map in ["gym", "ice", "pool", "workshop", "moon"] {
            let app = XCUIApplication()
            app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-snakesFixture", "intro-\(map)", "-snakesReduceMotion"]
            app.launch()
            let start = app.buttons["snakes.intro.start"]
            XCTAssertTrue(start.waitForExistence(timeout: 30))
            start.tap()
            let board = app.descendants(matching: .any)["snakes.board"].firstMatch
            XCTAssertTrue(board.waitForExistence(timeout: 10))
            func capture(_ angle: String) {
                Thread.sleep(forTimeInterval: 2)
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.name = "design-\(map)-\(angle)"
                shot.lifetime = .keepAlways
                add(shot)
            }
            capture("default")
            app.buttons["snakes.camera"].tap()
            capture("top")
            app.buttons["snakes.camera"].tap()
            board.pinch(withScale: 3.5, velocity: 2)
            XCTAssertTrue(app.buttons["snakes.board.reset"].waitForExistence(timeout: 5))
            capture("zoom3")
            app.terminate()
        }
    }
}
