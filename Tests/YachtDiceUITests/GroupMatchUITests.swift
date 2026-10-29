import XCTest

/// 실제 판에 연결된 명패와 결과를 기본 글자와 가장 큰 글자에서 확인한다.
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
}
