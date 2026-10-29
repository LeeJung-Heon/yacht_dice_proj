import XCTest

final class GroupResultUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch(_ arguments: [String], large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeAccount", "주사위#0042", "-fakeWallet",
                               "-UIPreferredContentSizeCategoryName",
                               large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"] + arguments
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
    private func checkResults(large: Bool) {
        let fixtures: [(String, [(Int, String)], [Int])] = [
            ("4", [(0, "1등, 나#0001, 312점, 3만 원 받음"), (1, "2등, 주사위#0042, 280점, 1만 원 잃음"),
                   (3, "3등, 컴퓨터 (보통), 240점, 돈 없음"), (2, "4등, 상대#0007, 빠짐, 1만 원 잃음")], [0]),
            ("3", [(0, "1등, 나#0001, 312점, 2만 원 받음"), (1, "2등, 주사위#0042, 280점, 1만 원 잃음"),
                   (2, "3등, 상대#0007, 빠짐, 1만 원 잃음")], [0]),
            ("tie", [(0, "1등, 나#0001, 312점, 5,000원 받음"), (1, "1등, 주사위#0042, 312점, 5,000원 받음"),
                     (2, "3등, 상대#0007, 빠짐, 1만 원 잃음")], [0, 1]),
            ("botfirst", [(3, "1등, 컴퓨터 (보통), 330점, 돈 없음"), (0, "2등, 나#0001, 312점, 2만 원 받음"),
                          (1, "3등, 주사위#0042, 280점, 1만 원 잃음"), (2, "4등, 상대#0007, 빠짐, 1만 원 잃음")], [3])
        ]
        for (fixture, rows, winners) in fixtures {
            let app = launch(["-fakeGroupResult", fixture], large: large)
            XCTAssertTrue(element(app, "group.result").waitForExistence(timeout: 8))
            let screen = app.windows.firstMatch.frame
            let scroll = app.scrollViews.containing(.any, identifier: "group.result.row.0").firstMatch
            capture(app, "group-result-\(fixture)\(large ? "-ax5" : "")-top")
            var previous: CGRect?
            for (seat, label) in rows {
                let row = element(app, "group.result.row.\(seat)")
                XCTAssertTrue(row.exists)
                XCTAssertEqual(row.label, label)
                if let previous { XCTAssertLessThan(previous.maxY, row.frame.minY) }
                previous = row.frame
            }
            // 좁은 화면에서는 목록을 넘겨 모든 순위의 이름·점수·금액을 온전히 읽는다.
            for (seat, _) in rows {
                let row = element(app, "group.result.row.\(seat)")
                XCTAssertGreaterThanOrEqual(scroll.frame.height, row.frame.height)
                for _ in 0..<8 {
                    if scroll.frame.contains(row.frame) { break }
                    if row.frame.minY < scroll.frame.minY { scroll.swipeDown() }
                    else { scroll.swipeUp() }
                }
                XCTAssertTrue(row.isHittable && scroll.frame.contains(row.frame),
                              "스크롤한 순위 줄이 잘린다: \(fixture), \(row.frame)")
                XCTAssertTrue(screen.contains(app.buttons["group.result.return"].frame))
            }
            let loser = element(app, "group.result.row.2")
            for seat in winners {
                XCTAssertGreaterThan(element(app, "group.result.row.\(seat)").frame.height, loser.frame.height,
                                     "모든 1등 줄이 크게 강조되어야 한다")
            }
            let back = app.buttons["group.result.return"]
            XCTAssertTrue(back.isHittable && screen.contains(back.frame))
            XCTAssertGreaterThan(back.frame.minY, loser.frame.maxY)
            capture(app, "group-result-\(fixture)\(large ? "-ax5" : "")")
            back.tap()
            XCTAssertTrue(app.staticTexts["대기실로 돌아왔다"].waitForExistence(timeout: 3))
            app.terminate()
        }
    }

    @MainActor
    private func checkStrips(large: Bool) {
        for count in [3, 4] {
            let app = launch(["-fakeGroupStrip", String(count)], large: large)
            XCTAssertTrue(element(app, "players.seat.0").waitForExistence(timeout: 8))
            let frames = (0..<count).map { element(app, "players.seat.\($0)").frame }
            for seat in 0..<count {
                XCTAssertTrue(app.windows.firstMatch.frame.contains(frames[seat]))
                XCTAssertFalse(frames[seat].isEmpty)
                for other in (seat + 1)..<count { XCTAssertFalse(frames[seat].intersects(frames[other])) }
                if !large { XCTAssertEqual(frames[seat].midY, frames[0].midY, accuracy: 2) }
                if large, app.windows.firstMatch.frame.width < 400 {
                    let name = element(app, "players.name.\(seat)")
                    let score = element(app, "players.score.\(seat)")
                    XCTAssertTrue(frames[seat].contains(name.frame) && frames[seat].contains(score.frame))
                    XCTAssertFalse(name.frame.intersects(score.frame), "점수가 이름을 밀어내지 않는다")
                }
            }
            if large {
                XCTAssertEqual(frames[0].minY, frames[1].minY, accuracy: 2)
                XCTAssertGreaterThan(frames[2].minY, max(frames[0].maxY, frames[1].maxY))
                if count == 4 { XCTAssertEqual(frames[2].minY, frames[3].minY, accuracy: 2) }
            }
            XCTAssertTrue(element(app, "players.seat.0").label.contains("현재 차례"))
            XCTAssertFalse(element(app, "players.seat.0").label.contains("빠짐"))
            XCTAssertTrue(element(app, "players.seat.2").label.contains(", 빠짐"))
            XCTAssertFalse(element(app, "players.seat.2").label.contains("현재 차례"))
            capture(app, "group-strip-\(count)\(large ? "-ax5" : "")")
            element(app, "players.seat.2").tap()
            XCTAssertTrue(app.staticTexts["상대#0007 점수판을 본다"].waitForExistence(timeout: 3))
            app.terminate()
        }
    }

    @MainActor func test_resultRowsAndReturn() { checkResults(large: false) }
    @MainActor func test_resultRowsAndReturnAX5() { checkResults(large: true) }
    @MainActor func test_playerStripAndDroppedSeat() { checkStrips(large: false) }
    @MainActor func test_playerStripAndDroppedSeatAX5() { checkStrips(large: true) }

    @MainActor
    func test_unsettledResultDoesNotAnnounceMoneyAsPaid() {
        let app = launch(["-fakeGroupResult", "4", "-fakeGroupResultPending"], large: true)
        XCTAssertTrue(app.staticTexts["결과를 확인하고 있다"].waitForExistence(timeout: 8))
        XCTAssertTrue(element(app, "group.result.row.0").label.contains("금액 확인 중"))
        XCTAssertFalse(element(app, "group.result.row.0").label.contains("받음"))
        XCTAssertTrue(element(app, "group.result.row.3").label.contains("돈 없음"))
        XCTAssertTrue(app.windows.firstMatch.frame.contains(app.buttons["group.result.return"].frame))
        capture(app, "group-result-pending-ax5")
    }

    @MainActor
    func test실제_판의_정산_대기와_반환을_표시한다() {
        for state in ["pending", "refunded"] {
            let app = launch(["-fakeGroupMatch", "result", "-fakeMatchMoney", state], large: true)
            let mine = element(app, "group.result.row.0")
            XCTAssertTrue(mine.waitForExistence(timeout: 10))
            if state == "pending" {
                XCTAssertTrue(app.staticTexts["결과를 확인하고 있다"].exists)
                XCTAssertTrue(mine.label.contains("금액 확인 중"))
                XCTAssertFalse(mine.label.contains("받음"))
            } else {
                for seat in 0..<3 { XCTAssertTrue(element(app, "group.result.row.\(seat)").label.contains("변동 없음")) }
            }
            XCTAssertTrue(element(app, "group.result.row.3").label.contains("돈 없음"))
            XCTAssertTrue(app.windows.firstMatch.frame.contains(app.buttons["group.result.return"].frame))
            capture(app, "group-match-result-\(state)-ax5")
            app.terminate()
        }
    }
}
