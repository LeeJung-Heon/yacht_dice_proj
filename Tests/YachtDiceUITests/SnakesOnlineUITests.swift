import XCTest

/// 서버를 흉내 내는 4인 온라인 뱀주사위(`-fakeSnakesOnline`: 나·컴퓨터 1·하늘·컴퓨터 2, 정글짐, 내가 선, 판돈 1만 원).
final class SnakesOnlineUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeSnakesOnline", "-snakesReduceMotion"]
        app.launch()
        return app
    }

    private func item(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor private func wait(_ element: XCUIElement, enabled: Bool, timeout: TimeInterval = 30) -> Bool {
        let done = expectation(for: NSPredicate(format: "exists == true AND isEnabled == %@", NSNumber(value: enabled)), evaluatedWith: element)
        return XCTWaiter().wait(for: [done], timeout: timeout) == .completed
    }

    @MainActor private func moved(_ app: XCUIApplication, seat: Int, timeout: TimeInterval = 30) -> Bool {
        let done = expectation(for: NSPredicate(format: "exists == true AND label != '1칸'"), evaluatedWith: item(app, "snakes.seat.\(seat).cell"))
        return XCTWaiter().wait(for: [done], timeout: timeout) == .completed
    }

    @MainActor func test_온라인_판에서_굴리면_서버가_컴퓨터와_상대를_이어_굴리고_다시_내_차례가_온다() {
        let app = launch()
        XCTAssertTrue(item(app, "snakes.table").waitForExistence(timeout: 10))
        for seat in 0..<4 { XCTAssertTrue(item(app, "snakes.seat.\(seat)").exists) }
        XCTAssertTrue(item(app, "snakes.intro").waitForExistence(timeout: 5))
        app.buttons["snakes.intro.start"].tap()
        XCTAssertTrue(wait(app.buttons["snakes.roll"], enabled: true))
        XCTAssertTrue(item(app, "clock.turn.0").waitForExistence(timeout: 5))
        app.buttons["snakes.roll"].tap()
        // 서버 대역이 컴퓨터 1·하늘·컴퓨터 2를 이어 굴리고 다시 내 차례가 온다.
        for seat in 0..<4 { XCTAssertTrue(moved(app, seat: seat), "\(seat)") }
        XCTAssertTrue(wait(app.buttons["snakes.roll"], enabled: true))
        XCTAssertTrue(item(app, "clock.turn.0").exists)
    }

    @MainActor func test_온라인_판을_나가면_잃을_판돈을_보고_판_화면에_남는다() {
        let app = launch()
        XCTAssertTrue(item(app, "snakes.intro").waitForExistence(timeout: 10))
        app.buttons["snakes.intro.start"].tap()
        XCTAssertTrue(wait(app.buttons["snakes.roll"], enabled: true))
        app.buttons["snakes.leave"].tap()
        XCTAssertTrue(item(app, "snakes.leave.stake").waitForExistence(timeout: 5))
        XCTAssertTrue(item(app, "snakes.leave.stake").label.contains("10,000원"))
        app.buttons["snakes.leave.confirm"].firstMatch.tap()
        // 나가도 판 화면에 남아 정산(결과)을 기다리고, 내 굴리기는 꺼진다.
        XCTAssertTrue(wait(app.buttons["snakes.roll"], enabled: false, timeout: 10))
        XCTAssertTrue(item(app, "snakes.table").exists)
    }
    @MainActor func test_사람_명패에_보유금이_있다() {
        let app = launch()
        XCTAssertTrue(app.buttons["snakes.intro.start"].waitForExistence(timeout: 10))
        app.buttons["snakes.intro.start"].tap()
        let seat = app.descendants(matching: .any).matching(identifier: "snakes.seat.2").firstMatch
        XCTAssertTrue(seat.waitForExistence(timeout: 10))
        XCTAssertTrue((seat.label + " " + (seat.value as? String ?? "")).contains("보유금 8만 5천 원"), seat.debugDescription)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "seat.money.1").firstMatch.exists)
    }

    @MainActor func test_머리에_지금_판돈이_있다() {
        let app = launch()
        XCTAssertTrue(app.buttons["snakes.intro.start"].waitForExistence(timeout: 10))
        app.buttons["snakes.intro.start"].tap()
        let stake = app.descendants(matching: .any).matching(identifier: "match.stake").firstMatch
        XCTAssertTrue(stake.waitForExistence(timeout: 10))
        XCTAssertTrue(stake.label.contains("판돈 1만 원"), stake.label)
    }

}
