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
        app.enterCodeMenu()
        let card = app.descendants(matching: .any)["online.account"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(card.label.contains("주사위#0042"), card.label)
        XCTAssertFalse(app.textFields["online.nickname"].exists)
        capture(app, "account-online-card")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        // 코드 화면에서 돌아오면 로비이고, 로비의 뒤로가 게임 메뉴로 간다.
        XCTAssertTrue(app.buttons["lobby.back"].waitForExistence(timeout: 5)); app.buttons["lobby.back"].tap()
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
        XCTAssertTrue(app.buttons["hub.profile"].waitForExistence(timeout: 10))
        let compactName = app.staticTexts["hub.profile.name"]
        let tag = app.staticTexts["hub.profile.tag"]
        // 좁은 화면은 닉네임 다음 줄에 번호를 함께 표시한다.
        let number = compactName.exists ? compactName : tag
        XCTAssertTrue(number.exists)
        if compactName.exists {
            XCTAssertTrue(number.label.hasSuffix("\n#0042"), number.label)
        } else {
            XCTAssertEqual(number.label, "#0042")
        }
        XCTAssertTrue(app.windows.firstMatch.frame.contains(number.frame), "번호가 화면 밖으로 밀렸다")
        capture(app, "account-hub-ax5")
    }
}

extension AccountUITests {
    @MainActor
    func test_온라인_명패_신고_안내는_한_번만_보인다() {
        let app = launch(["-fakeOnlineClock", "yacht", "-fakeClockScenario", "turn", "-resetSafetyHint"])
        let hint = app.staticTexts["safety.hint"]
        XCTAssertTrue(hint.waitForExistence(timeout: 10))
        XCTAssertEqual(hint.label, "명패를 길게 누르면 신고·차단할 수 있다")
        capture(app, "safety-hint")
        XCTAssertTrue(hint.waitForNonExistence(timeout: 8))
        app.terminate()
        app.launchArguments.removeAll { $0 == "-resetSafetyHint" }
        app.launch()
        XCTAssertTrue(app.buttons["header.menu"].waitForExistence(timeout: 10))
        XCTAssertFalse(hint.waitForExistence(timeout: 6), "본 안내를 다시 띄웠다")
    }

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

extension AccountUITests {
    @MainActor
    func test_상대_명패에서_신고하고_차단한다() {
        let app = XCUIApplication()
        app.launchArguments = ["-noGameCenter", "-noPush", "-resetMatch", "-fakeOnlineClock", "omok", "-fakeClockScenario", "turn", "-fakeAccountPhoto"]
        app.launch()
        let seat = app.descendants(matching: .any)["players.seat.1"]
        XCTAssertTrue(seat.waitForExistence(timeout: 10))
        seat.press(forDuration: 1.0)
        let photo = app.buttons["report.photo"]
        XCTAssertTrue(photo.waitForExistence(timeout: 5), "상대 명패의 신고 메뉴가 없다")
        XCTAssertTrue(app.buttons["report.nickname"].exists && app.buttons["report.other"].exists && app.buttons["block.ask"].exists)
        capture(app, "safety-menu")
        photo.tap()
        XCTAssertTrue(app.alerts["신고했다"].waitForExistence(timeout: 5))
        app.alerts["신고했다"].buttons.firstMatch.tap()
        seat.press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["block.ask"].waitForExistence(timeout: 5)); app.buttons["block.ask"].tap()
        // 확인 창의 단추는 접근성 트리에 두 번 잡히므로 첫째를 누른다.
        let confirm = app.buttons["block.confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5)); confirm.tap()
        XCTAssertTrue(app.alerts["차단했다"].waitForExistence(timeout: 5))
        // 내 명패에는 신고 메뉴가 없다.
        app.alerts["차단했다"].buttons.firstMatch.tap()
        app.descendants(matching: .any)["players.seat.0"].press(forDuration: 1.0)
        XCTAssertFalse(app.buttons["report.photo"].waitForExistence(timeout: 2))
    }

    @MainActor
    func test_차단_목록에서_풀고_계정을_지운다() {
        let app = launch(["-fakeAccount", "주사위#0042", "-fakeBlocked"])
        let profile = app.buttons["hub.profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 10)); profile.tap()
        let unblock = app.buttons["profile.unblock.0"]
        XCTAssertTrue(unblock.waitForExistence(timeout: 5), "차단 목록이 없다")
        capture(app, "safety-profile")
        unblock.tap()
        XCTAssertFalse(unblock.waitForExistence(timeout: 2))
        if !app.buttons["profile.delete"].isHittable { app.swipeUp() }
        app.buttons["profile.delete"].tap()
        XCTAssertTrue(app.staticTexts["계정을 지우면 프로필과 사진이 사라지고 되돌릴 수 없다. 끝난 경기는 상대의 기록에 남는다."].waitForExistence(timeout: 5))
        app.buttons["delete.continue"].firstMatch.tap()
        let fake = app.buttons["delete.fakeConfirm"]
        XCTAssertTrue(fake.waitForExistence(timeout: 5), "Apple 재로그인 단계가 없다")
        capture(app, "safety-delete-reauth")
        fake.tap()
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
        XCTAssertEqual(profile.label, "로그인")
    }

    @MainActor
    func test_관리자는_신고를_보고_처리한다() {
        let app = launch(["-fakeAccount", "관리인#0001", "-fakeAdmin"])
        app.buttons["hub.profile"].tap()
        let admin = app.buttons["profile.admin"]
        XCTAssertTrue(admin.waitForExistence(timeout: 5)); admin.tap()
        XCTAssertTrue(app.descendants(matching: .any)["admin.reports"].waitForExistence(timeout: 5))
        for action in ["restore", "remove_photo", "reset_nickname", "suspend"] {
            XCTAssertTrue(app.buttons["admin.\(action).0"].exists, action)
        }
        capture(app, "safety-admin")
        app.buttons["admin.restore.0"].tap()
        XCTAssertFalse(app.buttons["admin.restore.0"].waitForExistence(timeout: 3), "처리한 신고가 목록에 남았다")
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
