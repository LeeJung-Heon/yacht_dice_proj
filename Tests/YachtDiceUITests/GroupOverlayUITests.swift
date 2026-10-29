import XCTest

/// 다인 판의 화면 부품을 고정 화면으로 확인한다. 실제 판·서버 연결은 다루지 않는다.
final class GroupOverlayUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch(_ scenario: String, large: Bool = false, reduceMotion: Bool = false, hold: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeGroupOverlay", scenario,
                               "-UIPreferredContentSizeCategoryName", large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
        if hold { app.launchArguments.append("-groupOverlayHold") }
        if reduceMotion { app.launchArguments.append("-groupOverlayReduceMotion") }
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func assertOnScreen(_ app: XCUIApplication, _ item: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(item.exists, item.identifier, file: file, line: line)
        XCTAssertFalse(item.frame.isEmpty, item.identifier, file: file, line: line)
        XCTAssertTrue(app.windows.firstMatch.frame.insetBy(dx: -1, dy: -1).contains(item.frame),
                      "\(item.identifier)가 잘린다: \(item.frame)", file: file, line: line)
    }

    private func capture(_ app: XCUIApplication, _ name: String, large: Bool) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name + (large ? "-ax5" : "")
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func test_판돈이_있는_나가기_팝업은_손실과_계속되는_판을_알린다() {
        for large in [false, true] {
            let app = launch("leave", large: large)
            let popup = element(app, "group.leave.popup")
            XCTAssertTrue(popup.waitForExistence(timeout: 8))
            XCTAssertTrue(popup.label.contains("판에서 나갈까?"), popup.label)
            XCTAssertTrue(popup.label.contains("나가면 꼴찌로 빠지고 판돈 🪙 1만 원을 잃는다."), popup.label)
            XCTAssertTrue(popup.label.contains("나머지 사람은 끝까지 둔다."), popup.label)
            assertOnScreen(app, popup)
            for id in ["group.leave.confirm", "group.leave.stay"] {
                assertOnScreen(app, app.buttons[id])
                XCTAssertTrue(app.buttons[id].isHittable && app.buttons[id].isEnabled)
            }
            XCTAssertEqual(app.buttons["group.leave.confirm"].label, "나간다")
            XCTAssertEqual(app.buttons["group.leave.stay"].label, "계속 둔다")
            let backdrop = app.buttons["닫기"]
            XCTAssertTrue(backdrop.exists)
            XCTAssertTrue(backdrop.frame.insetBy(dx: -1, dy: -1).contains(app.windows.firstMatch.frame), "덮개가 화면 전체를 덮지 않는다")
            XCTAssertFalse(app.buttons["group.fixture.menu"].isHittable, "덮개 뒤의 메뉴가 눌린다")
            capture(app, "group-leave", large: large)
            app.buttons["group.leave.stay"].tap()
            XCTAssertTrue(app.staticTexts["판을 계속 둔다"].waitForExistence(timeout: 5))
            XCTAssertFalse(popup.exists)
            app.terminate()
        }
    }

    @MainActor
    func test_판돈이_없는_나가기_팝업은_돈을_말하지_않고_나가기_단추가_동작한다() {
        for large in [false, true] {
            let app = launch("leave-free", large: large)
            let popup = element(app, "group.leave.popup")
            XCTAssertTrue(popup.waitForExistence(timeout: 8))
            XCTAssertTrue(popup.label.contains("나가면 꼴찌로 빠진다."), popup.label)
            XCTAssertTrue(popup.label.contains("나머지 사람은 끝까지 둔다."), popup.label)
            for omitted in ["판돈", "🪙", "원", "잃는다"] { XCTAssertFalse(popup.label.contains(omitted), popup.label) }
            for item in [popup, app.buttons["group.leave.confirm"], app.buttons["group.leave.stay"]] { assertOnScreen(app, item) }
            capture(app, "group-leave-free", large: large)
            app.buttons["group.leave.confirm"].tap()
            XCTAssertTrue(app.staticTexts["판에서 나왔다"].waitForExistence(timeout: 5))
            XCTAssertFalse(popup.exists)
            app.terminate()
        }
    }

    @MainActor
    func test_빠짐_알림은_세_가지_이유를_화면_위에서_읽는다() {
        let cases = [("left", "주사위#0042가 나가 빠졌다"),
                     ("timeout", "주사위#0042가 시간을 넘겨 빠졌다"),
                     ("away", "주사위#0042가 자리를 오래 비워 빠졌다")]
        for large in [false, true] {
            for (reason, message) in cases {
                let app = launch("drop-\(reason)", large: large)
                let toast = element(app, "group.drop.toast")
                XCTAssertTrue(toast.waitForExistence(timeout: 8))
                XCTAssertEqual(toast.label, message)
                assertOnScreen(app, toast)
                XCTAssertLessThan(toast.frame.minY, app.windows.firstMatch.frame.midY)
                capture(app, "group-drop-\(reason)", large: large)
                app.terminate()
            }
        }
    }

    @MainActor
    func test_차례_띠는_나와_상대와_컴퓨터를_구분한다() {
        let cases = [("me", "내 차례"), ("other", "주사위#0042 차례"), ("bot", "컴퓨터 (보통) 차례")]
        for large in [false, true] {
            for (kind, message) in cases {
                let app = launch("turn-\(kind)", large: large)
                let banner = element(app, "group.turn.banner")
                XCTAssertTrue(banner.waitForExistence(timeout: 8))
                XCTAssertEqual(banner.label, message)
                assertOnScreen(app, banner)
                XCTAssertLessThan(banner.frame.minY, app.windows.firstMatch.frame.midY)
                capture(app, "group-turn-\(kind)", large: large)
                app.terminate()
            }
        }
    }

    @MainActor
    func test_빠짐_알림은_잠깐_보인_뒤_사라지고_동작_줄이기에서도_같다() {
        for reduceMotion in [false, true] {
            let app = launch("drop-timeout", reduceMotion: reduceMotion, hold: false)
            let replay = app.buttons["group.fixture.replay"]
            XCTAssertTrue(replay.waitForExistence(timeout: 8))
            let toast = element(app, "group.drop.toast")
            XCTAssertTrue(toast.waitForNonExistence(timeout: 6))
            replay.tap()
            XCTAssertTrue(toast.waitForExistence(timeout: 3))
            XCTAssertEqual(toast.label, "주사위#0042가 시간을 넘겨 빠졌다")
            capture(app, reduceMotion ? "group-drop-reduce-motion" : "group-drop-transient", large: false)
            XCTAssertTrue(toast.waitForNonExistence(timeout: 6))
            app.terminate()
        }
    }

    @MainActor
    func test_나가기_팝업의_바깥을_누르면_계속_둔다() {
        let app = launch("leave")
        let popup = element(app, "group.leave.popup")
        XCTAssertTrue(popup.waitForExistence(timeout: 8))
        popup.tap()
        XCTAssertTrue(popup.exists, "본문을 눌렀는데 팝업이 닫혔다")
        app.buttons["닫기"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        XCTAssertTrue(app.staticTexts["판을 계속 둔다"].waitForExistence(timeout: 5))
    }
}
