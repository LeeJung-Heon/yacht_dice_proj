import XCTest

final class ArcheryLoadingUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func cover(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["archery.loading"].firstMatch
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }

    @MainActor private func start(_ venue: String, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-openingNoTimeout", "-openingComputerHand", "scissors"] + extra
        app.launch()
        let tile = app.buttons["hub.archery"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        for _ in 0..<4 where !tile.isHittable { app.swipeUp() }
        tile.tap()
        let choice = app.buttons["menu.archery.venue.\(venue)"]
        for _ in 0..<4 where !choice.isHittable || choice.frame.maxX > app.frame.maxX - 8 {
            app.scrollViews["menu.archery.venues"].swipeLeft()
        }
        choice.tap()
        capture(app, "loading-menu-\(venue)")
        app.buttons["menu.archery.local"].tap()
        app.buttons["menu.archery.local.start"].tap()
        app.finishOpening(local: true)
        return app
    }

    @MainActor func test_네_사로를_덮고_준비된_과녁을_드러낸다() {
        for (venue, title) in [("dusk", "해 질 녘"), ("forest", "한낮 숲속"), ("snow", "눈 덮인 아침"), ("coast", "바닷가 절벽")] {
            let app = start(venue, extra: ["-archeryLoadDelay", "6000"])
            XCTAssertTrue(cover(app).waitForExistence(timeout: 8))
            XCTAssertEqual(cover(app).label, "\(title) 사로를 준비하고 있다")
            XCTAssertFalse(app.descendants(matching: .any)["archery.bow"].exists)
            capture(app, "loading-\(venue)")
            XCTAssertTrue(cover(app).waitForNonExistence(timeout: 20))
            XCTAssertTrue(app.otherElements["archery.field"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.otherElements["archery.field"].value as? String, venue)
            XCTAssertTrue(app.descendants(matching: .any)["archery.bow"].waitForExistence(timeout: 5))
            capture(app, "loading-ready-\(venue)")
            app.terminate()
        }
    }

    @MainActor func test_실패와_큰_글자에서_다시_시도한다() {
        let app = start("snow", extra: ["-archeryLoadFail", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        let retry = app.buttons["archery.loading.retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 8))
        XCTAssertTrue(retry.isHittable)
        XCTAssertGreaterThanOrEqual(retry.frame.height, 44)
        XCTAssertTrue(app.staticTexts["판을 불러오지 못했다"].exists)
        capture(app, "loading-failure-large")
        retry.tap()
        XCTAssertTrue(cover(app).waitForNonExistence(timeout: 20))
        XCTAssertTrue(app.descendants(matching: .any)["archery.bow"].waitForExistence(timeout: 5))
    }

    @MainActor func test_로딩_중에도_나간다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeOnlineClock", "archery", "-fakeClockScenario", "mine", "-archeryLoadDelay", "15000"]
        app.launch()
        let leave = app.buttons["archery.loading.leave"]
        XCTAssertTrue(leave.waitForExistence(timeout: 8))
        XCTAssertGreaterThanOrEqual(leave.frame.height, 44)
        leave.tap()
        XCTAssertTrue(app.buttons["menu.archery.local"].waitForExistence(timeout: 8))
        XCTAssertFalse(cover(app).exists)
    }

    @MainActor func test_줄인_움직임과_온라인_갱신을_반영한다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeOnlineClock", "archery", "-fakeClockScenario", "opponent", "-archeryLoadDelay", "6000", "-archeryReduceMotion", "-archeryLoadIncoming"]
        app.launch()
        XCTAssertTrue(cover(app).waitForExistence(timeout: 8))
        capture(app, "loading-reduced")
        XCTAssertTrue(cover(app).waitForNonExistence(timeout: 20))
        XCTAssertTrue(app.otherElements["archery.field"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.otherElements["players.seat.1"].label.contains("남은 2발"))
        XCTAssertFalse(app.staticTexts["archery.impact"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["archery.bow"].waitForExistence(timeout: 5))
        capture(app, "loading-incoming-ready")
    }

    @MainActor func test_로딩_중_서버가_끝낸_판은_결과를_보인다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeOnlineClock", "archery", "-fakeClockScenario", "timeout", "-archeryLoadDelay", "15000"]
        app.launch()
        XCTAssertTrue(cover(app).waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["archery.result"].waitForExistence(timeout: 12))
        XCTAssertFalse(cover(app).exists)
        XCTAssertTrue(app.buttons["archery.back"].isHittable)
    }

}
