import XCTest

/// 고정 대기실(-fakeRoom tournament: 나 0·상대 1·컴퓨터 2)에서 시작해 고정 토너먼트 흐름(-fakeTournamentFlow)을 끝까지 탄다.
final class TournamentFlowUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func launch(_ flow: String? = nil, reduced: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeAccount", "나#0001", "-fakeWallet",
                               "-fakeRoom", "tournament", "-instantComputer", "-archeryReduceMotion",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        if reduced { app.launchArguments += ["-tournamentReduceMotion"] }
        if let flow { app.launchArguments += ["-fakeTournamentFlow", flow] }
        app.launch()
        return app
    }

    @MainActor private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// 빈 좌석 3을 컴퓨터(보통)로 채우고 방장이 시작한다.
    @MainActor private func start(_ app: XCUIApplication) {
        let bot = app.buttons["room.seat.3.bot"]
        XCTAssertTrue(bot.waitForExistence(timeout: 8))
        bot.tap()
        let normal = app.buttons["room.bot.normal"]
        XCTAssertTrue(normal.waitForExistence(timeout: 5))
        normal.tap()
        let start = app.buttons["room.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        let enabled = expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: start)
        wait(for: [enabled], timeout: 5)
        start.tap()
    }

    /// 동작 줄이기면 추첨이 2초 안에 끝나 칸을 보기 전에 판이 열리므로, 이 시험만 추첨 연출을 끝까지 보인다.
    @MainActor func test_방장이_시작하면_추첨_뒤_준결승_판이_머리띠와_함께_열린다() {
        let app = launch(reduced: false)
        start(app)
        XCTAssertTrue(element(app, "tournament.screen").waitForExistence(timeout: 8))
        XCTAssertTrue(element(app, "tournament.slot.0").waitForExistence(timeout: 5))
        let band = element(app, "tournament.band")
        XCTAssertTrue(band.waitForExistence(timeout: 25))
        XCTAssertEqual(band.label, "준결승 B")
        XCTAssertFalse(element(app, "spectator.banner").exists)
    }

    @MainActor func test_준결승에서_지면_결승_보기로_관전한다() {
        let app = launch("eliminated")
        start(app)
        XCTAssertTrue(element(app, "tournament.eliminated").waitForExistence(timeout: 15))
        app.buttons["tournament.watch"].tap()
        XCTAssertTrue(element(app, "spectator.banner").waitForExistence(timeout: 15))
        XCTAssertTrue(element(app, "spectator.react").exists)
        XCTAssertEqual(element(app, "tournament.band").label, "결승, 상금 20만 원")
        let leave = app.buttons["tournament.match.leave"]
        XCTAssertTrue(leave.isHittable)
        leave.tap()
        XCTAssertTrue(element(app, "room.screen").waitForExistence(timeout: 8))
    }

    @MainActor func test_우승하면_상금을_보고_대기실로_돌아온다() {
        let app = launch("champion")
        start(app)
        let champion = element(app, "tournament.champion")
        XCTAssertTrue(champion.waitForExistence(timeout: 15))
        XCTAssertEqual(champion.value as? String, "우승했다")
        XCTAssertEqual(element(app, "tournament.pot").label, "20만 원")
        app.buttons["tournament.continue"].tap()
        XCTAssertTrue(element(app, "room.screen").waitForExistence(timeout: 8))
    }
}
