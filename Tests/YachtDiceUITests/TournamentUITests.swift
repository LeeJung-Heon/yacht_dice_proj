import XCTest

/// 서버에 쓰지 않는 P18c 연출. 전달받은 대진 순서와 단계별 화면을 검증한다.
final class TournamentUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ stage: String, large: Bool = false, reduced: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeAccount", "나#0001", "-fakeWallet",
                               "-fakeTournament", stage, "-UIPreferredContentSizeCategoryName",
                               large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
        if reduced { app.launchArguments += ["-tournamentReduceMotion"] }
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

    private func onScreen(_ app: XCUIApplication, _ child: XCUIElement) -> Bool {
        app.windows.firstMatch.frame.insetBy(dx: -1, dy: -1).contains(child.frame)
    }

    @MainActor func test_추첨은_전달받은_순서대로_네_칸을_채우고_준결승으로_간다() {
        for large in [false, true] {
            let app = launch("draw", large: large)
            XCTAssertTrue(element(app, "tournament.screen").waitForExistence(timeout: 8))
            capture(app, "tournament-draw\(large ? "-ax5" : "")")
            let semi = element(app, "tournament.semi.A")
            let finished = NSPredicate { _, _ in semi.exists && semi.label.contains("진행 중") }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: finished, object: nil)], timeout: 15), .completed)
            for (index, name) in ["상대#0007", "컴퓨터 (보통)", "나#0001", "주사위#0042"].enumerated() {
                XCTAssertEqual(element(app, "tournament.slot.\(index)").label, "칸 \(index + 1), \(name)")
            }
            app.terminate()
        }
    }

    @MainActor func test_준결승과_진출과_결승의_상자가_화면_안에_있다() {
        for large in [false, true] {
            for stage in ["semifinals", "advance", "final"] {
                let app = launch(stage, large: large)
                let final = element(app, "tournament.final")
                XCTAssertTrue(final.waitForExistence(timeout: 8))
                for id in ["tournament.semi.A", "tournament.semi.B", "tournament.final"] {
                    XCTAssertTrue(onScreen(app, element(app, id)), "\(stage): \(id)")
                }
                if stage == "semifinals" {
                    XCTAssertTrue(element(app, "tournament.semi.A").label.contains("진행 중"))
                    XCTAssertTrue(element(app, "tournament.semi.B").label.contains("진행 중"))
                } else {
                    let advanced = NSPredicate { _, _ in final.label.contains("컴퓨터 (보통)") && final.label.contains("주사위#0042") }
                    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: advanced, object: nil)], timeout: 6), .completed)
                }
                capture(app, "tournament-\(stage)\(large ? "-ax5" : "")")
                app.terminate()
            }
        }
    }

    @MainActor func test_동작_줄이기에서도_대진을_모두_뽑는다() {
        let app = launch("draw", large: true, reduced: true)
        let semi = element(app, "tournament.semi.B")
        let finished = NSPredicate { _, _ in semi.exists && semi.label.contains("진행 중") }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: finished, object: nil)], timeout: 12), .completed)
        XCTAssertEqual(element(app, "tournament.slot.3").label, "칸 4, 주사위#0042")
        capture(app, "tournament-reduce-motion")
    }
}
