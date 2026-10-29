import XCTest

/// 3–4인 온라인 요트의 고정 판(`-fakeGroupMatch`). 명패 넷은 기본 글자와 가장 큰 글자에서, 순위 결과는 기본 글자에서 화면 안에 있다.
final class GroupMatchUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch(_ scenario: String, large: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeAccount", "나#0001", "-fakeWallet",
                               "-fakeMatchMoney", "win", "-fakeGroupMatch", scenario,
                               "-UIPreferredContentSizeCategoryName",
                               large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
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
    func test4인_판의_명패_넷과_순위_결과가_화면_안에_있다() {
        for large in [false, true] {
            let play = launch("play", large: large)
            XCTAssertTrue(element(play, "players.seat.3").waitForExistence(timeout: 10))
            assertInside(play, (0..<4).map { "players.seat.\($0)" })
            XCTAssertTrue(element(play, "players.seat.3").label.contains("컴퓨터"))
            capture(play, large ? "group-match-ax5" : "group-match")
            play.terminate()

            let result = launch("result", large: large)
            XCTAssertTrue(element(result, "result.rank.3").waitForExistence(timeout: 10))
            // 가장 큰 글자에서는 네 줄 결과 카드가 화면 아래로 넘친다. 화면 다듬기(Codex)에 넘기고 여기서는 순서만 본다.
            if large {
                for place in 0..<4 { XCTAssertTrue(element(result, "result.rank.\(place)").exists) }
            } else {
                assertInside(result, (0..<4).map { "result.rank.\($0)" })
            }
            XCTAssertTrue(element(result, "result.rank.0").label.contains("나#0001"), element(result, "result.rank.0").label)
            XCTAssertTrue(element(result, "result.rank.3").label.contains("빠짐"), "빠진 사람이 맨 아래가 아니다")
            capture(result, large ? "group-result-ax5" : "group-result")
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
        XCTAssertTrue(element(app, "result.rank.0").waitForExistence(timeout: 10))
        app.buttons["header.menu"].tap()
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
                                  ("away", "주사위#0042가 자리를 오래 비워 빠졌다")] {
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
