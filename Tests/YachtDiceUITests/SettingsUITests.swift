import XCTest

final class SettingsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        let scroll = app.scrollViews.containing(.any, identifier: element.identifier).firstMatch
        for _ in 0..<8 {
            if element.exists && scroll.frame.insetBy(dx: 0, dy: 4).contains(element.frame) { return }
            scroll.swipeUp(velocity: .slow)
        }
        XCTFail("요소를 화면 안에서 읽을 수 없다: \(element.identifier)")
    }

    @MainActor
    private func checkCredits(large: Bool) {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter",
                               "-UIPreferredContentSizeCategoryName",
                               large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
        app.launch()
        let settings = app.buttons["menu.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        XCTAssertTrue(app.switches["settings.sound"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["settings.haptics"].exists)
        let credit = app.buttons["settings.hwatuCredits"]
        XCTAssertTrue(credit.waitForExistence(timeout: 5))
        reveal(credit, in: app)
        XCTAssertEqual(credit.label, "화투 그림 출처")
        credit.tap()
        let author = app.staticTexts["hwatu.credits.author"]
        XCTAssertTrue(author.waitForExistence(timeout: 5))
        XCTAssertEqual(author.label, "Marcus Richert")
        XCTAssertTrue(app.scrollViews.containing(.staticText, identifier: author.identifier).firstMatch.frame.contains(author.frame))
        let suffix = large ? "-ax5" : "-l"
        capture(app, "hwatu-credits" + suffix)
        let original = app.descendants(matching: .any).matching(identifier: "hwatu.credits.original").firstMatch
        reveal(original, in: app)
        XCTAssertTrue(original.isHittable)
        let license = app.descendants(matching: .any).matching(identifier: "hwatu.credits.license").firstMatch
        reveal(license, in: app)
        XCTAssertEqual(license.label, "CC BY-SA 4.0")
        XCTAssertTrue(license.isHittable)
        capture(app, "hwatu-credits-license" + suffix)
        let sharing = app.staticTexts["hwatu.credits.shareAlike"]
        reveal(sharing, in: app)
        XCTAssertEqual(sharing.label, "다듬은 그림도 같은 라이선스로 공개한다.")
        // 라이선스가 요구하는 다듬은 그림의 공개 묶음과 뒷면 표기를 보인다.
        let modified = app.descendants(matching: .any).matching(identifier: "hwatu.credits.modifiedSource").firstMatch
        reveal(modified, in: app)
        XCTAssertTrue(modified.isHittable)
        let back = app.staticTexts["hwatu.credits.back"]
        reveal(back, in: app)
        XCTAssertEqual(back.label, "뒷면: Yacht Dice project · CC BY-SA 4.0.")
        capture(app, "hwatu-credits-notice" + suffix)
        app.navigationBars["화투 그림 출처"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(credit.waitForExistence(timeout: 5))
        app.buttons["완료"].tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
    }

    @MainActor func test_설정에서_화투_출처를_연다_L() { checkCredits(large: false) }
    @MainActor func test_설정에서_화투_출처를_연다_AX5() { checkCredits(large: true) }
}
