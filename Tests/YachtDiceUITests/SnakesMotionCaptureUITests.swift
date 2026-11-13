import XCTest

/// 시뮬레이터 영상과 독립된 화면 캡처로 실제 사건의 연속 프레임을 보존한다.
final class SnakesMotionCaptureUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor func test_다섯_맵의_움직임을_연속_화면으로_남긴다() {
        let cases: [(map: String, scene: String, from: Int?, cells: [Int])] = [
            ("gym", "climb", 6, [27, 1]), ("gym", "descend", 30, [9, 1]),
            ("gym", "climb", 42, [65, 1]), ("gym", "descend", 39, [18, 1]),
            ("gym", "stack-four", nil, [5, 5, 5, 5]),
            ("ice", "climb", 7, [25, 1]), ("ice", "descend", 62, [45, 1]),
            ("ice", "descend", 29, [10, 1]), ("ice", "stack-four", nil, [5, 5, 5, 5]),
            ("ice", "ice-slide", nil, [10, 1]),
            ("pool", "climb", 8, [26, 1]), ("pool", "descend", 28, [5, 1]),
            ("pool", "stack-four", nil, [5, 5, 5, 5]), ("pool", "wave", nil, [23, 38, 67, 50]),
            ("workshop", "climb", 9, [31, 1]), ("workshop", "descend", 26, [4, 1]),
            ("workshop", "stack-four", nil, [5, 5, 5, 5]), ("workshop", "conveyor", nil, [34, 1]),
            ("moon", "climb", 13, [33, 1]), ("moon", "descend", 27, [7, 1]),
            ("moon", "stack-four", nil, [5, 5, 5, 5]), ("moon", "crater", nil, [32, 1])
        ]
        for item in cases {
            let app = XCUIApplication()
            app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-snakesFixture", item.scene,
                                   "-snakesFixtureMap", item.map,
                                   "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
            if let from = item.from { app.launchArguments += ["-snakesFixtureFrom", String(from)] }
            app.launch()
            let start = ProcessInfo.processInfo.systemUptime
            for index in 0..<32 {
                let elapsed = Int((ProcessInfo.processInfo.systemUptime - start) * 1_000)
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                shot.name = "motion-\(item.map)-\(item.scene)-\(item.from ?? 0)-\(String(format: "%02d", index))-\(elapsed)ms"
                shot.lifetime = .keepAlways
                add(shot)
                Thread.sleep(forTimeInterval: 0.05)
            }
            XCTAssertTrue(app.descendants(matching: .any)["snakes.fixture.ready"].firstMatch.waitForExistence(timeout: 25))
            for (seat, cell) in item.cells.enumerated() {
                XCTAssertEqual(app.descendants(matching: .any)["snakes.seat.\(seat).cell"].firstMatch.label, "\(cell)칸")
            }
            app.terminate()
        }
    }
}
