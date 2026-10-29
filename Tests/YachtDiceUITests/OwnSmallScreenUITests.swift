import XCTest

/// 맡은 로비·대기실·다인 판을 L과 AX5에서 실제 화면 크기로 점검한다.
final class OwnSmallScreenUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func launch(_ extra: [String], large: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeAccount", "주사위#0042", "-fakeWallet",
                               "-UIPreferredContentSizeCategoryName",
                               large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"] + extra
        app.launch()
        return app
    }

    @MainActor private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "own-small-" + name; shot.lifetime = .keepAlways; add(shot)
    }

    @MainActor private func assertInside(_ app: XCUIApplication, _ ids: [String], file: StaticString = #filePath, line: UInt = #line) {
        let screen = app.windows.firstMatch.frame.insetBy(dx: -1, dy: -1)
        for id in ids {
            let item = element(app, id)
            XCTAssertTrue(item.exists && !item.frame.isEmpty && screen.contains(item.frame), "\(id)가 화면 밖이다: \(item.frame)", file: file, line: line)
        }
    }

    @MainActor private func reveal(_ app: XCUIApplication, _ item: XCUIElement) {
        let scroll = app.scrollViews.firstMatch
        let viewport = scroll.frame.insetBy(dx: 0, dy: 8)
        for _ in 0..<8 {
            if item.exists && viewport.contains(item.frame) && item.isHittable { return }
            if item.exists && item.frame.minY < viewport.minY {
                scroll.swipeDown(velocity: .slow)
            } else {
                scroll.swipeUp(velocity: .slow)
            }
        }
    }

    @MainActor private func lobby(large: Bool) {
        let suffix = large ? "ax5" : "l"
        let app = launch(["-fakeLobby", "-fakeRoom", "host", "-openCodeMenu", "yacht"], large: large)
        let back = app.buttons["로비로"]
        XCTAssertTrue(back.waitForHittable(timeout: 8)); back.tap()
        XCTAssertTrue(app.buttons["lobby.myRoom"].waitForExistence(timeout: 8))
        capture(app, "lobby-my-room-\(suffix)")
        assertInside(app, ["hub.balance", "lobby.myRoom", "lobby.filter.openSeat", "lobby.filter.noPassword", "lobby.filter.affordable"])
        if large {
            assertInside(app, ["lobby.myRoom.title"])
            XCTAssertGreaterThanOrEqual(app.buttons["hub.balance"].frame.width, 200, "AX5 잔액이 줄임표로 잘린다")
        }
        app.buttons["lobby.myRoom"].tap()
        XCTAssertTrue(app.buttons["room.leave"].waitForHittable(timeout: 8)); app.buttons["room.leave"].tap()
        let firstID = "lobby.room.20000000-0000-4000-8000-000000000001"
        XCTAssertTrue(app.buttons[firstID].waitForExistence(timeout: 8))
        capture(app, "lobby-top-\(suffix)")
        assertInside(app, ["hub.balance", "lobby.filter.openSeat", firstID])
        reveal(app, app.buttons["lobby.create"])
        capture(app, "lobby-create-\(suffix)")
        assertInside(app, ["lobby.create"])
        app.buttons["lobby.create"].tap()
        XCTAssertTrue(app.buttons["create.cancel"].waitForExistence(timeout: 5))
        app.terminate()
    }

    @MainActor private func room(_ scenario: String, large: Bool) {
        let suffix = large ? "ax5" : "l"
        let app = launch(["-fakeRoom", scenario], large: large)
        XCTAssertTrue(element(app, "room.title").waitForExistence(timeout: 8))
        let pinned = ["room.title", "room.count", "room.game", "room.leave", "room.stake", scenario == "guest" ? "room.ready" : "room.start"]
        capture(app, "room-\(scenario)-\(suffix)")
        assertInside(app, pinned)
        let count = ["host4", "tournament"].contains(scenario) ? 4 : 2
        if !large { assertInside(app, (0..<count).map { "room.seat.\($0)" }) }
        let last = scenario == "tournament" ? "room.seat.3.bot" : scenario == "host4" ? "room.seat.3.removeBot" : "room.seat.1"
        if large {
            reveal(app, element(app, last))
            capture(app, "room-\(scenario)-bottom-\(suffix)")
            assertInside(app, pinned + [last])
            XCTAssertTrue(app.scrollViews.firstMatch.frame.contains(element(app, last).frame), "마지막 좌석이 고정 단추에 가린다")
        }
        if scenario == "host" {
            let more = app.buttons["room.seat.1.more"]
            reveal(app, more)
            assertInside(app, ["room.seat.1.more"])
            more.tap()
            XCTAssertTrue(app.buttons["report.photo"].firstMatch.waitForExistence(timeout: 4))
            capture(app, "room-safety-menu-\(suffix)")
            assertInside(app, ["report.photo", "report.nickname", "report.other", "block.ask"])
        }
        app.terminate()
    }

    @MainActor func test_로비_L() { lobby(large: false) }
    @MainActor func test_로비_AX5() { lobby(large: true) }
    @MainActor func test_대기실_방장_L() { room("host", large: false) }
    @MainActor func test_대기실_방장_AX5() { room("host", large: true) }
    @MainActor func test_대기실_손님_L() { room("guest", large: false) }
    @MainActor func test_대기실_손님_AX5() { room("guest", large: true) }
    @MainActor func test_대기실_네_명_L() { room("host4", large: false) }
    @MainActor func test_대기실_네_명_AX5() { room("host4", large: true) }
    @MainActor func test_대기실_토너먼트_L() { room("tournament", large: false) }
    @MainActor func test_대기실_토너먼트_AX5() { room("tournament", large: true) }

    @MainActor private func match(large: Bool) {
        let suffix = large ? "ax5" : "l"
        let app = launch(["-fakeGroupMatch", "play"], large: large)
        XCTAssertTrue(element(app, "header.turn").waitForExistence(timeout: 10))
        capture(app, "match-header-\(suffix)")
        let turnHeight = element(app, "header.turn").frame.height
        assertInside(app, ["header.menu", "header.turn"] + (0..<4).map { "players.seat.\($0)" })
        app.buttons["header.menu"].tap()
        XCTAssertTrue(element(app, "group.leave.popup").waitForExistence(timeout: 5))
        capture(app, "match-leave-\(suffix)")
        assertInside(app, ["group.leave.popup", "group.leave.confirm", "group.leave.stay"])
        app.buttons["group.leave.stay"].tap()
        if large { reveal(app, app.buttons["action.roll"]) }
        capture(app, "match-controls-\(suffix)")
        assertInside(app, ["action.roll", "header.menu", "header.turn"])
        app.buttons["action.roll"].tap()
        let score = app.buttons["scoreboard.row.aces"]
        XCTAssertTrue(score.waitForExistence(timeout: 10))
        if large { reveal(app, score) }
        assertInside(app, ["scoreboard.row.aces", "header.menu", "header.turn"])
        XCTAssertTrue(score.waitForHittable(timeout: 10))
        score.tap()
        let banner = element(app, "group.turn.banner")
        XCTAssertTrue(banner.waitForExistence(timeout: 3))
        capture(app, "match-turn-\(suffix)")
        assertInside(app, ["group.turn.banner", "header.menu", "header.turn"])
        XCTAssertTrue(banner.waitForNonExistence(timeout: 5))
        // 3인 이상은 머리말 상태 대신 명패 아래 차례 줄이 누구 차례인지 말한다.
        let turnLine = element(app, "group.turn.current")
        if large {
            let scroll = app.scrollViews.firstMatch
            for _ in 0..<8 where !scroll.frame.contains(turnLine.frame) { scroll.swipeDown(velocity: .slow) }
        }
        capture(app, "match-remote-header-\(suffix)")
        assertInside(app, ["header.menu", "header.turn", "group.turn.current"])
        XCTAssertTrue(turnLine.label.hasSuffix("차례"), turnLine.label)
        XCTAssertLessThanOrEqual(element(app, "header.turn").frame.height, turnHeight + 1, "상대 차례에서 턴 글자가 꺾인다")
        XCTAssertFalse(element(app, "header.turn").frame.intersects(turnLine.frame))
        app.terminate()
    }

    @MainActor func test_네_사람_판_L() { match(large: false) }
    @MainActor func test_네_사람_판_AX5() { match(large: true) }

    @MainActor func test_네_사람_빠짐_알림_L과_AX5() {
        for large in [false, true] {
            let app = launch(["-fakeGroupMatch", "drop-away"], large: large)
            let toast = element(app, "group.drop.toast")
            XCTAssertTrue(toast.waitForExistence(timeout: 12))
            capture(app, large ? "match-drop-ax5" : "match-drop-l")
            assertInside(app, ["group.drop.toast", "header.menu", "header.turn"])
            app.terminate()
        }
    }
}
