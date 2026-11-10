import XCTest

/// 서버를 흉내 내는 4인 온라인 섯다(`-fakeSeotdaOnline`: 나·컴퓨터 1·하늘·컴퓨터 2, 내가 선).
final class SeotdaOnlineUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeSeotdaOnline", "-seotdaReduceMotion"]
        app.launch()
        return app
    }

    private func item(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor private func waitEnabled(_ element: XCUIElement, timeout: TimeInterval = 30) -> Bool {
        let done = expectation(for: NSPredicate(format: "exists == true AND isEnabled == true"), evaluatedWith: element)
        return XCTWaiter().wait(for: [done], timeout: timeout) == .completed
    }

    @MainActor func test_온라인_판에서_내_수를_두면_서버가_컴퓨터와_상대를_이어_두고_다시_내_차례가_온다() {
        let app = launch()
        XCTAssertTrue(item(app, "seotda.table").waitForExistence(timeout: 10))
        for seat in 0..<4 { XCTAssertTrue(item(app, "seotda.seat.\(seat)").exists) }
        XCTAssertTrue(waitEnabled(app.buttons["seotda.button.die"]))
        XCTAssertTrue(item(app, "clock.turn.0").waitForExistence(timeout: 5))
        XCTAssertTrue(item(app, "seotda.seat.2.present").exists)
        XCTAssertFalse(item(app, "seotda.seat.1.present").exists)
        let check = app.buttons["seotda.button.check"]
        let call = app.buttons["seotda.button.call"]
        (check.isEnabled ? check : call).tap()
        // 컴퓨터 1 → 하늘 → 컴퓨터 2가 이어 두고 다시 내 차례(또는 둘째 바퀴)가 온다.
        XCTAssertTrue(waitEnabled(app.buttons["seotda.button.die"]))
        XCTAssertTrue(item(app, "seotda.pot").exists)
    }

    @MainActor func test_온라인_판을_나가면_돌려받을_판_칩을_보고_나간다() {
        let app = launch()
        XCTAssertTrue(waitEnabled(app.buttons["seotda.button.die"]))
        app.buttons["seotda.leave"].tap()
        XCTAssertTrue(item(app, "seotda.leave.returned").waitForExistence(timeout: 5))
        let confirm = app.buttons["seotda.leave.confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        // 스스로 나가도 판 화면에 남아 정산(결과 카드)을 기다리고, 내 단추는 꺼진다.
        let disabled = expectation(for: NSPredicate(format: "isEnabled == false"), evaluatedWith: app.buttons["seotda.button.die"])
        XCTAssertEqual(XCTWaiter().wait(for: [disabled], timeout: 10), .completed)
        XCTAssertTrue(item(app, "seotda.table").exists)
    }
    @MainActor func test_사람_명패에_보유금이_있다() {
        let app = launch()
        let seat = app.descendants(matching: .any).matching(identifier: "seotda.seat.2").firstMatch
        XCTAssertTrue(seat.waitForExistence(timeout: 10))
        XCTAssertTrue((seat.label + " " + (seat.value as? String ?? "")).contains("보유금 8만 5천 원"), seat.debugDescription)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "seat.money.1").firstMatch.exists)
    }

    @MainActor func test_머리에_지금_판돈이_있다() {
        let app = launch()
        let stake = app.descendants(matching: .any).matching(identifier: "match.stake").firstMatch
        XCTAssertTrue(stake.waitForExistence(timeout: 10))
        XCTAssertTrue(stake.label.contains("최대 50만 원"), stake.label)
    }

}
