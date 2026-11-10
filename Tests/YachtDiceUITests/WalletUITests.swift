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

    @MainActor func test_미션_내역에서_게임과_단계를_읽는다() {
        for large in [false, true] {
            let app = launch(["-walletEntryFixture"], large: large)
            for (id, subtitle) in [(1, "요트 다이스 · 쉬움"), (2, "오목 · 보통"), (3, "맞고 · 어려움")] {
                let row = element(app, "wallet.entry.\(id)")
                XCTAssertTrue(row.waitForExistence(timeout: 5))
                revealEntry(app, row)
                XCTAssertTrue(row.label.contains("미션 보상") && row.label.contains(subtitle), row.label)
                XCTAssertTrue(onScreen(app, row))
            }
            capture(app, "p22-wallet-missions" + (large ? "-ax5" : "-l"))
            app.terminate()
        }
    }

    @MainActor private func revealEntry(_ app: XCUIApplication, _ row: XCUIElement) {
        let scroll = app.scrollViews.firstMatch
        let visible = scroll.frame.intersection(app.windows.firstMatch.frame).insetBy(dx: 0, dy: 8)
        for _ in 0..<12 {
            if row.exists && visible.contains(row.frame) { return }
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -180)),
                        withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTFail("내역 줄을 화면 안으로 옮기지 못했다: \(row.identifier)")
    }

    @MainActor
    func test_다인_내역은_상대_수와_이김_짐_금액을_읽는다() {
        for large in [false, true] {
            let app = launch(["-fakeAccount", "주사위#0042", "-fakeWallet"], large: large)
            XCTAssertTrue(app.buttons["hub.balance"].waitForExistence(timeout: 10))
            app.buttons["hub.balance"].tap()
            let labels = [
                (11, "2명과의 판 · 짐, −2만 원 잃음, 잔액 32만 원"),
                (10, "3명과의 판 · 짐, −1만 원 잃음, 잔액 34만 원"),
                (9, "3명과의 판 · 이김, +3만 원 받음, 잔액 35만 원"),
            ]
            for (id, label) in labels {
                let row = element(app, "wallet.entry.\(id)")
                XCTAssertTrue(row.waitForExistence(timeout: 5))
                revealEntry(app, row)
                XCTAssertEqual(row.label, label)
                XCTAssertTrue(onScreen(app, row), "\(row.frame)")
            }
            capture(app, "wallet-group-rows" + (large ? "-ax5" : ""))
            app.terminate()
        }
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
        revealEntry(app, newest)
        XCTAssertTrue(newest.label.contains("요트 다이스 승리"), newest.label)
        XCTAssertTrue(newest.label.contains("+10만 원 받음"), newest.label)
        let reward = element(app, "wallet.entry.5")
        revealEntry(app, reward)
        XCTAssertTrue(reward.label.contains("오목 컴퓨터(어려움) 승리"), reward.label)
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
        revealEntry(app, newest)
        XCTAssertTrue(onScreen(app, newest), "\(newest.frame)")
        capture(app, "wallet-screen-ax5")
    }


    // MARK: - 판돈 고르기와 참가 확인

    @MainActor private func openOnlineMenu(large: Bool = false) -> XCUIApplication {
        let app = launch(["-fakeOnlineMenu", "legacy", "-fakeWallet"], large: large)
        if !app.buttons["menu.online"].waitForExistence(timeout: 8) { app.openYachtMenu() }
        XCTAssertTrue(app.buttons["menu.online"].waitForExistence(timeout: 8)); app.buttons["menu.online"].tap()
        app.enterCodeMenu()
        XCTAssertTrue(app.buttons["online.create"].waitForExistence(timeout: 8))
        return app
    }

    @MainActor private func enter(_ app: XCUIApplication, code: String) {
        let field = app.textFields["online.code"]
        field.tap(); field.typeText(code)
        app.buttons["online.join"].tap()
    }

    @MainActor
    func test_잔액보다_큰_판돈은_막히고_고른_판돈으로_방을_만든다() {
        let app = openOnlineMenu()
        let big = app.buttons["online.stake.500000"]
        XCTAssertTrue(big.waitForExistence(timeout: 5))
        XCTAssertFalse(big.isEnabled)
        XCTAssertTrue(big.label.contains("잔액 부족"), big.label)
        let create = app.buttons["online.create"]
        XCTAssertTrue(waitForLabel(create, "10만 원으로 방 만들기"), create.label)
        app.buttons["online.stake.50000"].tap()
        XCTAssertTrue(waitForLabel(create, "5만 원으로 방 만들기"), create.label)
        XCTAssertTrue(app.buttons["online.stake.50000"].isSelected)
        capture(app, "wallet-stake")
    }

    @MainActor
    func test_코드를_넣으면_참가_확인_카드가_판돈을_보이고_돌아가기로_취소한다() {
        let app = openOnlineMenu()
        enter(app, code: "123456")
        let card = element(app, "online.joinConfirm")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(card.label.contains("주사위#0042"), card.label)
        XCTAssertTrue(card.label.contains("판돈 10만 원"), card.label)
        XCTAssertTrue(card.label.contains("이기면 +10만 원, 지면 −10만 원"), card.label)
        XCTAssertTrue(app.buttons["online.joinConfirm.accept"].isEnabled)
        capture(app, "wallet-join")
        app.buttons["online.joinConfirm.cancel"].tap()
        XCTAssertFalse(card.waitForExistence(timeout: 1))
        XCTAssertTrue(app.textFields["online.code"].exists)
    }

    @MainActor
    func test_잔액이_모자라면_참가하기가_막힌다() {
        let app = openOnlineMenu()
        enter(app, code: "222222")
        XCTAssertTrue(element(app, "online.joinConfirm").waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["online.joinConfirm.accept"].isEnabled)
        app.buttons["online.joinConfirm.cancel"].tap()
        enter(app, code: "111111")
        XCTAssertTrue(element(app, "online.joinConfirm").waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "online.joinConfirm").label.contains("판돈 없음"))
        XCTAssertTrue(app.buttons["online.joinConfirm.accept"].isEnabled)
    }

    @MainActor
    func test_가장_큰_글자에서_판돈_칩이_한_줄씩_쌓인다() {
        let app = openOnlineMenu(large: true)
        let small = app.buttons["online.stake.10000"], next = app.buttons["online.stake.50000"]
        XCTAssertTrue(small.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(next.frame.minY, small.frame.maxY - 1, "판돈 칩이 한 줄씩 쌓이지 않았다")
        XCTAssertEqual(next.frame.minX, small.frame.minX, accuracy: 1)
        XCTAssertTrue(onScreen(app, small))
        capture(app, "wallet-stake-ax5")
        // 참가 확인 카드도 큰 글자에서 단추까지 화면 안에 있다.
        enter(app, code: "123456")
        let accept = app.buttons["online.joinConfirm.accept"]
        XCTAssertTrue(accept.waitForExistence(timeout: 5))
        if !onScreen(app, accept) { app.swipeUp() }
        XCTAssertTrue(onScreen(app, accept), "\(accept.frame)")
        capture(app, "wallet-join-ax5")
    }


    // MARK: - 사람 대전 결과

    @MainActor
    func test_판돈_판이_끝나면_결과_카드에_증감과_잔액_변화가_보인다() {
        let cases: [(String, [String])] = [("loss", ["−10만 원", "잔액 32만 원 → 22만 원"]), ("win", ["+10만 원", "잔액 32만 원 → 42만 원"]),
                                          ("pending", ["결과 확인 중"]), ("refunded", ["판돈을 돌려받았다"])]
        for (money, texts) in cases {
            let app = launch(["-fakeOnlineClock", "omok", "-fakeClockScenario", "timeout", "-fakeMatchMoney", money])
            let line = element(app, "result.money")
            XCTAssertTrue(line.waitForExistence(timeout: 20), money)
            for text in texts { XCTAssertTrue(line.label.contains(text), "\(money): \(line.label)") }
            if money == "loss" { capture(app, "wallet-result") }
            app.terminate()
        }
    }

    @MainActor
    func test_요트_판돈_판의_결과도_보이고_가장_큰_글자에서_화면_안에_있다() {
        let app = launch(["-fakeOnlineClock", "yacht", "-fakeClockScenario", "timeout", "-fakeMatchMoney", "loss"], large: true)
        let line = element(app, "result.money")
        XCTAssertTrue(line.waitForExistence(timeout: 20))
        XCTAssertTrue(line.label.contains("−10만 원"), line.label)
        capture(app, "p22-yacht-result-ax5")
        XCTAssertTrue(onScreen(app, line), "\(line.frame)")
        let menu = app.buttons["result.menu"]
        revealEntry(app, menu)
        XCTAssertTrue(onScreen(app, menu) && menu.isHittable)
        capture(app, "p22-yacht-result-ax5-controls")
    }


    // MARK: - 컴퓨터 보상

    /// 다섯째 돌만 남은 컴퓨터 오목(`-fakeOmokNearWin`)에서 마지막 돌을 둬 이긴다.
    @MainActor private func winOmok(_ app: XCUIApplication) {
        let board = element(app, "omok.board")
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        let cell = board.frame.width / 19
        board.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: cell * 4.5, dy: cell * 0.5)).tap()
        let place = app.buttons["omok.place"]
        XCTAssertTrue(place.waitForExistence(timeout: 3)); place.tap()
    }

    @MainActor
    func test_컴퓨터를_이기면_보상과_오늘_한도가_보인다() {
        let app = launch(["-fakeWallet", "-fakeOmokNearWin"])
        winOmok(app)
        let reward = element(app, "result.reward")
        XCTAssertTrue(reward.waitForExistence(timeout: 10))
        XCTAssertTrue(reward.label.contains("+1만 5천 원"), reward.label)
        XCTAssertTrue(reward.label.contains("오늘 받은 보상 13만 5천 원 / 50만 원"), reward.label)
        capture(app, "wallet-reward")
    }

    @MainActor
    func test_상한이_차면_이겨도_다_받았다고_알린다() {
        let app = launch(["-fakeWalletCap", "-fakeOmokNearWin"], large: true)
        winOmok(app)
        let reward = element(app, "result.reward")
        XCTAssertTrue(reward.waitForExistence(timeout: 10))
        XCTAssertTrue(reward.label.contains("오늘 받을 수 있는 보상을 다 받았다"), reward.label)
        XCTAssertTrue(reward.label.contains("내일 0시에 다시 채워진다"), reward.label)
        capture(app, "wallet-reward-ax5")
        XCTAssertTrue(onScreen(app, reward), "\(reward.frame)")
    }
}
