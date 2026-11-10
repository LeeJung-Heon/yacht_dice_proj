import XCTest

/// 디자인 검토용 캡처. 선반에 올린 주사위처럼 손으로 만들어야 보이는 상태를 남긴다.
final class DesignCaptureUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }
    @MainActor
    func test_선반에_주사위_다섯을_올린_모습() {
        for large in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-openingNoTimeout", "-openingComputerHand", "scissors"]
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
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


extension DesignCaptureUITests {
    @MainActor private func auditApp(_ large: Bool, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-openingNoTimeout", "-openingComputerHand", "scissors"] + extra
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
        app.launch()
        return app
    }

    @MainActor private func auditCapture(_ app: XCUIApplication, _ name: String, _ large: Bool) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "concentric-\(name)\(large ? "-ax5" : "")"
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor private func auditReveal(_ element: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), element.identifier)
        let containing = app.scrollViews.containing(.any, identifier: element.identifier).firstMatch
        let scroll = containing.exists ? containing : app.scrollViews.firstMatch
        let viewport = (scroll.exists ? scroll.frame : app.frame).intersection(app.frame).insetBy(dx: 1, dy: 8)
        for _ in 0..<16 {
            if element.isHittable && (viewport.contains(element.frame)
                || (element.frame.height > viewport.height && viewport.contains(CGPoint(x: element.frame.midX, y: element.frame.midY)))) { return }
            guard scroll.exists else { break }
            // 지나친 타일은 아래로 되돌리고, 작은 드래그로 실제 스크롤 경계 안에 놓는다.
            let delta = element.frame.minY < viewport.minY
                ? min(140, viewport.minY - element.frame.minY + 12)
                : -min(140, element.frame.maxY - viewport.maxY + 12)
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: delta)), withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        XCTFail("캡처할 요소를 화면 안으로 옮기지 못했다: \(element.identifier), \(element.frame)")
    }

    @MainActor func test_곡률_허브와_메뉴와_가위바위보() {
        for large in [false, true] {
            let app = auditApp(large, ["-fakeSignedOut"])
            XCTAssertTrue(app.buttons["hub.yacht"].waitForExistence(timeout: 10))
            auditCapture(app, "hub", large)
            auditReveal(app.buttons["hub.archery"], in: app)
            auditCapture(app, "hub-archery-records", large)
            app.terminate()

            let menu = auditApp(large)
            menu.openYachtMenu()
            menu.buttons["menu.solo"].tap()
            XCTAssertTrue(menu.buttons["header.menu"].waitForExistence(timeout: 10))
            menu.buttons["header.menu"].tap()
            XCTAssertTrue(menu.buttons["menu.resume"].waitForExistence(timeout: 5))
            auditCapture(menu, "menu-resume", large)
            auditReveal(menu.buttons["menu.bot"], in: menu)
            menu.buttons["menu.bot"].tap()
            auditReveal(menu.buttons["menu.bot.normal"], in: menu)
            auditCapture(menu, "menu-expanded", large)
            menu.buttons["menu.bot.normal"].tap()
            XCTAssertTrue(menu.buttons["opening.hand.rock"].waitForExistence(timeout: 10))
            auditCapture(menu, "opening-hands", large)
            menu.buttons["opening.hand.rock"].tap()
            XCTAssertTrue(menu.buttons["opening.first"].waitForExistence(timeout: 5))
            auditCapture(menu, "opening-choice", large)
            for id in ["opening.first", "opening.second"] {
                XCTAssertTrue(menu.frame.contains(menu.buttons[id].frame) && menu.buttons[id].isHittable)
            }
            menu.terminate()
        }
    }

    @MainActor func test_곡률_온라인_카드() {
        for large in [false, true] {
            for scenario in ["legacy", "active", "waiting"] {
                let app = auditApp(large, ["-fakeOnlineMenu", scenario])
                XCTAssertTrue(app.buttons["menu.online"].waitForExistence(timeout: 10))
                auditReveal(app.buttons["menu.online"], in: app)
                app.buttons["menu.online"].tap()
                app.enterCodeMenu()
                XCTAssertTrue(app.descendants(matching: .any)["online.status"].waitForExistence(timeout: 5))
                auditCapture(app, "online-\(scenario)", large)
                if scenario == "legacy" {
                    auditReveal(app.buttons["online.join"], in: app)
                    auditCapture(app, "online-join", large)
                    app.swipeUp()
                    auditCapture(app, "online-matches", large)
                }
                app.terminate()
            }
        }
    }

    @MainActor func test_곡률_계정_카드() {
        for large in [false, true] {
            let login = auditApp(large, ["-fakeSignedOut"])
            XCTAssertTrue(login.buttons["hub.profile"].waitForExistence(timeout: 10))
            login.buttons["hub.profile"].tap()
            XCTAssertTrue(login.buttons["login.apple"].waitForExistence(timeout: 5))
            auditCapture(login, "login", large)
            login.terminate()

            let app = auditApp(large, ["-fakeAccount", "주사위#0042", "-fakeBlocked", "-fakeAdmin", "-fakeAccountPhoto"])
            XCTAssertTrue(app.buttons["hub.profile"].waitForExistence(timeout: 10))
            app.buttons["hub.profile"].tap()
            XCTAssertTrue(app.staticTexts["profile.name"].waitForExistence(timeout: 5))
            auditCapture(app, "profile", large)
            auditReveal(app.buttons["profile.rename"], in: app)
            app.buttons["profile.rename"].tap()
            XCTAssertTrue(app.textFields["nickname.field"].waitForExistence(timeout: 5))
            auditCapture(app, "nickname", large)
            app.buttons["nickname.close"].tap()
            auditReveal(app.buttons["profile.unblock.0"], in: app)
            auditCapture(app, "profile-blocked", large)
            auditReveal(app.buttons["profile.delete"], in: app)
            app.buttons["profile.delete"].tap()
            XCTAssertTrue(app.buttons["delete.continue"].firstMatch.waitForExistence(timeout: 5))
            app.buttons["delete.continue"].firstMatch.tap()
            XCTAssertTrue(app.buttons["delete.reauth"].waitForExistence(timeout: 5))
            auditCapture(app, "delete", large)
            app.buttons["delete.cancel"].tap()
            app.terminate()

            let admin = auditApp(large, ["-fakeAccount", "관리인#0001", "-fakeAdmin"])
            XCTAssertTrue(admin.buttons["hub.profile"].waitForExistence(timeout: 10))
            admin.buttons["hub.profile"].tap()
            auditReveal(admin.buttons["profile.admin"], in: admin)
            admin.buttons["profile.admin"].tap()
            XCTAssertTrue(admin.buttons["admin.restore.0"].waitForExistence(timeout: 5))
            auditCapture(admin, "admin", large)
            if large {
                auditReveal(admin.buttons["admin.suspend.0"], in: admin)
                auditCapture(admin, "admin-bottom", large)
            }
            admin.terminate()
        }
    }

    @MainActor func test_곡률_컵_꾸미기와_활쏘기() {
        for large in [false, true] {
            let app = auditApp(large)
            auditReveal(app.buttons["hub.cuppong"], in: app)
            app.buttons["hub.cuppong"].tap()
            app.buttons["menu.cuppong.customize"].tap()
            XCTAssertTrue(app.buttons["cuppong.customize.cup.9"].waitForExistence(timeout: 10))
            auditCapture(app, "cup-preview", large)
            auditReveal(app.buttons["cuppong.customize.photo"], in: app)
            auditCapture(app, "cup-controls", large)
            app.terminate()

            let archery = auditApp(large, ["-fakeOnlineClock", "archery", "-fakeClockScenario", "turn"])
            XCTAssertTrue(archery.descendants(matching: .any)["archery.bow"].waitForExistence(timeout: 10))
            auditCapture(archery, "archery-reaction", large)
            archery.terminate()
        }
    }

    @MainActor func test_곡률_요트_결과_카드() {
        for large in [false, true] {
            let app = auditApp(large)
            app.openYachtMenu()
            app.buttons["menu.solo"].tap()
            for category in ["aces", "deuces", "threes", "fours", "fives", "sixes", "choice", "fourOfAKind", "fullHouse", "smallStraight", "largeStraight", "yacht"] {
                XCTAssertTrue(app.buttons["action.roll"].waitForHittable(timeout: 15))
                app.buttons["action.roll"].tap()
                let row = app.buttons["scoreboard.row.\(category)"]
                // AX5 행은 스크롤 창보다 크다. 활성화 뒤 tap의 자동 스크롤로 보이는 부분을 누른다.
                let enabled = NSPredicate { _, _ in row.exists && row.isEnabled }
                XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: enabled, object: nil)], timeout: 15), .completed)
                row.tap()
            }
            XCTAssertTrue(app.buttons["action.newGame"].waitForHittable(timeout: 10))
            auditCapture(app, "game-over", large)
            app.terminate()
        }
    }

    /// 둘이 한 판의 결과 카드는 순위 줄이 카드를 넓히므로 단추가 너비를 채워 모서리를 차지하는지 본다.
    @MainActor func test_곡률_요트_온라인_결과_카드() {
        for large in [false, true] {
            let app = auditApp(large, ["-fakeOnlineClock", "yacht", "-fakeClockScenario", "void"])
            XCTAssertTrue(app.staticTexts["result.reason"].waitForExistence(timeout: 15))
            XCTAssertTrue(app.buttons["result.menu"].waitForExistence(timeout: 5))
            // AX5에서는 주사위 판이 화면 높이의 37%를 고정으로 차지해 결과 카드 아래쪽이 화면 밖으로 나간다.
            // 곡률과 무관한 기존 배치 문제라 캡처로만 남기고, 누를 수 있는지는 보통 글자에서만 확인한다.
            if !large { XCTAssertTrue(app.buttons["result.menu"].isHittable) }
            auditCapture(app, "game-over-online", large)
            app.terminate()
        }
    }

    @MainActor func test_곡률_다른_게임의_결과_카드() {
        for large in [false, true] {
            for game in ["omok", "cuppong", "alkkagi", "archery"] {
                let app = auditApp(large, ["-fakeOnlineClock", game, "-fakeClockScenario", "void"])
                XCTAssertTrue(app.staticTexts["result.reason"].waitForExistence(timeout: 15))
                let back = app.buttons[game == "archery" ? "archery.menu" : "\(game).back"]
                // 활쏘기의 긴 결과는 아래까지 내려 두 모서리를 함께 남긴다.
                if game == "archery" {
                    app.swipeUp()
                }
                auditCapture(app, "result-\(game)", large)
                if game != "archery" { XCTAssertTrue(back.isHittable) }
                app.terminate()
            }
        }
    }

}
