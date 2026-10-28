import XCTest

/// P17 지갑. 고정 지갑(`-fakeWallet*`)으로 허브 칩·출석·내역·판돈·결과·보상 화면을 본다.
final class WalletUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: [String], large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-openingNoTimeout", "-openingComputerHand", "scissors"] + extra
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
        app.launch()
        return app
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval = 5) -> Bool {
        let done = expectation(for: NSPredicate(format: "label == %@", label), evaluatedWith: element)
        return XCTWaiter.wait(for: [done], timeout: timeout) == .completed
    }

    private func onScreen(_ app: XCUIApplication, _ element: XCUIElement) -> Bool {
        app.windows.firstMatch.frame.insetBy(dx: -1, dy: -1).contains(element.frame)
    }

    @MainActor
    func test_로그인하면_잔액_칩과_출석_카드가_보이고_받으면_내일_또로_바뀐다() {
        let app = launch(["-fakeAccount", "주사위#0042", "-fakeWallet"])
        let balance = app.buttons["hub.balance"]
        XCTAssertTrue(balance.waitForExistence(timeout: 10))
        XCTAssertEqual(balance.label, "잔액 32만 원")
        let claim = app.buttons["hub.attendance.claim"]
        XCTAssertTrue(claim.exists)
        XCTAssertEqual(claim.label, "받기")
        claim.tap()
        XCTAssertTrue(waitForLabel(balance, "잔액 42만 원"), balance.label)
        XCTAssertTrue(waitForLabel(claim, "내일 또"), claim.label)
        XCTAssertFalse(claim.isEnabled)
        capture(app, "wallet-hub")
    }

    @MainActor
    func test_로그인하지_않으면_지갑이_보이지_않는다() {
        let app = launch(["-fakeSignedOut"])
        XCTAssertTrue(app.buttons["hub.profile"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["hub.balance"].exists)
        XCTAssertFalse(element(app, "hub.attendance").exists)
    }

    @MainActor
    func test_잔액_칩을_누르면_날짜별_내역이_보인다() {
        let app = launch(["-fakeAccount", "주사위#0042", "-fakeWallet"])
        let balance = app.buttons["hub.balance"]
        XCTAssertTrue(balance.waitForExistence(timeout: 10)); balance.tap()
        XCTAssertTrue(element(app, "wallet.screen").waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "wallet.available").label.contains("32만 원"), element(app, "wallet.available").label)
        XCTAssertTrue(element(app, "wallet.held").label.contains("0원"))
        let newest = element(app, "wallet.entry.8")
        XCTAssertTrue(newest.waitForExistence(timeout: 5))
        XCTAssertTrue(newest.label.contains("요트 다이스 승리"), newest.label)
        XCTAssertTrue(newest.label.contains("+10만 원 받음"), newest.label)
        XCTAssertTrue(element(app, "wallet.entry.5").label.contains("오목 컴퓨터(어려움) 승리"), element(app, "wallet.entry.5").label)
        XCTAssertTrue(element(app, "wallet.day.0").label.contains("오늘"))
        capture(app, "wallet-screen")
        // 프로필에서도 지갑으로 간다.
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["hub.profile"].tap()
        let link = app.buttons["profile.wallet"]
        XCTAssertTrue(link.waitForExistence(timeout: 5)); link.tap()
        XCTAssertTrue(element(app, "wallet.screen").waitForExistence(timeout: 5))
    }

    @MainActor
    func test_가장_큰_글자에서_출석_카드와_내역이_화면_안에_있다() {
        let app = launch(["-fakeAccount", "주사위#0042", "-fakeWallet"], large: true)
        let claim = app.buttons["hub.attendance.claim"]
        XCTAssertTrue(claim.waitForExistence(timeout: 10))
        XCTAssertTrue(onScreen(app, claim), "\(claim.frame)")
        XCTAssertTrue(onScreen(app, app.buttons["hub.balance"]))
        capture(app, "wallet-hub-ax5")
        app.buttons["hub.balance"].tap()
        let newest = element(app, "wallet.entry.8")
        XCTAssertTrue(newest.waitForExistence(timeout: 5))
        XCTAssertTrue(onScreen(app, newest), "\(newest.frame)")
        capture(app, "wallet-screen-ax5")
    }
}
