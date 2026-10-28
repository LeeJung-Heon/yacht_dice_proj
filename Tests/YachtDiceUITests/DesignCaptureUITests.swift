import XCTest

/// 디자인 검토용 캡처. 선반에 올린 주사위처럼 손으로 만들어야 보이는 상태를 남긴다.
final class DesignCaptureUITests: XCTestCase {
    @MainActor
    func test_선반에_주사위_다섯을_올린_모습() {
        for large in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-openingNoTimeout", "-openingComputerHand", "scissors"]
            if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
            app.launch()
            app.openYachtMenu()
            XCTAssertTrue(app.buttons["menu.bot"].waitForExistence(timeout: 10)); app.buttons["menu.bot"].tap()
            XCTAssertTrue(app.buttons["menu.bot.normal"].waitForExistence(timeout: 5)); app.buttons["menu.bot.normal"].tap()
            app.finishOpening()
            let roll = app.buttons["action.roll"]
            XCTAssertTrue(roll.waitForHittable(timeout: 15)); roll.tap()
            for index in 0..<5 {
                let die = app.buttons["action.die.\(index)"]
                XCTAssertTrue(die.waitForHittable(timeout: 10), "주사위 칩 \(index)")
                die.tap()
            }
            Thread.sleep(forTimeInterval: 1.5)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "design-shelf\(large ? "-ax5" : "")"; shot.lifetime = .keepAlways; add(shot)
            app.terminate()
        }
    }

    @MainActor
    func test_다섯_게임_명패의_차례_고리() {
        for game in ["yacht", "omok", "cuppong", "alkkagi", "archery"] {
            let app = XCUIApplication()
            app.launchArguments = ["-noGameCenter", "-noPush", "-resetMatch", "-fakeOnlineClock", game, "-fakeClockScenario", "turn"]
            app.launch()
            let ring = app.descendants(matching: .any).matching(identifier: "clock.turn.0").firstMatch
            XCTAssertTrue(ring.waitForExistence(timeout: 8), game)
            Thread.sleep(forTimeInterval: 2)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "design-ring-\(game)"; shot.lifetime = .keepAlways; add(shot)
            app.terminate()
        }
    }
}
