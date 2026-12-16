import XCTest

/// 가짜 서버의 3인 온라인 사과 판(`-fakeAppleOnline`)에서 카운트다운 → 지우기 → 상대 점수 변화 → 기다리는 중 → 결과의 순위·돈 → 나오기를 보고,
/// 시작 전·뒤의 나가기 확인을 본다.
final class AppleOnlineUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeAppleOnline"] + extra
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor func test_카운트다운_뒤_지우고_결과의_순위와_돈을_본다() throws {
        // 카운트다운은 앱을 띄우기 전부터 흐르므로 띄우는 시간보다 넉넉히 둔다.
        let app = launch(["-fakeAppleSeconds", "20", "-fakeAppleStartsIn", "16", "-fakeRivalReactions"])
        // 카운트다운 동안 판의 칸은 만들지 않고 상대 이름과 0점을 보인다.
        let countdown = element(app, "apple.countdown")
        XCTAssertTrue(countdown.waitForExistence(timeout: 10))
        XCTAssertTrue(countdown.label.hasSuffix("초 뒤 시작한다"), countdown.label)
        XCTAssertFalse(app.buttons["apple.cell.0.0"].exists)
        XCTAssertTrue(app.buttons["apple.rival.1"].label.hasPrefix("하늘, 0점"), app.buttons["apple.rival.1"].label)
        XCTAssertTrue(app.buttons["apple.rival.2"].label.hasPrefix("바다, 0점"), app.buttons["apple.rival.2"].label)
        XCTAssertGreaterThanOrEqual(app.buttons["reaction.button"].frame.width, 44)
        XCTAssertGreaterThanOrEqual(app.buttons["reaction.button"].frame.height, 44)
        capture(app, "apple-online-countdown")

        // 시작하면 칸이 보이고 먼저 지운 점수가 바로 오른다.
        XCTAssertTrue(app.buttons["apple.cell.0.0"].waitForExistence(timeout: 16))
        XCTAssertFalse(countdown.exists)
        let score = app.staticTexts["apple.score.0"]
        for cleared in 1...3 {
            let (from, to) = try XCTUnwrap(neighborPair(in: app), "이웃한 합 10이 없다")
            app.descendants(matching: .any)[from].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: app.descendants(matching: .any)[to].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
            XCTAssertTrue(score.wait(for: \.label, toEqual: "내 점수 \(cleared * 2)", timeout: 3), score.label)
        }
        // 상대 점수는 서버가 알린 값으로 바뀐다.
        let rival = app.buttons["apple.rival.1"]
        let moved = NSPredicate { _, _ in !rival.label.hasPrefix("하늘, 0점") }
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: moved, evaluatedWith: nil)], timeout: 8), .completed, rival.label)
        capture(app, "apple-online-playing")

        // 끝 시각이 지나면 서버가 끝낼 때까지 판을 잠그고 기다린다.
        let waiting = element(app, "apple.waiting")
        XCTAssertTrue(waiting.waitForExistence(timeout: 25))
        capture(app, "apple-online-waiting")

        // 결과: 끝난 이유, 순위·점수, 정산 전에는 금액 확인 중, 정산 뒤에는 돈.
        let title = app.staticTexts["apple.result.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertEqual(title.label, "시간 끝")
        let mine = element(app, "group.result.row.0")
        XCTAssertTrue(mine.exists)
        XCTAssertTrue(mine.label.contains("나, 6점, 금액 확인 중"), mine.label)
        capture(app, "apple-online-settling")
        let settled = NSPredicate { _, _ in mine.label.hasSuffix("받음") || mine.label.hasSuffix("잃음") || mine.label.hasSuffix("변동 없음") }
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: settled, evaluatedWith: nil)], timeout: 8), .completed, mine.label)
        for seat in 1...2 { XCTAssertFalse(element(app, "group.result.row.\(seat)").label.contains("금액 확인 중")) }
        capture(app, "apple-online-result")

        // 온라인 결과의 버튼은 하나다. 가짜 판은 대기실이 없어 사과 메뉴로 나온다.
        XCTAssertFalse(app.buttons["apple.again"].exists)
        app.buttons["group.result.return"].tap()
        XCTAssertTrue(app.buttons["apple.menu.solo"].waitForExistence(timeout: 5))
    }

    @MainActor func test_시작_전에_나가면_무효다() {
        let app = launch(["-fakeAppleStartsIn", "60"])
        XCTAssertTrue(element(app, "apple.countdown").waitForExistence(timeout: 10))
        app.buttons["apple.exit"].tap()
        let notice = element(app, "apple.leave.notice")
        XCTAssertTrue(notice.waitForExistence(timeout: 3))
        XCTAssertEqual(notice.label, "판 무효. 모두 판돈을 돌려받는다")
        capture(app, "apple-online-leave-before")
        // 계속을 누르면 닫히고 판은 그대로다.
        app.buttons["apple.leave.continue"].tap()
        XCTAssertTrue(notice.waitForNonExistence(timeout: 3))
        XCTAssertTrue(element(app, "apple.countdown").exists)
        app.buttons["apple.exit"].tap()
        app.buttons["apple.leave.confirm"].tap()
        let title = app.staticTexts["apple.result.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "무효. 모두 판돈을 돌려받았다")
        let mine = element(app, "group.result.row.0")
        let refunded = NSPredicate { _, _ in mine.label.hasSuffix("변동 없음") }
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: refunded, evaluatedWith: nil)], timeout: 8), .completed, mine.label)
        XCTAssertEqual(mine.label, "나, 0점, 변동 없음")
        XCTAssertEqual(element(app, "group.result.row.1").label, "하늘, 0점, 변동 없음")
        capture(app, "apple-online-void")
    }

    @MainActor func test_시작_뒤에_나가면_판돈을_잃는다() {
        let app = launch(["-fakeAppleStartsIn", "1"])
        XCTAssertTrue(app.buttons["apple.cell.0.0"].waitForExistence(timeout: 10))
        app.buttons["apple.exit"].tap()
        let notice = element(app, "apple.leave.notice")
        XCTAssertTrue(notice.waitForExistence(timeout: 3))
        XCTAssertEqual(notice.label, "잃을 판돈 10,000원. 판돈을 잃는다")
        capture(app, "apple-online-leave-after")
        app.buttons["apple.leave.confirm"].tap()
        let title = app.staticTexts["apple.result.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "내가 나갔다")
        // 남은 둘이 아직 하므로 순위 없이 내 돈만 보인다.
        let mine = element(app, "group.result.row.0")
        let lost = NSPredicate { _, _ in mine.label.hasSuffix("1만 원 잃음") }
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: lost, evaluatedWith: nil)], timeout: 8), .completed, mine.label)
        XCTAssertTrue(element(app, "group.result").exists)
        XCTAssertTrue(element(app, "group.result.title").exists)
        XCTAssertEqual(mine.label, "나, 빠짐, 1만 원 잃음")
        XCTAssertFalse(element(app, "group.result.row.1").exists)
        XCTAssertFalse(element(app, "group.result.row.2").exists)
        capture(app, "apple-online-left")
    }

    @MainActor func test_나가기가_실패하면_오류를_보이고_판이_이어진다() {
        let app = launch(["-fakeAppleStartsIn", "1", "-fakeAppleLeaveFails"])
        XCTAssertTrue(app.buttons["apple.cell.0.0"].waitForExistence(timeout: 10))
        app.buttons["apple.exit"].tap()
        XCTAssertTrue(app.buttons["apple.leave.confirm"].waitForExistence(timeout: 3))
        app.buttons["apple.leave.confirm"].tap()
        let error = app.buttons["apple.error"]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertEqual(error.label, "나가지 못했다. 다시 해 주세요")
        XCTAssertFalse(app.staticTexts["apple.result.title"].exists)
        XCTAssertFalse(element(app, "apple.waiting").exists)
        XCTAssertTrue(app.buttons["apple.cell.0.0"].exists)
        capture(app, "apple-online-leave-failed")
        // 누르면 닫히고, 다시 나가면 이번에는 나간다.
        error.tap()
        XCTAssertTrue(error.waitForNonExistence(timeout: 3))
        app.buttons["apple.exit"].tap()
        app.buttons["apple.leave.confirm"].tap()
        let title = app.staticTexts["apple.result.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "내가 나갔다")
    }

    /// 접근성 트리를 한 번 읽어 가로나 세로로 이웃한 두 사과의 합이 10인 칸 식별자 쌍을 찾는다.
    @MainActor private func neighborPair(in app: XCUIApplication) throws -> (String, String)? {
        var values: [String: Int] = [:]
        func walk(_ node: any XCUIElementSnapshot) {
            if node.identifier.hasPrefix("apple.cell."), let value = node.label.split(separator: ", ").last.flatMap({ Int($0) }) {
                values[node.identifier] = value
            }
            node.children.forEach(walk)
        }
        walk(try app.snapshot())
        for (id, value) in values.sorted(by: { $0.key < $1.key }) {
            let parts = id.split(separator: ".").compactMap { Int($0) }
            guard parts.count == 2 else { continue }
            for next in ["apple.cell.\(parts[0] + 1).\(parts[1])", "apple.cell.\(parts[0]).\(parts[1] + 1)"]
            where values[next].map({ $0 + value == 10 }) == true {
                return (id, next)
            }
        }
        return nil
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
