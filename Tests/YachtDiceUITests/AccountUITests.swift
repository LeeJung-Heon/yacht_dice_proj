import XCTest

/// 계정 화면. 실제 Apple 로그인 없이 고정 계정 인자로 로그인 전후 상태를 본다.
final class AccountUITests: XCTestCase {
    private func launch(_ extra: [String], large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-openingNoTimeout", "-openingComputerHand", "scissors"] + extra
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launch()
        return app
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }

    @MainActor
    func test_로그인_전에는_온라인이_로그인을_묻고_닫으면_돌아가며_컴퓨터_대전은_된다() {
        let app = launch(["-fakeSignedOut"])
        let profile = app.buttons["hub.profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 10))
        XCTAssertEqual(profile.label, "로그인")
        app.openYachtMenu()
        let online = app.buttons["menu.online"]
        XCTAssertTrue(online.waitForExistence(timeout: 5)); online.tap()
        let apple = app.buttons["login.apple"]
        XCTAssertTrue(apple.waitForExistence(timeout: 5), "온라인 메뉴가 로그인을 묻지 않는다")
        XCTAssertTrue(app.staticTexts["온라인 대전과 프로필은 로그인해야 쓸 수 있다"].exists)
        capture(app, "account-login")
        app.buttons["login.close"].tap()
        XCTAssertTrue(online.waitForExistence(timeout: 5), "로그인을 닫았는데 게임 메뉴로 돌아가지 않았다")
        XCTAssertFalse(app.buttons["online.create"].exists)
        app.buttons["menu.bot"].tap()
        XCTAssertTrue(app.buttons["menu.bot.normal"].waitForExistence(timeout: 5)); app.buttons["menu.bot.normal"].tap()
        XCTAssertTrue(app.buttons["opening.hand.rock"].waitForExistence(timeout: 10), "로그인 없이 컴퓨터 대전을 시작하지 못했다")
    }

    @MainActor
    func test_계정이면_이름이_보이고_닉네임을_바꾸고_로그아웃한다() {
        let app = launch(["-fakeAccount", "주사위#0042"])
        let profile = app.buttons["hub.profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 10))
        XCTAssertEqual(profile.label, "주사위#0042")
        app.openYachtMenu()
        app.buttons["menu.online"].tap()
        let card = app.descendants(matching: .any)["online.account"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(card.label.contains("주사위#0042"), card.label)
        XCTAssertFalse(app.textFields["online.nickname"].exists)
        capture(app, "account-online-card")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["menu.back"].tap()
        XCTAssertTrue(profile.waitForExistence(timeout: 5)); profile.tap()
        XCTAssertTrue(app.staticTexts["profile.name"].waitForExistence(timeout: 5))
        capture(app, "account-profile")
        app.buttons["profile.rename"].tap()
        let field = app.textFields["nickname.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["다른 사람에게 닉네임#번호로 보인다"].exists)
        capture(app, "account-nickname")
        field.tap(); field.clearAndType("윷놀이")
        app.buttons["nickname.save"].tap()
        XCTAssertTrue(app.staticTexts["윷놀이#0042"].waitForExistence(timeout: 5), "바꾼 닉네임과 같은 번호가 보이지 않는다")
        app.buttons["profile.signOut"].tap()
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
        XCTAssertEqual(profile.label, "로그인")
    }

    @MainActor
    func test_로그인하며_기록을_옮기면_알린다() {
        let app = launch(["-fakeTransfer"])
        XCTAssertTrue(app.staticTexts["이 기기의 기록을 계정으로 옮겼다"].waitForExistence(timeout: 10))
    }

    @MainActor
    func test_큰_글자에서도_번호는_남는다() {
        let app = launch(["-fakeAccount", "가나다라마바사아자차#0042"], large: true)
        let tag = app.staticTexts["hub.profile.tag"]
        XCTAssertTrue(tag.waitForExistence(timeout: 10))
        XCTAssertEqual(tag.label, "#0042")
        XCTAssertTrue(app.windows.firstMatch.frame.contains(tag.frame), "번호가 화면 밖으로 밀렸다")
        capture(app, "account-hub-ax5")
    }
}

extension AccountUITests {
    /// 다섯 게임의 온라인 명패에 아바타가 들어간 모습을 기본·큰 글자로 남긴다. 명패는 자식을 한 접근성 요소로 묶으므로
    /// 아바타와 고리·접속 점이 겹치지 않는지는 캡처로 확인한다.
    @MainActor
    func test_다섯_게임의_온라인_명패에_아바타가_들어간다() {
        for game in ["yacht", "omok", "cuppong", "alkkagi", "archery"] {
            for large in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-noGameCenter", "-noPush", "-resetMatch", "-fakeOnlineClock", game,
                                       "-fakeClockScenario", "turn", "-fakeAccountPhoto"]
                if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
                app.launch()
                XCTAssertTrue(app.descendants(matching: .any)["players.seat.1"].waitForExistence(timeout: 10), game)
                XCTAssertTrue(app.descendants(matching: .any)["clock.turn.0"].waitForExistence(timeout: 5), game)
                Thread.sleep(forTimeInterval: 1)
                capture(app, "avatar-\(game)\(large ? "-ax5" : "")")
                app.terminate()
            }
        }
    }
}

extension XCUIElement {
    /// 이미 적힌 글자를 지우고 새로 적는다.
    func clearAndType(_ text: String) {
        if let current = value as? String, !current.isEmpty {
            typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        typeText(text)
    }
}
