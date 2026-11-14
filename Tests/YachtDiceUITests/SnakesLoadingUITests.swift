import XCTest

final class SnakesLoadingUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }
    @MainActor func test_다섯_맵을_덮고_판을_드러낸다() {
        for map in ["gym", "ice", "pool", "workshop", "moon"] {
            let app = XCUIApplication()
            app.launchArguments = ["-noPush", "-noGameCenter", "-snakesFixture", "climb", "-snakesFixtureMap", map, "-snakesLoadDelay", "3500"]
            app.launch()
            let cover = app.descendants(matching: .any)["snakes.loading"].firstMatch
            XCTAssertTrue(cover.waitForExistence(timeout: 8))
            let titles = ["gym": "구름 정글짐", "ice": "얼음 골짜기", "pool": "햇살 물놀이장", "workshop": "황동 공방", "moon": "달빛 분화구"]
            XCTAssertEqual(cover.label, "\(titles[map]!) 판을 준비하고 있다")
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "loading-\(map)"; shot.lifetime = .keepAlways; add(shot)
            XCTAssertTrue(cover.waitForNonExistence(timeout: 20))
            let board = app.descendants(matching: .any)["snakes.board"].firstMatch
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "준비됨"), object: board)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
            XCTAssertTrue(board.label.contains(titles[map]!))
            app.terminate()
        }
    }

    @MainActor func test_덮개_중_도착한_온라인_수를_즉시_반영한다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeSnakesOnline", "-snakesLoadDelay", "3500", "-snakesLoadIncoming"]
        app.launch()
        let cover = app.descendants(matching: .any)["snakes.loading"].firstMatch
        XCTAssertTrue(cover.waitForExistence(timeout: 10))
        XCTAssertTrue(cover.waitForNonExistence(timeout: 20))
        app.buttons["snakes.intro.start"].tap()
        let cells = (0..<4).map { app.descendants(matching: .any)["snakes.seat.\($0).cell"].firstMatch.label }
        XCTAssertTrue(cells.allSatisfy { $0 != "1칸" })
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual((0..<4).map { app.descendants(matching: .any)["snakes.seat.\($0).cell"].firstMatch.label }, cells)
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
        app.launchArguments = ["-noPush", "-noGameCenter", "-snakesFixture", "two-my-turn", "-snakesLoadFail", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let retry = app.buttons["snakes.loading.retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(retry.frame.height, 44)
        XCTAssertTrue(retry.isHittable)
        XCTAssertTrue(app.staticTexts["판을 불러오지 못했다"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "loading-failure"; shot.lifetime = .keepAlways; add(shot)
        retry.tap()
        XCTAssertTrue(app.descendants(matching: .any)["snakes.loading"].firstMatch.waitForNonExistence(timeout: 20))
        let board = app.descendants(matching: .any)["snakes.board"].firstMatch
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "준비됨"), object: board)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
    }

    @MainActor func test_로딩_중에도_나간다() {
        let app = XCUIApplication()
        app.launchArguments = ["-noPush", "-noGameCenter", "-snakesFixture", "two-my-turn", "-snakesLoadDelay", "15000"]
        app.launch()
        XCTAssertTrue(app.buttons["snakes.loading.leave"].waitForExistence(timeout: 10))
        app.buttons["snakes.loading.leave"].tap()
        XCTAssertTrue(app.alerts["판에서 나가겠는가?"].buttons["나가기"].waitForExistence(timeout: 3))
        app.alerts["판에서 나가겠는가?"].buttons["나가기"].tap()
        XCTAssertEqual(app.descendants(matching: .any)["snakes.fixture.choice"].firstMatch.value as? String, "leave")
    }
}
