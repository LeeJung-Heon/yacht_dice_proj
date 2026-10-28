import XCTest

@MainActor
extension XCUIApplication {
    func finishOpening(local: Bool = false) {
        let rock = buttons["opening.hand.rock"]
        XCTAssertTrue(rock.waitForExistence(timeout: 10))
        rock.tap()
        if local {
            let handoff = buttons["handoff.start"]
            XCTAssertTrue(handoff.waitForExistence(timeout: 3)); handoff.tap()
            let scissors = buttons["opening.hand.scissors"]
            XCTAssertTrue(scissors.waitForExistence(timeout: 3)); scissors.tap()
        }
        let first = buttons["opening.first"]
        XCTAssertTrue(first.waitForExistence(timeout: 5)); first.tap()
        XCTAssertTrue(first.waitForNonExistence(timeout: 3))
    }
}

final class OpeningUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func openOmok(local: Bool = false, hand: String = "scissors", large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-instantComputer", "-openingNoTimeout",
                               "-openingComputerHand", hand, "-openingComputerChoice", "first"]
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launch(); app.buttons["hub.omok"].tap()
        if local {
            app.buttons["menu.omok.local"].tap()
            app.buttons["menu.omok.local.start"].tap()
        } else {
            app.buttons["menu.omok.bot"].tap()
            app.buttons["menu.omok.bot.easy"].tap()
        }
        XCTAssertTrue(app.buttons["opening.hand.rock"].waitForExistence(timeout: 8))
        return app
    }
    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }

    @MainActor
    func test_오목_손을_함께_펼치고_고른_선공이_둔다() {
        let app = openOmok()
        XCTAssertFalse(app.descendants(matching: .any)["players.seat.0"].label.contains("현재 차례"))
        capture(app, "omok-picking")
        app.buttons["opening.hand.rock"].tap()
        let result = app.staticTexts["opening.result"]
        XCTAssertTrue(result.exists); XCTAssertEqual(result.label, "이겼다!")
        XCTAssertEqual(app.descendants(matching: .any)["opening.bubble.1"].label, "가위")
        capture(app, "omok-revealed")
        let first = app.buttons["opening.first"]
        XCTAssertTrue(first.waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["흑돌"].exists && app.staticTexts["백돌"].exists)
        capture(app, "omok-choosing")
        first.tap()
        XCTAssertTrue(first.waitForNonExistence(timeout: 3))
        let board = app.descendants(matching: .any)["omok.board"]
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        app.buttons["omok.place"].tap()
        let twoMoves = NSPredicate { _, _ in app.staticTexts["header.status"].label == "2수" }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: twoMoves, object: nil)], timeout: 5), .completed)
    }

    @MainActor
    func test_오목_비기면_다시_내고_컴퓨터가_먼저_둔다() {
        let app = openOmok(hand: "rock")
        app.buttons["opening.hand.rock"].tap()
        let scissors = app.buttons["opening.hand.scissors"]
        XCTAssertTrue(scissors.waitForExistence(timeout: 5)); scissors.tap()
        let played = NSPredicate { _, _ in app.staticTexts["header.status"].label == "1수" }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: played, object: nil)], timeout: 7), .completed)
    }

    @MainActor
    func test_같은_기기의_넘겨주기는_앞사람_손을_숨긴다() {
        let app = openOmok(local: true)
        app.buttons["opening.hand.rock"].tap()
        XCTAssertTrue(app.buttons["handoff.start"].waitForExistence(timeout: 3))
        for label in ["바위", "보", "가위"] {
            XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch.exists)
        }
        app.buttons["handoff.start"].tap()
        app.buttons["opening.hand.scissors"].tap()
        XCTAssertTrue(app.buttons["opening.first"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["나, 먼저 할래?"].exists)
        app.buttons["opening.second"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["players.seat.1"].label.contains("현재 차례"))
    }

    @MainActor
    func test_오목_AX5에서_카드와_명패가_겹치지_않는다() {
        let app = openOmok(large: true)
        for hand in ["rock", "paper", "scissors"] {
            let button = app.buttons["opening.hand.\(hand)"]
            XCTAssertTrue(app.frame.contains(button.frame) && button.isHittable)
            for seat in 0..<2 {
                XCTAssertFalse(button.frame.intersects(app.descendants(matching: .any)["players.seat.\(seat)"].frame))
            }
        }
        capture(app, "omok-ax5-picking")
        app.buttons["opening.hand.rock"].tap()
        XCTAssertTrue(app.buttons["opening.first"].waitForExistence(timeout: 5))
        for id in ["opening.first", "opening.second"] {
            XCTAssertTrue(app.frame.contains(app.buttons[id].frame) && app.buttons[id].isHittable)
        }
        capture(app, "omok-ax5-choosing")
    }
    @MainActor
    func test_네_게임의_컴퓨터_대전도_가위바위보_뒤에_시작한다() {
        for game in ["cuppong", "alkkagi", "archery", "yacht"] {
            let app = XCUIApplication()
            app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-instantComputer", "-openingNoTimeout",
                                   "-openingComputerHand", "scissors", "-archeryReduceMotion"]
            app.launch()
            let tile = app.buttons["hub.\(game)"]
            for _ in 0..<4 where !tile.isHittable { app.swipeUp() }
            tile.tap()
            let prefix = game == "yacht" ? "menu" : "menu.\(game)"
            app.buttons["\(prefix).bot"].tap(); app.buttons["\(prefix).bot.easy"].tap()
            XCTAssertTrue(app.buttons["opening.hand.rock"].waitForExistence(timeout: 10))
            XCTAssertFalse(app.descendants(matching: .any)["players.seat.0"].label.contains("현재 차례"))
            if game == "archery" { XCTAssertFalse(app.staticTexts["archery.hint"].exists) }
            capture(app, "\(game)-picking")
            app.buttons["opening.hand.rock"].tap()
            XCTAssertEqual(app.staticTexts["opening.result"].label, "이겼다!")
            capture(app, "\(game)-revealed")
            XCTAssertTrue(app.buttons["opening.first"].waitForExistence(timeout: 4))
            capture(app, "\(game)-choosing")
            app.buttons["opening.first"].tap()
            XCTAssertTrue(app.buttons["opening.first"].waitForNonExistence(timeout: 3))
            switch game {
            case "yacht":
                app.buttons["action.roll"].tap()
                XCTAssertTrue(app.buttons["scoreboard.row.choice"].waitForHittable(timeout: 15))
                XCTAssertEqual(app.buttons["action.roll"].label, "주사위 굴리기, 2회 남음")
            case "alkkagi":
                app.buttons["alkkagi.placeDone"].tap()
                let placed = NSPredicate { _, _ in app.staticTexts["header.turn"].label == "나 차례" }
                XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: placed, object: nil)], timeout: 8), .completed)
            case "cuppong":
                let table = app.descendants(matching: .any)["cuppong.table"]
                let from = table.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
                from.press(forDuration: 0.05, thenDragTo: table.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
                let moved = NSPredicate { _, _ in app.staticTexts["header.status"].label != "내 컵 10 · 상대 컵 10" || app.staticTexts["header.turn"].label != "나 차례" }
                XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: moved, object: nil)], timeout: 8), .completed)
            default:
                let bow = app.descendants(matching: .any)["archery.bow"]
                XCTAssertTrue(bow.waitForExistence(timeout: 5))
                let from = bow.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                from.press(forDuration: 0.12, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 90)), withVelocity: .slow, thenHoldForDuration: 0.2)
                XCTAssertTrue(app.staticTexts["archery.impact"].waitForExistence(timeout: 4))
            }
            app.terminate()
        }
    }

    @MainActor
    func test_요트_AX5의_카드가_명패와_겹치지_않는다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-instantComputer", "-openingNoTimeout", "-openingComputerHand", "scissors",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch(); app.openYachtMenu()
        // 난이도 단추가 펼쳐지는 동안 누르면 탭이 빗나간다. 사람처럼 단추가 보인 뒤에 누른다.
        app.buttons["menu.bot"].tap()
        XCTAssertTrue(app.buttons["menu.bot.easy"].waitForHittable(timeout: 5)); app.buttons["menu.bot.easy"].tap()
        XCTAssertTrue(app.buttons["opening.hand.rock"].waitForExistence(timeout: 10))
        capture(app, "yacht-ax5-picking")
        for hand in ["rock", "paper", "scissors"] {
            let button = app.buttons["opening.hand.\(hand)"]
            XCTAssertTrue(app.frame.contains(button.frame) && button.isHittable)
            for seat in 0..<2 { XCTAssertFalse(button.frame.intersects(app.buttons["players.seat.\(seat)"].frame)) }
        }
        app.buttons["opening.hand.rock"].tap()
        XCTAssertTrue(app.buttons["opening.first"].waitForExistence(timeout: 5))
        capture(app, "yacht-ax5-choosing")
        for id in ["opening.first", "opening.second"] { XCTAssertTrue(app.frame.contains(app.buttons[id].frame) && app.buttons[id].isHittable) }
    }

}
