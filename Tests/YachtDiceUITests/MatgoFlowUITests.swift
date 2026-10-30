import XCTest

/// 고정 장면이 아니라 실제 컴퓨터 판(엔진·봇·저장)을 지나는 맞고 시험.
final class MatgoFlowUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch(reset: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-noPush", "-noGameCenter", "-instantComputer", "-openingNoTimeout", "-openingComputerHand", "scissors"]
        if reset { app.launchArguments.insert("-resetMatch", at: 0) }
        app.launch()
        return app
    }

    @MainActor
    private func openMenu(_ app: XCUIApplication) {
        let tile = app.buttons["hub.matgo"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        for _ in 0..<4 where !tile.isHittable { app.swipeUp() }
        tile.tap()
    }

    private func hand(_ app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'matgo.hand.'"))
    }

    /// 손패 장수가 `count`가 될 때까지 기다린다(컴퓨터 수와 움직임이 끝나야 한다).
    @MainActor
    private func waitForHand(_ app: XCUIApplication, count: Int, timeout: TimeInterval = 20) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if hand(app).count == count { return true }
            // 총통·국진·바닥 고르기 같은 물음이 뜨면 첫 단추로 답한다.
            let choice = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'matgo.choice.'")).firstMatch
            if choice.exists && choice.isHittable { choice.tap() }
            usleep(300_000)
        }
        return hand(app).count == count
    }

    @MainActor
    func test_컴퓨터_판을_두다_나가도_메뉴와_다시_켠_앱에서_이어_한다() {
        let app = launch(reset: true)
        openMenu(app)
        app.buttons["menu.matgo.bot.easy"].tap()
        app.finishOpening()
        XCTAssertTrue(waitForHand(app, count: 10), "처음 손패 10장")

        // 한 장을 두 번 눌러 낸다. 흔들기·폭탄 물음이 뜨면 첫 단추로 답한다.
        let card = hand(app).element(boundBy: 0)
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap(); card.tap()
        XCTAssertTrue(waitForHand(app, count: 9), "한 장 낸 뒤 손패 9장")

        // 나가기: 컴퓨터 대전은 지는 것이 아니라 이어 할 수 있다고 알린다.
        app.buttons["matgo.back"].tap()
        let warning = app.descendants(matching: .any)["matgo.leave.warning"]
        XCTAssertTrue(warning.waitForExistence(timeout: 3))
        XCTAssertFalse(warning.label.contains("진다"), warning.label)
        app.buttons["matgo.leave.confirm"].tap()
        let resume = app.buttons["menu.resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5), "맞고 메뉴에 이어하기가 보인다")
        resume.tap()
        XCTAssertTrue(waitForHand(app, count: 9), "메뉴에서 이어 하면 손패 9장")

        // 앱을 다시 켜도 같은 판을 이어 한다.
        app.terminate()
        let again = launch(reset: false)
        openMenu(again)
        let resumeAgain = again.buttons["menu.resume"]
        XCTAssertTrue(resumeAgain.waitForExistence(timeout: 5))
        resumeAgain.tap()
        XCTAssertTrue(waitForHand(again, count: 9), "다시 켠 앱에서 손패 9장")
    }
}
