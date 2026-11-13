import XCTest

final class SnakesLoadingUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }
    @MainActor func test_다섯_맵을_덮고_판을_드러낸다() {
        for map in ["gym", "ice", "pool", "workshop", "moon"] {
            let app = XCUIApplication()
            app.launchArguments = ["-noPush", "-noGameCenter", "-snakesFixture", "two-my-turn", "-snakesFixtureMap", map, "-snakesLoadDelay", "3500"]
            app.launch()
            let cover = app.descendants(matching: .any)["snakes.loading"].firstMatch
            XCTAssertTrue(cover.waitForExistence(timeout: 8))
            XCTAssertTrue(cover.label.contains("판을 준비하고 있다"))
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "loading-\(map)"; shot.lifetime = .keepAlways; add(shot)
            XCTAssertTrue(cover.waitForNonExistence(timeout: 20))
            let board = app.descendants(matching: .any)["snakes.board"].firstMatch
            XCTAssertEqual(board.value as? String, "준비됨")
            XCTAssertTrue(app.buttons["snakes.roll"].isEnabled)
            app.terminate()
        }
    }

    @MainActor func test_덮개_중_도착한_온라인_수를_즉시_반영한다() {
        let app = XCUIApplication()
        app.launchArguments = ["-noPush", "-noGameCenter", "-snakesFixture", "online-my-turn", "-snakesLoadDelay", "3500", "-snakesLoadIncoming"]
        app.launch()
        let cover = app.descendants(matching: .any)["snakes.loading"].firstMatch
        XCTAssertTrue(cover.waitForExistence(timeout: 10))
        XCTAssertTrue(cover.waitForNonExistence(timeout: 20))
        XCTAssertEqual(app.descendants(matching: .any)["snakes.seat.0.cell"].firstMatch.label, "27칸")
    }

    @MainActor func test_미리_읽은_판의_구간_시간을_기록한다() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-noPush", "-noGameCenter", "-snakesFixture", "two-my-turn", "-snakesPrewarm", "-snakesMeasureFrames"]
        app.launch()
        let metrics = app.descendants(matching: .any)["snakes.fixture.metrics"].firstMatch
        XCTAssertTrue(metrics.waitForExistence(timeout: 30))
        let text = try XCTUnwrap(metrics.value as? String)
        let data = try XCTUnwrap(text.data(using: .utf8))
        let report = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let loading = try XCTUnwrap(report["loading"] as? [String: Double])
        XCTAssertLessThan(try XCTUnwrap(loading["readMs"]), 20)
        let attachment = XCTAttachment(string: text)
        attachment.name = "loading-prewarmed-metrics"; attachment.lifetime = .keepAlways; add(attachment)
    }

    @MainActor func test_실패한_판을_다시_읽는다() {
        let app = XCUIApplication()
        app.launchArguments = ["-noPush", "-noGameCenter", "-snakesFixture", "two-my-turn", "-snakesLoadFail"]
        app.launch()
        let retry = app.buttons["snakes.loading.retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 10))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "loading-failure"; shot.lifetime = .keepAlways; add(shot)
        retry.tap()
        XCTAssertTrue(app.descendants(matching: .any)["snakes.loading"].firstMatch.waitForNonExistence(timeout: 20))
        XCTAssertEqual(app.descendants(matching: .any)["snakes.board"].firstMatch.value as? String, "준비됨")
    }

    @MainActor func test_로딩_중에도_나간다() {
        let app = XCUIApplication()
        app.launchArguments = ["-noPush", "-noGameCenter", "-snakesFixture", "two-my-turn", "-snakesLoadDelay", "15000"]
        app.launch()
        XCTAssertTrue(app.buttons["snakes.loading.leave"].waitForExistence(timeout: 10))
        app.buttons["snakes.loading.leave"].tap()
        XCTAssertTrue(app.alerts.buttons["나가기"].waitForExistence(timeout: 3))
        app.alerts.buttons["나가기"].tap()
        XCTAssertEqual(app.descendants(matching: .any)["snakes.fixture.choice"].firstMatch.value as? String, "leave")
    }
}
