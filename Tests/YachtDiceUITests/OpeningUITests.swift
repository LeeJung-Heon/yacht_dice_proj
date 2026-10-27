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
}
