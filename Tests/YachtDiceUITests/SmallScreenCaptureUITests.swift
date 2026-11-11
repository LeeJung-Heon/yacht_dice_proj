import XCTest

private extension XCUIElementQuery {
    var lastMatch: XCUIElement { element(boundBy: max(0, count - 1)) }
}

/// iPhone 17e에서 L·AX5의 새 화면을 같은 고정 자료로 비교한다.
final class SmallScreenCaptureUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch(_ arguments: [String], large: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-openingNoTimeout",
                               "-openingComputerHand", "scissors", "-fakeAccount", "주사위#0042", "-fakeWallet",
                               "-UIPreferredContentSizeCategoryName",
                               large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"] + arguments
        app.launch()
        return app
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String, _ large: Bool) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "small-\(name)-\(large ? "ax5" : "l")"
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    private func reveal(_ target: XCUIElement, in app: XCUIApplication, scroll: XCUIElement? = nil, requireHittable: Bool = true) {
        XCTAssertTrue(target.waitForExistence(timeout: 10))
        let viewport = scroll ?? app.scrollViews.firstMatch
        let window = app.windows.firstMatch.frame
        let navigation = app.navigationBars.firstMatch
        let top = navigation.exists ? max(50, navigation.frame.maxY) : 50
        let bottom = app.keyboards.firstMatch.exists ? app.keyboards.firstMatch.frame.minY : window.maxY - 34
        let visible = viewport.frame.intersection(CGRect(x: window.minX, y: top, width: window.width, height: bottom - top))
        for _ in 0..<16 {
            if (!requireHittable || target.isHittable), visible.contains(target.frame) { return }
            let delta = target.frame.minY < visible.minY
                ? max(40, min(140, visible.minY - target.frame.minY + 8))
                : -max(40, min(140, target.frame.maxY - visible.maxY + 8))
            let start = app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: visible.midX, dy: visible.midY))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: delta)))
        }
        XCTAssertTrue((!requireHittable || target.isHittable) && visible.contains(target.frame), "요소가 가려진다: \(target.identifier), \(target.frame), \(visible)")
    }

    @MainActor
    private func assertInside(_ app: XCUIApplication, _ ids: [String]) {
        let window = app.windows.firstMatch.frame
        for id in ids {
            let item = element(app, id)
            XCTAssertTrue(item.exists && !item.frame.isEmpty && window.contains(item.frame), "화면 밖이다: \(id), \(item.frame)")
        }
    }

    @MainActor
    private func openLobby(_ app: XCUIApplication) {
        let yacht = app.buttons["hub.yacht"]
        reveal(yacht, in: app); yacht.tap()
        let online = app.buttons["menu.online"]
        reveal(online, in: app); online.tap()
        // 배경은 읽기에서 숨기므로 읽는 중에도 늘 있는 머리말로 로비가 열렸는지 본다.
        XCTAssertTrue(element(app, "lobby.heading").waitForExistence(timeout: 10))
    }

    @MainActor
    func test허브와_지갑을_캡처한다() {
        for large in [false, true] {
            let app = launch(["-fakeRoom", "host", "-fakeRoomHub", "-fakeInvite"], large: large)
            XCTAssertTrue(app.buttons["hub.balance"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.buttons["hub.room"].waitForExistence(timeout: 10))
            assertInside(app, ["hub.invites", "hub.profile", "hub.balance", "hub.attendance"])
            // 이름을 두 줄로 나누는 보완은 400pt 미만 창(isNarrowScreen)에서만 그린다.
            if large, app.windows.firstMatch.frame.width < 400 {
                let name = element(app, "hub.profile.name")
                XCTAssertTrue(name.label.contains("주사위") && name.label.contains("#0042"))
                assertInside(app, ["hub.profile.name"])
            }
            capture(app, "hub", large)
            reveal(app.buttons["hub.room"], in: app)
            assertInside(app, ["hub.room"])
            capture(app, "hub-room", large)
            app.scrollViews.firstMatch.swipeDown()
            reveal(app.buttons["hub.balance"], in: app)
            app.buttons["hub.balance"].tap()
            XCTAssertTrue(element(app, "wallet.entry.8").waitForExistence(timeout: 10))
            capture(app, "wallet", large)
            reveal(element(app, "wallet.entry.8"), in: app)
            assertInside(app, ["wallet.entry.8"])
            capture(app, "wallet-entry", large)
            app.terminate()
        }
    }

    @MainActor
    func test로비와_방_만들기를_캡처한다() {
        for large in [false, true] {
            let app = launch(["-fakeLobby"], large: large)
            openLobby(app)
            let filters = ["lobby.filter.openSeat", "lobby.filter.noPassword", "lobby.filter.affordable"]
            assertInside(app, filters + ["hub.balance"])
            for index in 1..<filters.count {
                XCTAssertLessThan(app.buttons[filters[index - 1]].frame.maxX, app.buttons[filters[index]].frame.minX)
            }
            capture(app, "lobby", large)
            app.buttons["lobby.create"].tap()
            XCTAssertTrue(app.textFields["create.title"].waitForExistence(timeout: 5))
            capture(app, "create", large)
            let toggle = app.switches["create.password.toggle"]
            reveal(toggle, in: app, scroll: app.scrollViews.lastMatch)
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            reveal(app.buttons["create.submit"], in: app, scroll: app.scrollViews.lastMatch)
            capture(app, "create-password", large)
            app.terminate()
        }
    }

    @MainActor
    func test비밀번호_팝업을_캡처한다() {
        for large in [false, true] {
            let app = launch(["-fakeLobby"], large: large)
            openLobby(app)
            let room = app.buttons["lobby.room.20000000-0000-4000-8000-000000000002"]
            reveal(room, in: app); room.tap()
            XCTAssertTrue(app.secureTextFields["password.field"].waitForExistence(timeout: 5))
            capture(app, "password", large)
            app.secureTextFields["password.field"].tap()
            capture(app, "password-keyboard", large)
            let done = app.buttons["password.done"]
            XCTAssertTrue(done.waitForHittable(timeout: 3))
            XCTAssertTrue(app.windows.firstMatch.frame.contains(done.frame))
            done.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
            app.terminate()
        }
    }

    @MainActor
    func test초대_검색을_캡처한다() {
        for large in [false, true] {
            let app = launch(["-fakeLobby"], large: large)
            openLobby(app)
            app.buttons["lobby.create"].tap()
            let submit = app.buttons["create.submit"]
            reveal(submit, in: app, scroll: app.scrollViews.lastMatch); submit.tap()
            let invite = app.buttons["room.seat.1.invite"]
            reveal(invite, in: app); invite.tap()
            let search = app.textFields["invite.search"]
            XCTAssertTrue(search.waitForExistence(timeout: 5))
            search.tap(); search.typeText("주사")
            let hit = element(app, "invite.hit.00000000-0000-4000-8000-000000000042")
            XCTAssertTrue(hit.waitForExistence(timeout: 8))
            capture(app, "invite-search-keyboard", large)
            search.typeText("\n")
            capture(app, "invite-search", large)
            assertInside(app, ["invite.close", "invite.search"])
            let last = "invite.hit.00000000-0000-4000-8000-000000000911.send"
            let popup = app.scrollViews.containing(.textField, identifier: "invite.search").firstMatch
            reveal(app.buttons[last], in: app, scroll: popup, requireHittable: false)
            assertInside(app, [last])
            capture(app, "invite-search-bottom", large)
            // 겹친 대기실의 접근성 판정 대신 실제 단추를 눌러 전송 가능 여부까지 확인한다.
            app.buttons[last].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            XCTAssertTrue(app.buttons[last].waitForExistence(timeout: 3))
            // 읽는 이름은 누구에게 보냈는지까지 말한다.
            XCTAssertEqual(app.buttons[last].label, "주사위왕#0911에게 초대 보냄")
            app.terminate()
        }
    }

    @MainActor
    func test초대_수락을_캡처한다() {
        for large in [false, true] {
            let app = launch(["-fakeInvite"], large: large)
            let invite = app.buttons["hub.invites"]
            XCTAssertTrue(invite.waitForExistence(timeout: 10)); invite.tap()
            XCTAssertTrue(app.buttons["invite.accept"].waitForExistence(timeout: 8))
            capture(app, "invite-popup", large)
            assertInside(app, ["invite.popup", "invite.decline", "invite.accept"])
            reveal(app.buttons["invite.accept"], in: app, scroll: app.scrollViews.lastMatch)
            capture(app, "invite-popup-bottom", large)
            app.terminate()
        }
    }

    @MainActor
    func test대기실_2인과_4인을_캡처한다() {
        for large in [false, true] {
            for fixture in ["host", "host4"] {
                let app = launch(["-fakeRoom", fixture], large: large)
                XCTAssertTrue(app.buttons["room.start"].waitForExistence(timeout: 10))
                capture(app, "room-\(fixture)", large)
                app.scrollViews.firstMatch.swipeUp()
                capture(app, "room-\(fixture)-bottom", large)
                app.terminate()
            }
        }
    }

    @MainActor
    func test네_사람의_가위바위보를_캡처한다() {
        for large in [false, true] {
            for phase in ["throwing", "reveal", "redo", "narrowed", "direction", "decided"] {
                let app = launch(["-fakeMultiOpening", "4", phase], large: large)
                XCTAssertTrue(element(app, "multi.seat.0").waitForExistence(timeout: 10))
                capture(app, "opening-\(phase)", large)
                if phase == "throwing" || phase == "direction" || phase == "decided" {
                    app.scrollViews.firstMatch.swipeUp()
                    capture(app, "opening-\(phase)-bottom", large)
                }
                app.terminate()
            }
        }
    }

    @MainActor
    func test다인_판과_결과를_캡처한다() {
        for large in [false, true] {
            for phase in ["play", "result"] {
                let app = launch(["-fakeGroupMatch", phase, "-fakeMatchMoney", "win"], large: large)
                XCTAssertTrue(element(app, phase == "result" ? "group.result.row.0" : "players.seat.0").waitForExistence(timeout: 10))
                capture(app, "match-\(phase)", large)
                if phase == "result" {
                    let scroll = app.scrollViews.containing(.any, identifier: "group.result.row.0").firstMatch
                    for _ in 0..<4 { scroll.swipeUp() }
                    assertInside(app, ["group.result.return", "group.result.row.2"])
                    capture(app, "match-result-bottom", large)
                    app.buttons["group.result.return"].tap()
                    XCTAssertTrue(app.buttons["menu.solo"].waitForExistence(timeout: 5))
                }
                app.terminate()
            }
            for fixture in ["4", "tie", "botfirst"] {
                let app = launch(["-fakeGroupResult", fixture], large: large)
                XCTAssertTrue(element(app, "group.result.row.0").waitForExistence(timeout: 10))
                capture(app, "result-\(fixture)", large)
                reveal(element(app, "group.result.row.2"), in: app)
                capture(app, "result-\(fixture)-bottom", large)
                app.terminate()
            }
        }
    }
}
