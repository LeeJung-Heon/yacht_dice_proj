import XCTest

/// 미션 상태와 실제 이동·닫힘·판 결과의 유지 여부를 확인한다.
final class MissionsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func launch(_ extra: [String], large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-openingNoTimeout",
                               "-UIPreferredContentSizeCategoryName", large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"] + extra
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func capture(_ app: XCUIApplication, _ name: String, large: Bool) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "missions-\(name)-\(large ? "AX5" : "L")"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// 내비게이션 막대 뒤의 요소를 보이는 것으로 세지 않는다.
    @MainActor private func reveal(_ target: XCUIElement, in app: XCUIApplication) {
        let scroll = app.scrollViews.firstMatch
        XCTAssertTrue(scroll.exists)
        for _ in 0..<60 {
            let window = app.windows.firstMatch.frame
            let navigation = app.navigationBars.firstMatch
            let top = navigation.exists ? navigation.frame.maxY + 8 : window.minY + 8
            let visible = CGRect(x: window.minX, y: top, width: window.width, height: window.maxY - top - 36)
                .intersection(scroll.frame)
            if target.exists && target.isHittable && visible.contains(target.frame) { return }
            let down = target.exists && target.frame.minY < visible.minY
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.35 : 0.7))
            let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.65 : 0.4))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.05)
        }
        XCTFail("미션 요소를 화면 안으로 옮기지 못했다: \(target.identifier), \(target.frame)")
    }

    @MainActor func test_허브는_오늘_받은_수와_남은_돈을_보인다() {
        let app = launch(["-fakeWallet", "-fakeMissions"])
        let card = app.buttons["hub.missions"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertEqual(card.label, "오늘의 미션, 27개 중 5개 받음")
        XCTAssertTrue((card.value as? String ?? "").contains("5/27"))
        XCTAssertTrue((card.value as? String ?? "").contains("63만 5천 원"))
        let attendance = element(app, "hub.attendance")
        let attendanceHeight = max(attendance.frame.height, app.buttons["hub.attendance.claim"].frame.height) + 28
        XCTAssertLessThanOrEqual(card.frame.height, attendanceHeight + 1)
    }

    @MainActor func test_목록은_27개_상태와_보상을_보이고_게임_메뉴로_간다() {
        let app = launch(["-fakeWallet", "-fakeMissions"])
        let card = app.buttons["hub.missions"]
        XCTAssertTrue(card.waitForExistence(timeout: 10)); card.tap()
        XCTAssertTrue(element(app, "missions.screen").waitForExistence(timeout: 5))
        let games = ["yacht", "omok", "cuppong", "alkkagi", "archery", "matgo", "seotda", "snakes", "apple"]
        var seen = Set<String>()
        for game in games {
            for (tier, money) in [("easy", "5,000원"), ("medium", "2만 원"), ("hard", "5만 원")] {
                let id = "mission.\(game).\(tier)"
                let row = element(app, id)
                reveal(row, in: app)
                XCTAssertTrue(row.label.contains(money), row.label)
                seen.insert(id)
                if id == "mission.yacht.easy" { XCTAssertEqual(row.value as? String, "받음") }
                if id == "mission.yacht.hard" { XCTAssertEqual(row.value as? String, "받지 않음") }
            }
        }
        XCTAssertEqual(seen.count, 27)
        let header = app.buttons["missions.game.apple"]
        reveal(header, in: app); header.tap()
        XCTAssertTrue(app.buttons["menu.apple.bot"].waitForExistence(timeout: 5))
    }

    @MainActor func test_로그인_전에도_목록을_보고_로그인으로_간다() {
        let app = launch(["-fakeMissionsSignedOut"])
        XCTAssertTrue(app.buttons["hub.yacht"].waitForExistence(timeout: 10))
        app.buttons["hub.yacht"].tap()
        let all = app.buttons["menu.missions"]
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        reveal(all, in: app); all.tap()
        let login = app.buttons["missions.login"]
        XCTAssertTrue(login.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["로그인하면 보상을 받는다"].exists)
        login.tap()
        XCTAssertTrue(app.buttons["login.apple"].waitForExistence(timeout: 5))
    }

    @MainActor func test_여덟_게임_메뉴에_세_단계가_있다() {
        for game in ["yacht", "omok", "cuppong", "alkkagi", "archery", "matgo", "seotda", "snakes"] {
            let app = launch(["-fakeWallet", "-fakeMissions"])
            let tile = app.buttons["hub.\(game)"]
            XCTAssertTrue(app.buttons["hub.yacht"].waitForExistence(timeout: 10))
            reveal(tile, in: app); tile.tap()
            let header = app.buttons["menu.missions"]
            XCTAssertTrue(header.waitForExistence(timeout: 5))
            reveal(header, in: app)
            for tier in ["easy", "medium", "hard"] {
                let row = element(app, "mission.\(game).\(tier)")
                reveal(row, in: app)
                XCTAssertTrue(row.isHittable)
            }
            app.terminate()
        }
    }

    @MainActor func test_달성은_자동으로_닫히고_눌러서도_닫힌다() {
        for manual in [false, true] {
            let app = launch(["-fakeWallet", "-fakeMissionAward", "yacht.medium"])
            let award = element(app, "mission.award")
            XCTAssertTrue(award.exists || award.waitForExistence(timeout: 8))
            XCTAssertTrue(element(app, "mission.award.yacht.medium").exists)
            XCTAssertTrue(award.label.contains("요트 만들기"))
            XCTAssertTrue(award.label.contains("2만 원"))
            if manual { award.tap() }
            XCTAssertTrue(award.waitForNonExistence(timeout: manual ? 2 : 6))
            app.terminate()
        }
    }

    @MainActor func test_연속_달성은_차례로_뜨고_닫힌_뒤에도_결과에_남는다() {
        let app = launch(["-fakeWallet", "-fakeOmokNearWin"])
        let board = element(app, "omok.board")
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        let cell = board.frame.width / 19
        board.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: cell * 4.5, dy: cell * 0.5)).tap()
        app.buttons["omok.place"].tap()
        let award = element(app, "mission.award")
        XCTAssertTrue(award.exists || award.waitForExistence(timeout: 8))
        XCTAssertTrue(award.label.contains("오목 이기기"))
        award.tap()
        let next = expectation(for: NSPredicate(format: "label CONTAINS %@", "보통 컴퓨터 꺾기"), evaluatedWith: award)
        XCTAssertEqual(XCTWaiter.wait(for: [next], timeout: 4), .completed)
        XCTAssertTrue(award.waitForNonExistence(timeout: 6))
        for id in ["omok.easy", "omok.medium"] {
            let result = element(app, "result.mission.\(id)")
            XCTAssertTrue(result.exists)
            XCTAssertTrue(result.label.contains("미션 달성"))
        }
    }

    @MainActor func test_지갑_요약은_오늘_받은_돈과_목록_이동을_제공한다() {
        let app = launch(["-fakeWallet", "-fakeMissions"])
        let balance = app.buttons["hub.balance"]
        XCTAssertTrue(balance.waitForExistence(timeout: 10)); balance.tap()
        let missions = app.buttons["wallet.missions"]
        XCTAssertTrue(missions.waitForExistence(timeout: 5))
        XCTAssertTrue(missions.label.contains("4만 원"))
        XCTAssertTrue(missions.label.contains("5/27")); missions.tap()
        XCTAssertTrue(element(app, "missions.screen").waitForExistence(timeout: 5))
    }

    @MainActor func test_큰_글자와_작은_기기에서_목록과_메뉴를_읽는다() {
        for large in [false, true] {
            let app = launch(["-fakeWallet", "-fakeMissions"], large: large)
            let hub = app.buttons["hub.missions"]
            XCTAssertTrue(hub.waitForExistence(timeout: 10))
            reveal(hub, in: app)
            XCTAssertTrue(app.windows.firstMatch.frame.contains(hub.frame))
            capture(app, "hub", large: large)
            hub.tap()
            XCTAssertTrue(element(app, "missions.screen").waitForExistence(timeout: 5))
            capture(app, "list-top", large: large)
            let first = element(app, "mission.yacht.easy")
            reveal(first, in: app)
            XCTAssertTrue(app.windows.firstMatch.frame.contains(first.frame))
            let last = element(app, "mission.snakes.hard")
            for _ in 0..<35 {
                if last.exists && last.isHittable { break }
                app.swipeUp(velocity: .fast)
            }
            reveal(last, in: app)
            XCTAssertTrue(app.windows.firstMatch.frame.contains(last.frame))
            capture(app, "list-bottom", large: large)
            let header = app.buttons["missions.game.snakes"]
            reveal(header, in: app); header.tap()
            let missions = app.buttons["menu.missions"]
            reveal(missions, in: app)
            capture(app, "menu", large: large)
            for tier in ["easy", "medium", "hard"] {
                let row = element(app, "mission.snakes.\(tier)")
                reveal(row, in: app)
                XCTAssertTrue(app.windows.firstMatch.frame.contains(row.frame))
                if large { capture(app, "menu-\(tier)", large: large) }
            }
            app.terminate()

            let signedOut = launch(["-fakeMissionsSignedOut"], large: large)
            let yacht = signedOut.buttons["hub.yacht"]
            XCTAssertTrue(yacht.waitForExistence(timeout: 10))
            reveal(yacht, in: signedOut); yacht.tap()
            let link = signedOut.buttons["menu.missions"]
            reveal(link, in: signedOut); link.tap()
            let login = signedOut.buttons["missions.login"]
            XCTAssertTrue(login.waitForExistence(timeout: 5))
            reveal(login, in: signedOut)
            capture(signedOut, "signed-out", large: large)
            XCTAssertTrue(signedOut.windows.firstMatch.frame.contains(login.frame))
            signedOut.terminate()
        }
    }

    @MainActor func test_큰_글자에서도_달성_조각이_화면_안에_있다() {
        for large in [false, true] {
            let app = launch(["-fakeWallet", "-fakeMissionAward", "yacht.medium"], large: large)
            let award = element(app, "mission.award")
            XCTAssertTrue(award.exists || award.waitForExistence(timeout: 8))
            capture(app, "award", large: large)
            XCTAssertTrue(app.windows.firstMatch.frame.contains(award.frame))
            app.terminate()
        }
    }

}
