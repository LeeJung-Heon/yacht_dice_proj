import XCTest

/// 접근성 트리를 표시 순서대로 모아 이름·중복·상태·조작을 점검한다. 음성 출력 자체를 녹음하는 시험은 아니다.
final class VoiceOverAuditUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func launch(_ extra: [String], large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeAccount", "주사위#0042", "-fakeWallet",
                               "-UIPreferredContentSizeCategoryName",
                               large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"] + extra
        app.launch()
        return app
    }

    @MainActor private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor private func audit(_ app: XCUIApplication, ids: [String], name: String) {
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = name + "-tree"; tree.lifetime = .keepAlways; add(tree)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
        // 평탄한 descendant 쿼리는 묶음의 자식을 뒤로 모은다. 컨테이너를 만나면 자식부터 훑는다.
        func walk(_ item: any XCUIElementSnapshot) -> [any XCUIElementSnapshot] {
            [item] + item.children.flatMap(walk)
        }
        guard let root = try? app.snapshot() else { return XCTFail("접근성 트리를 읽지 못했다") }
        let selected = walk(root).filter { ids.contains($0.identifier) }
        XCTAssertEqual(selected.map(\.identifier), ids, "제목·내용·동작 순서로 한 번씩 읽혀야 한다")
        for item in selected {
            XCTAssertFalse(item.label.isEmpty, item.identifier)
            XCTAssertNotEqual(item.label, item.identifier)
            XCTAssertNil(item.label.range(of: "[A-Za-z]", options: .regularExpression), item.label)
        }
    }

    @MainActor
    func test_여럿_손_고르기는_제목_상태_좌석_단추_순서로_읽는다() {
        for large in [false, true] {
            let app = launch(["-fakeMultiOpening", "4", "throwing"], large: large)
            XCTAssertTrue(app.buttons["multi.hand.rock"].waitForExistence(timeout: 8))
            audit(app, ids: ["multi.title", "multi.message", "multi.seat.2", "multi.seat.1", "multi.seat.3", "multi.seat.0",
                             "multi.hands.title", "multi.hand.rock", "multi.hand.scissors", "multi.hand.paper"],
                  name: "voiceover-multi" + (large ? "-ax5" : ""))
            XCTAssertEqual(app.buttons["multi.hand.rock"].label, "바위")
            XCTAssertEqual(app.buttons["multi.hand.scissors"].label, "가위")
            XCTAssertEqual(app.buttons["multi.hand.paper"].label, "보")
            XCTAssertEqual(element(app, "multi.seat.0").label, "나#0001, 고른다")
            XCTAssertEqual(element(app, "multi.seat.1").label, "주사위#0042, 냈다")
            app.buttons["multi.hand.paper"].tap()
            XCTAssertEqual(element(app, "multi.message").label, "모두의 손을 함께 펼친다")
            XCTAssertEqual(element(app, "multi.seat.0").label, "나#0001, 보")
            XCTAssertFalse(app.buttons["multi.hand.paper"].exists)
            app.terminate()
        }
    }

    @MainActor
    func test_다시_내기_좁혀짐_방향과_확정_순서를_읽는다() {
        for (count, phase, message) in [(3, "redo", "모두 같은 손이라 다시 낸다"),
                                       (4, "redo", "세 손이 다 나와 다시 낸다"),
                                       (4, "narrowed", "이긴 사람끼리 다시 낸다")] {
            let app = launch(["-fakeMultiOpening", String(count), phase])
            XCTAssertTrue(element(app, "multi.message").waitForExistence(timeout: 8))
            XCTAssertEqual(element(app, "multi.message").label, message)
            if phase == "narrowed" {
                XCTAssertTrue(element(app, "multi.seat.0").label.contains("이겼다"))
                XCTAssertTrue(element(app, "multi.seat.2").label.contains("빠졌다"))
            }
            audit(app, ids: ["multi.title", "multi.message"], name: "voiceover-\(phase)-\(count)")
            app.terminate()
        }
        let app = launch(["-fakeMultiOpening", "4", "direction"], large: true)
        XCTAssertTrue(app.buttons["multi.direction.clockwise"].waitForExistence(timeout: 8))
        audit(app, ids: ["multi.message", "multi.seat.2", "multi.seat.1", "multi.seat.3", "multi.seat.0",
                         "multi.direction.clockwise", "multi.direction.counterclockwise"], name: "voiceover-direction-ax5")
        XCTAssertEqual(app.buttons["multi.direction.counterclockwise"].label,
                       "반시계 방향, 첫 번째 나#0001, 두 번째 컴퓨터 (보통), 세 번째 상대#0007, 네 번째 주사위#0042")
        app.buttons["multi.direction.counterclockwise"].tap()
        XCTAssertTrue(element(app, "multi.order").waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "multi.order").label,
                       "차례 순서, 첫 번째 나#0001, 두 번째 컴퓨터 (보통), 세 번째 상대#0007, 네 번째 주사위#0042")
        audit(app, ids: ["multi.title", "multi.message", "multi.seat.2", "multi.seat.1", "multi.seat.3", "multi.seat.0", "multi.order"],
              name: "voiceover-order-ax5")
    }

    @MainActor
    func test_순위는_제목_순위줄_복귀_순서로_빠짐과_돈을_읽는다() {
        for large in [false, true] {
            let app = launch(["-fakeGroupResult", "4"], large: large)
            XCTAssertTrue(app.buttons["group.result.return"].waitForExistence(timeout: 8))
            audit(app, ids: ["group.result.title", "group.result.row.0", "group.result.row.1", "group.result.row.3",
                             "group.result.row.2", "group.result.return"], name: "voiceover-result" + (large ? "-ax5" : ""))
            XCTAssertEqual(element(app, "group.result.row.0").label, "1등, 나#0001, 312점, 3만 원 받음")
            XCTAssertEqual(element(app, "group.result.row.2").label, "4등, 상대#0007, 빠짐, 1만 원 잃음")
            XCTAssertTrue(element(app, "group.result.row.3").label.contains("돈 없음"))
            app.buttons["group.result.return"].tap()
            XCTAssertTrue(app.staticTexts["대기실로 돌아왔다"].waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    @MainActor
    func test_명패는_현재_차례와_빠짐을_읽고_점수판을_고른다() {
        for large in [false, true] {
            let app = launch(["-fakeGroupStrip", "4"], large: large)
            XCTAssertTrue(app.buttons["players.seat.0"].waitForExistence(timeout: 8))
            audit(app, ids: ["players.seat.0", "players.seat.1", "players.seat.2", "players.seat.3", "group.scoreboard.hint"],
                  name: "voiceover-strip" + (large ? "-ax5" : ""))
            XCTAssertTrue(app.buttons["players.seat.0"].label.contains("현재 차례"))
            XCTAssertTrue(app.buttons["players.seat.2"].label.contains("빠짐"))
            app.buttons["players.seat.2"].tap()
            XCTAssertTrue(app.staticTexts["상대#0007 점수판을 본다"].waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    @MainActor
    func test_큰_글자_명패도_접속과_자리_비움_시간을_읽는다() {
        for large in [true, false] {
            let app = launch(["-fakeGroupMatch", "presence"], large: large)
            let away = element(app, "clock.away.1")
            XCTAssertTrue(app.buttons["players.seat.1"].waitForExistence(timeout: 8))
            XCTAssertTrue(away.waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["players.seat.1"].label.contains("자리 비움"))
            XCTAssertTrue(app.buttons["players.seat.2"].label.contains("접속 중"))
            XCTAssertEqual(away.label, "주사위#0042, 자리 비움 남은 시간")
            XCTAssertTrue((away.value as? String)?.hasSuffix("초") == true)
            XCTAssertTrue(app.buttons["players.seat.1"].frame.contains(away.frame))
            audit(app, ids: ["players.seat.0", "players.seat.1", "clock.away.1", "players.seat.2", "players.seat.3"],
                  name: "voiceover-presence" + (large ? "-ax5" : ""))
            app.terminate()
        }
    }

    @MainActor
    func test_실제_판의_결과도_내용_뒤에_복귀를_읽는다() {
        let group = launch(["-fakeGroupMatch", "result", "-fakeMatchMoney", "loss"])
        XCTAssertTrue(group.buttons["group.result.return"].waitForExistence(timeout: 10))
        audit(group, ids: ["group.result.title", "group.result.row.0", "group.result.row.1", "group.result.row.3", "group.result.row.2", "group.result.return"],
              name: "voiceover-game-over-group")
        group.terminate()
        let classic = launch(["-fakeOnlineClock", "yacht", "-fakeClockScenario", "timeout", "-fakeMatchMoney", "loss"])
        XCTAssertTrue(classic.buttons["result.menu"].waitForExistence(timeout: 20))
        audit(classic, ids: ["result.title", "result.reason", "result.money", "result.rank.0", "result.rank.1", "result.menu"],
              name: "voiceover-game-over-classic")
        XCTAssertEqual(element(classic, "result.title").label, "패배")
        XCTAssertEqual(classic.buttons["result.menu"].label, "메뉴로")
    }

    @MainActor
    func test_지갑은_잔액_날짜_내역을_한_줄씩_읽는다() {
        for large in [false, true] {
            let app = launch([], large: large)
            XCTAssertTrue(app.buttons["hub.balance"].waitForExistence(timeout: 8))
            app.buttons["hub.balance"].tap()
            XCTAssertTrue(element(app, "wallet.entry.11").waitForExistence(timeout: 5))
            audit(app, ids: ["wallet.available", "wallet.held", "wallet.day.0", "wallet.entry.11", "wallet.entry.10", "wallet.entry.9", "wallet.entry.8"],
                  name: "voiceover-wallet" + (large ? "-ax5" : ""))
            XCTAssertEqual(element(app, "wallet.entry.11").label, "2명과의 판 · 짐, −2만 원 잃음, 잔액 32만 원")
            XCTAssertEqual(element(app, "wallet.entry.8").label, "요트 다이스 승리 · 주사위#0042, +10만 원 받음, 잔액 32만 원")
            app.terminate()
        }
    }
}
