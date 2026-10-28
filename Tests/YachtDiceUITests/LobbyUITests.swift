import XCTest

/// P18a 로비·대기실·초대. 고정 백엔드(`-fakeLobby`, `-fakeRoom`, `-fakeInvite`)로 화면 흐름을 본다.
final class LobbyUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: [String], large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-openingNoTimeout", "-openingComputerHand", "scissors",
                               "-fakeAccount", "주사위#0042", "-fakeWallet"] + extra
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
        app.launch()
        return app
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func onScreen(_ app: XCUIApplication, _ e: XCUIElement) -> Bool {
        app.windows.firstMatch.frame.insetBy(dx: -1, dy: -1).contains(e.frame)
    }

    @MainActor private func openLobby(_ app: XCUIApplication) {
        app.openYachtMenu()
        XCTAssertTrue(app.buttons["menu.online"].waitForExistence(timeout: 8)); app.buttons["menu.online"].tap()
        XCTAssertTrue(element(app, "lobby.screen").waitForExistence(timeout: 8))
    }

    private static let roomIDs = (1...6).map { String(format: "20000000-0000-4000-8000-%012d", $0).lowercased() }

    @MainActor
    func test_로비는_방을_두_줄_세_칸으로_보이고_테두리_색으로_상태를_가른다() {
        let app = launch(["-fakeLobby"])
        openLobby(app)
        app.buttons["lobby.filter.openSeat"].tap() // 기본으로 켜진 빈자리 필터를 꺼 꽉 찬 방도 보이게 한다
        let first = app.buttons["lobby.room.\(Self.roomIDs[0])"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(first.label.contains("한 판만 하실 분") && first.label.contains("1/2명") && first.label.contains("5만 원"), first.label)
        XCTAssertTrue(app.buttons["lobby.room.\(Self.roomIDs[1])"].label.contains("비밀번호 방"))
        XCTAssertTrue(app.buttons["lobby.room.\(Self.roomIDs[5])"].label.contains("꽉 찬 방"))
        let second = app.buttons["lobby.room.\(Self.roomIDs[1])"], third = app.buttons["lobby.room.\(Self.roomIDs[2])"]
        XCTAssertEqual(first.frame.minY, second.frame.minY, accuracy: 2, "한 줄에 두 칸이 아니다")
        XCTAssertGreaterThan(third.frame.minY, first.frame.maxY - 1)
        capture(app, "lobby")
    }

    @MainActor
    func test_필터_아이콘을_켜면_조건대로_걸러진다() {
        let app = launch(["-fakeLobby"])
        openLobby(app)
        let full = app.buttons["lobby.room.\(Self.roomIDs[5])"]
        XCTAssertFalse(full.waitForExistence(timeout: 2), "빈자리 필터가 켜져 있는데 꽉 찬 방이 보인다")
        app.buttons["lobby.filter.noPassword"].tap()
        XCTAssertFalse(app.buttons["lobby.room.\(Self.roomIDs[1])"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["lobby.filter.noPassword"].isSelected)
        app.buttons["lobby.filter.affordable"].tap()
        XCTAssertFalse(app.buttons["lobby.room.\(Self.roomIDs[3])"].waitForExistence(timeout: 2), "잔액 32만 원으로 50만 원 방이 보인다")
        XCTAssertTrue(app.buttons["lobby.room.\(Self.roomIDs[0])"].exists)
    }

    @MainActor
    func test_방_만들기_팝업으로_제목_판돈_비밀번호를_정해_방을_만든다() {
        let app = launch(["-fakeLobby"])
        openLobby(app)
        app.buttons["lobby.create"].tap()
        let title = app.textFields["create.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap(); title.typeText(" 하자\n")
        app.buttons["create.stake.50000"].tap()
        XCTAssertTrue(app.buttons["create.capacity.2"].exists)
        // 토글은 줄 전체를 차지하므로 오른쪽의 스위치 자리를 누른다.
        app.switches["create.password.toggle"].coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let pw = app.secureTextFields["create.password"]
        XCTAssertTrue(pw.waitForExistence(timeout: 3)); pw.tap(); pw.typeText("1234")
        capture(app, "create")
        app.buttons["create.submit"].tap()
        XCTAssertTrue(element(app, "room.screen").waitForExistence(timeout: 8))
    }

    @MainActor
    func test_비밀번호_방은_입력_팝업이_뜨고_틀리면_알린다() {
        let app = launch(["-fakeLobby"])
        openLobby(app)
        app.buttons["lobby.room.\(Self.roomIDs[1])"].tap()
        let field = app.secureTextFields["password.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap(); field.typeText("0000")
        app.buttons["password.submit"].tap()
        XCTAssertTrue(app.staticTexts["비밀번호가 맞지 않다"].waitForExistence(timeout: 5))
        field.tap(); field.typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + "1234")
        app.buttons["password.submit"].tap()
        XCTAssertTrue(element(app, "room.screen").waitForExistence(timeout: 8))
    }

    @MainActor
    func test_가장_큰_글자에서_로비와_팝업이_화면_안에_있다() {
        let app = launch(["-fakeLobby"], large: true)
        openLobby(app)
        let create = app.buttons["lobby.create"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        if !onScreen(app, create) { app.swipeUp() }
        XCTAssertTrue(onScreen(app, create))
        capture(app, "lobby-ax5")
        create.tap()
        let submit = app.buttons["create.submit"]
        XCTAssertTrue(submit.waitForExistence(timeout: 5))
        if !onScreen(app, submit) { app.swipeUp() }
        XCTAssertTrue(onScreen(app, submit), "\(submit.frame)")
        capture(app, "create-ax5")
    }
}
