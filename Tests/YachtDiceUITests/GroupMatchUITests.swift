import XCTest

/// 실제 판에 연결된 명패와 결과를 기본 글자와 가장 큰 글자에서 확인한다.
final class GroupMatchUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch(_ scenario: String, large: Bool, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeAccount", "나#0001", "-fakeWallet",
                               "-fakeMatchMoney", "win", "-fakeGroupMatch", scenario,
                               "-UIPreferredContentSizeCategoryName",
                               large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"] + extra
        app.launch()
        return app
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }

    @MainActor
    private func assertInside(_ app: XCUIApplication, _ ids: [String]) {
        let screen = app.windows.firstMatch.frame.insetBy(dx: -1, dy: -1)
        let frames = ids.map { element(app, $0).frame }
        for (id, frame) in zip(ids, frames) {
            XCTAssertFalse(frame.isEmpty, id)
            XCTAssertTrue(screen.contains(frame), "\(id)가 화면 밖이다: \(frame)")
        }
        for i in frames.indices { for j in frames.indices where j > i {
            XCTAssertFalse(frames[i].intersects(frames[j]), "\(ids[i])와 \(ids[j])가 겹친다")
        } }
    }

    @MainActor
    func test_AX5_다시_내기_안내_뒤에_손_단추가_돌아온다() {
        let app = launch("opening", large: true, extra: ["-fakeGroupRetry"])
        XCTAssertTrue(app.staticTexts["모두 같은 손이라 다시 낸다"].waitForExistence(timeout: 8))
        capture(app, "group-opening-retry-ax5")
        let rock = app.buttons["multi.hand.rock"]
        XCTAssertTrue(rock.waitForHittable(timeout: 5))
        assertInside(app, ["multi.hand.rock", "multi.hand.scissors", "multi.hand.paper"])
        XCTAssertEqual(element(app, "multi.message").label, "모두 함께 손을 낸다")
        capture(app, "group-opening-retry-ready-ax5")
    }

    @MainActor
    func test4인_점수판_선택과_차례_안내() {
        for large in [false, true] {
            let app = launch("play", large: large)
            let hint = element(app, "group.scoreboard.hint")
            XCTAssertTrue(hint.waitForExistence(timeout: 10))
            XCTAssertEqual(hint.label, "명패를 누르면 점수판을 바꾼다")
            let turn = element(app, "group.turn.current")
            XCTAssertEqual(turn.label, "나#0001 차례")
            assertInside(app, ["group.scoreboard.hint", "group.turn.current"])
            app.buttons["players.seat.1"].tap()
            let heading = element(app, "group.scoreboard.title")
            XCTAssertEqual(heading.label, "주사위#0042 점수판")
            XCTAssertFalse(app.buttons["scoreboard.row.aces"].isEnabled)
            if large {
                for _ in 0..<8 {
                    if app.windows.firstMatch.frame.contains(heading.frame) { break }
                    app.scrollViews.firstMatch.swipeUp()
                }
            }
            assertInside(app, ["group.scoreboard.title"])
            capture(app, large ? "group-flow-scoreboard-ax5" : "group-flow-scoreboard")
            XCTAssertTrue(app.buttons["action.roll"].waitForHittable(timeout: 10))
            assertInside(app, ["action.roll"])
            app.terminate()
        }
    }

    @MainActor
    private func finishGroup(_ app: XCUIApplication, name: String) {
        let categories = ["aces", "deuces", "threes", "fours", "fives", "sixes", "choice",
                          "fourOfAKind", "fullHouse", "smallStraight", "largeStraight", "yacht"]
        var seen: Set<String> = []
        func score(_ category: String) {
            let row = app.buttons["scoreboard.row.\(category)"]
            let scroll = app.scrollViews.containing(.button, identifier: row.identifier).firstMatch
            let window = app.windows.firstMatch.frame
            let visible = scroll.frame.intersection(CGRect(x: 0, y: 60, width: window.width, height: window.height - 94))
            let deadline = Date().addingTimeInterval(30)
            while Date() < deadline {
                if row.isEnabled, row.isHittable, visible.contains(row.frame) { row.tap(); return }
                if !visible.contains(row.frame) {
                    let distance = row.frame.minY < visible.minY
                        ? max(32, min(visible.height / 2, visible.minY - row.frame.minY + 8))
                        : -max(32, min(visible.height / 2, row.frame.maxY - visible.maxY + 8))
                    let start = app.coordinate(withNormalizedOffset: .zero)
                        .withOffset(CGVector(dx: visible.midX, dy: visible.midY))
                    start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: distance)),
                                withVelocity: .slow, thenHoldForDuration: 0.2)
                }
            }
            XCTFail("기록할 칸에 닿지 못했다: \(category), \(row.frame)")
        }
        func observeUntilMine() {
            let deadline = Date().addingTimeInterval(90)
            let roll = app.buttons["action.roll"]
            while Date() < deadline, !roll.isEnabled {
                let current = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
                                                                "players.seat.", "현재 차례")).firstMatch
                if current.exists, seen.insert(current.identifier).inserted {
                    capture(app, "group-flow-\(name)-\(current.identifier)")
                }
            }
            XCTAssertTrue(roll.waitForHittable(timeout: 5), "컴퓨터와 상대가 두고 나면 내 차례가 된다")
        }
        for (index, category) in categories.enumerated() {
            observeUntilMine()
            XCTAssertTrue(element(app, "players.seat.0").label.contains("현재 차례"))
            if index == 0 || index == 6 { capture(app, "group-flow-\(name)-round-\(index + 1)") }
            app.buttons["action.roll"].tap()
            score(category)
        }
        let back = app.buttons["group.result.return"]
        XCTAssertTrue(back.waitForExistence(timeout: 90))
        XCTAssertTrue(app.windows.firstMatch.frame.contains(back.frame))
        for seat in 0..<4 { XCTAssertTrue(element(app, "group.result.row.\(seat)").exists) }
        capture(app, "group-flow-\(name)-result")
        back.tap()
    }

    @MainActor
    func test컴퓨터_셋과_완주하고_같은_대기실로_돌아간다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeAccount", "나#0001", "-fakeWallet",
                               "-fakeRoom", "solo4", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        app.launch()
        XCTAssertTrue(app.buttons["room.start"].waitForExistence(timeout: 10))
        capture(app, "group-flow-local-room")
        app.buttons["room.start"].tap()
        XCTAssertTrue(app.buttons["action.roll"].waitForExistence(timeout: 10))
        finishGroup(app, name: "local")
        XCTAssertTrue(app.buttons["room.start"].waitForHittable(timeout: 10))
        XCTAssertEqual(element(app, "room.count").label, "4/4명")
        capture(app, "group-flow-local-return")
    }

    @MainActor
    func test온라인_4인_판을_동작줄이기로_완주한다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeAccount", "나#0001", "-fakeWallet",
                               "-fakeGroupMatch", "play", "-fakeGroupAutoPlay", "-fakeGroupReduceMotion",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        app.launch()
        XCTAssertTrue(app.buttons["action.roll"].waitForExistence(timeout: 10))
        finishGroup(app, name: "online-reduce-motion")
        XCTAssertTrue(app.buttons["menu.online"].waitForExistence(timeout: 8))
        capture(app, "group-flow-online-return")
    }

    @MainActor
    func test4인_명패가_가장_큰_글자에서도_읽힌다() {
        for large in [false, true] {
            let play = launch("play", large: large)
            XCTAssertTrue(element(play, "players.seat.3").waitForExistence(timeout: 10))
            assertInside(play, (0..<4).map { "players.seat.\($0)" })
            XCTAssertTrue(element(play, "players.seat.3").label.contains("컴퓨터"))
            for (seat, name) in ["나#0001", "주사위#0042", "상대#0007", "컴퓨터 (보통)"].enumerated() {
                XCTAssertTrue(element(play, "players.seat.\(seat)").label.contains(name))
            }
            capture(play, large ? "group-match-ax5" : "group-match")
            play.terminate()

        }
    }

    @MainActor
    func test4인_결과의_순위와_돈을_보고_메뉴로_돌아간다() {
        for large in [false, true] {
            let result = launch("result", large: large)
            XCTAssertTrue(element(result, "group.result.row.0").waitForExistence(timeout: 10))
            let order = [0, 1, 3, 2]
            let rows = order.map { element(result, "group.result.row.\($0)") }
            for index in rows.indices {
                XCTAssertTrue(rows[index].label.hasPrefix("\(index + 1)등,"))
                if index > 0 { XCTAssertGreaterThan(rows[index].frame.minY, rows[index - 1].frame.maxY) }
            }
            XCTAssertTrue(rows[0].label.contains("10만 원 받음"), "내 금액은 지갑의 실제 결과를 따른다")
            XCTAssertTrue(rows[1].label.contains("10만 원 잃음"), "방의 판돈을 따른다")
            XCTAssertTrue(rows[2].label.contains("돈 없음"))
            XCTAssertTrue(rows[3].label.contains("빠짐"))
            assertInside(result, ["group.result.return"])
            capture(result, large ? "group-result-ax5" : "group-result")
            let scroll = result.scrollViews.containing(.any, identifier: "group.result.row.2").firstMatch
            XCTAssertGreaterThanOrEqual(scroll.frame.height, rows.map { $0.frame.height }.max() ?? 0,
                                        "결과 영역 안에서 한 사람의 결과를 온전히 읽을 수 있다")
            for _ in 0..<6 {
                if rows[3].isHittable && scroll.frame.contains(rows[3].frame) { break }
                scroll.swipeUp()
            }
            XCTAssertTrue(rows[3].isHittable, "빠진 사람의 결과까지 스크롤할 수 있다")
            XCTAssertTrue(scroll.frame.contains(rows[3].frame), "마지막 결과의 점수와 돈이 잘리지 않는다")
            assertInside(result, ["group.result.return"])
            capture(result, large ? "group-result-ax5-bottom" : "group-result-bottom")
            result.buttons["group.result.return"].tap()
            XCTAssertTrue(result.buttons["menu.solo"].waitForExistence(timeout: 5))
            result.terminate()
        }
    }

    @MainActor
    func test_다인_판의_메뉴는_나가기를_묻고_계속_두면_같은_판이다() {
        for large in [false, true] {
            let app = launch("play", large: large)
            let header = element(app, "header.turn")
            XCTAssertTrue(header.waitForExistence(timeout: 10))
            let before = header.label
            app.buttons["header.menu"].tap()
            let popup = element(app, "group.leave.popup")
            XCTAssertTrue(popup.waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["닫기"].frame.insetBy(dx: -1, dy: -1).contains(app.windows.firstMatch.frame))
            XCTAssertFalse(app.buttons["header.menu"].isHittable)
            for id in ["group.leave.confirm", "group.leave.stay"] {
                XCTAssertTrue(app.buttons[id].isHittable)
                XCTAssertTrue(app.windows.firstMatch.frame.contains(app.buttons[id].frame))
            }
            capture(app, large ? "group-match-leave-ax5" : "group-match-leave")
            app.buttons["group.leave.stay"].tap()
            XCTAssertFalse(popup.exists)
            XCTAssertEqual(header.label, before)
            XCTAssertTrue(element(app, "players.seat.3").exists)
            app.buttons["header.menu"].tap()
            app.buttons["group.leave.confirm"].tap()
            XCTAssertTrue(app.buttons["menu.online"].waitForExistence(timeout: 8))
            app.terminate()
        }
    }

    @MainActor
    func test_끝난_다인_판은_확인_없이_메뉴로_돌아간다() {
        let app = launch("result", large: false)
        // 다인 결과의 전용 복귀 단추를 누른다. AX5 전용 화면에서도 같은 경로다.
        XCTAssertTrue(element(app, "group.result.row.0").waitForExistence(timeout: 10))
        app.buttons["group.result.return"].tap()
        XCTAssertTrue(app.buttons["menu.online"].waitForExistence(timeout: 8))
        XCTAssertFalse(element(app, "group.leave.popup").exists)
    }

    @MainActor
    func test_두_사람의_온라인_판은_예전처럼_바로_메뉴로_간다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeOnlineClock", "yacht", "-fakeClockScenario", "turn"]
        app.launch()
        XCTAssertTrue(app.buttons["header.menu"].waitForExistence(timeout: 10))
        app.buttons["header.menu"].tap()
        XCTAssertTrue(app.buttons["menu.online"].waitForExistence(timeout: 8))
        XCTAssertFalse(element(app, "group.leave.popup").exists)
    }

    @MainActor
    func test_다인_판에서_새로_빠진_사람의_이유를_알린다() {
        for (reason, message) in [("left", "주사위#0042가 나가 빠졌다"),
                                  ("timeout", "주사위#0042가 시간을 넘겨 빠졌다"),
                                  ("away", "주사위#0042가 자리를 오래 비워 빠졌다"),
                                  ("deleted", "주사위#0042가 계정을 지워 빠졌다")] {
            let app = launch("drop-\(reason)", large: false)
            let toast = element(app, "group.drop.toast")
            XCTAssertTrue(toast.waitForExistence(timeout: 12))
            XCTAssertEqual(toast.label, message)
            capture(app, "group-match-drop-\(reason)")
            XCTAssertTrue(toast.waitForNonExistence(timeout: 6))
            XCTAssertTrue(element(app, "players.seat.1").label.contains("빠짐"))
            XCTAssertTrue(element(app, "header.turn").exists)
            app.terminate()
        }
    }

    @MainActor
    func test_다인_판의_차례가_바뀌면_다인_차례_띠를_쓴다() {
        let app = launch("play", large: false)
        let roll = app.buttons["action.roll"]
        XCTAssertTrue(roll.waitForHittable(timeout: 10))
        roll.tap()
        let score = app.buttons["scoreboard.row.aces"]
        XCTAssertTrue(score.waitForHittable(timeout: 10))
        score.tap()
        let banner = element(app, "group.turn.banner")
        XCTAssertTrue(banner.waitForExistence(timeout: 3))
        XCTAssertEqual(banner.label, "주사위#0042 차례")
        capture(app, "group-match-turn-other")
    }
}
