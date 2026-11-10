import XCTest

/// 서버 대역(`-fakeMatgoOnline`: Swift 엔진이 서버를 흉내 내고 상대 좌석을 둔다)으로 온라인 맞고 판을 둔다.
final class MatgoOnlineUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeMatgoOnline"]
        app.launch()
        return app
    }

    private func hand(_ app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'matgo.hand.'"))
    }

    /// 손패 장수가 `count`가 될 때까지 기다린다. 바닥 고르기 같은 물음이 뜨면 첫 단추로 답한다.
    @MainActor
    private func waitForHand(_ app: XCUIApplication, count: Int, timeout: TimeInterval = 20) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if hand(app).count == count { return true }
            let choice = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'matgo.choice.'")).firstMatch
            if choice.exists && choice.isHittable { choice.tap() }
            usleep(300_000)
        }
        return hand(app).count == count
    }

    @MainActor
    func test_한_장을_내면_서버가_판정하고_상대가_둔_뒤_내_차례가_돌아온다() {
        let app = launch()
        XCTAssertTrue(waitForHand(app, count: 10), "처음 손패 10장")
        XCTAssertTrue(app.descendants(matching: .any)["clock.turn.0"].waitForExistence(timeout: 5), "내 차례 시계")
        let opponent = app.descendants(matching: .any)["matgo.opponent.hand"]
        XCTAssertTrue(opponent.label.contains("10장"), opponent.label)
        let card = hand(app).element(boundBy: 0)
        card.tap(); card.tap()
        XCTAssertTrue(waitForHand(app, count: 9), "한 장 낸 뒤 손패 9장")
        let replied = NSPredicate(format: "label CONTAINS '9장'")
        expectation(for: replied, evaluatedWith: opponent)
        waitForExpectations(timeout: 10)
    }

    @MainActor
    func test_나가기_창은_잃을_돈을_보이고_나가면_판을_닫는다() {
        let app = launch()
        XCTAssertTrue(waitForHand(app, count: 10))
        app.buttons["matgo.back"].tap()
        let confirm = app.buttons["matgo.leave.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        let money = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '7,000'")).firstMatch
        XCTAssertTrue(money.exists, "나가면 잃을 돈 7,000원")
        confirm.tap()
        XCTAssertTrue(app.buttons["menu.back"].waitForExistence(timeout: 5), "판을 닫고 맞고 메뉴로 돌아간다")
    }
    @MainActor func test_사람_명패에_보유금이_있다() {
        let app = launch()
        let seat = app.descendants(matching: .any).matching(identifier: "matgo.opponent").firstMatch
        XCTAssertTrue(seat.waitForExistence(timeout: 10))
        XCTAssertTrue((seat.label + " " + (seat.value as? String ?? "")).contains("보유금 30만 원"), seat.debugDescription)
    }

    @MainActor func test_머리에_지금_판돈이_있다() {
        let app = launch()
        let stake = app.descendants(matching: .any).matching(identifier: "match.stake").firstMatch
        XCTAssertTrue(stake.waitForExistence(timeout: 10))
        XCTAssertTrue(stake.label.contains("점당 1,000원"), stake.label)
    }

}
