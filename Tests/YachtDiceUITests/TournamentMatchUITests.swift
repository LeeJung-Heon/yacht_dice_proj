import XCTest

final class TournamentMatchUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func launch(_ game: String, _ stage: String, large: Bool = false, paused: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeAccount", "나#0001", "-fakeWallet",
                               "-fakeTournamentMatch", game, stage, "-tournamentReduceMotion", "-archeryReduceMotion",
                               "-UIPreferredContentSizeCategoryName",
                               large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
        if paused { app.launchArguments += ["-tournamentMatchPaused"] }
        app.launch()
        return app
    }

    @MainActor private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }

    @MainActor func test_세_게임의_준결승과_결승_머리띠() {
        for game in ["archery", "omok", "alkkagi"] {
            for (stage, label) in [("semiA", "준결승 A, 상금 40만 원"), ("semiB", "준결승 B, 상금 40만 원"), ("final", "결승, 상금 40만 원")] {
                let app = launch(game, stage)
                let band = element(app, "tournament.band")
                XCTAssertTrue(band.waitForExistence(timeout: 8))
                XCTAssertEqual(band.label, label)
                XCTAssertTrue(element(app, "players.seat.0").label.contains("보유금 125만 원"))
                XCTAssertTrue(element(app, "players.seat.1").label.contains("보유금 30만 원"))
                XCTAssertFalse(element(app, "spectator.banner").exists)
                if stage == "final" { XCTAssertTrue(element(app, "reaction.badge.3").exists) }
                if stage != "semiB" { capture(app, "match-\(game)-\(stage)-l") }
                app.terminate()
            }
        }
    }

    @MainActor func test_대진_판에서_계속_두거나_기권하고_나간다() {
        for game in ["archery", "omok", "alkkagi"] {
            let app = launch(game, "final")
            let back = app.buttons["header.menu"]
            XCTAssertTrue(back.waitForExistence(timeout: 8))
            back.tap()
            XCTAssertTrue(element(app, "tournament.leave.popup").waitForExistence(timeout: 3))
            capture(app, "leave-\(game)")
            // 모달 속성은 VoiceOver 탐색을 제한하고, 덮개는 뒤 판의 터치를 막는다.
            XCTAssertTrue(app.alerts.containing(.button, identifier: "tournament.leave.stay").firstMatch.exists)
            // XCTest는 숨긴 SwiftUI 단추도 조회하므로 실제 조작 불가 상태를 확인한다.
            XCTAssertFalse(back.isEnabled)
            app.buttons["tournament.leave.stay"].tap()
            XCTAssertTrue(element(app, "tournament.band").exists)
            XCTAssertTrue(back.waitForExistence(timeout: 3))
            XCTAssertTrue(back.isEnabled)
            back.tap()
            app.buttons["tournament.leave.confirm"].tap()
            // AX5의 아래쪽 게임 타일은 아직 생성되지 않을 수 있으므로 허브 상단으로 복귀를 확인한다.
            XCTAssertTrue(app.buttons["hub.profile"].waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    @MainActor func test_관전은_판을_조작하지_못하고_작은_반응만_보낸다() {
        for game in ["archery", "omok", "alkkagi"] {
            for large in [false, true] {
                let app = launch(game, "spectate", large: large)
                let band = element(app, "tournament.band")
                XCTAssertTrue(band.waitForExistence(timeout: 8))
                XCTAssertEqual(band.label, "결승, 상금 40만 원")
                XCTAssertTrue(element(app, "spectator.banner").exists)
                let leave = app.buttons["tournament.match.leave"]
                XCTAssertTrue(leave.isHittable)
                XCTAssertEqual(leave.label, "대기실로")
                let boardID = game == "archery" ? "archery.field" : "\(game).board"
                for id in ["tournament.band", "spectator.banner", "players.seat.0", "players.seat.1", boardID] {
                    XCTAssertTrue(app.windows.firstMatch.frame.insetBy(dx: -1, dy: -1).contains(element(app, id).frame), id)
                }
                XCTAssertGreaterThan(element(app, boardID).frame.height, 200)

                if game == "archery" {
                    XCTAssertFalse(element(app, "archery.bow").exists)
                    XCTAssertFalse(element(app, "archery.target").exists)
                } else if game == "omok" {
                    let count = element(app, "header.status").label
                    element(app, "omok.board").coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.3)).tap()
                    XCTAssertFalse(app.buttons["omok.place"].exists)
                    XCTAssertEqual(element(app, "header.status").label, count)
                    XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+열 · [0-9]+행")).firstMatch.exists)
                } else {
                    let board = element(app, "alkkagi.board")
                    let before = board.value as? String
                    let count = element(app, "tournament.preview.moves").value as? String
                    let start = board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1 - 3.4 / 16.8))
                    start.press(forDuration: 0.15, thenDragTo: board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1 - 1.4 / 16.8)))
                    board.rotate(.pi / 2, withVelocity: 2)
                    XCTAssertEqual(board.value as? String, before)
                    XCTAssertEqual(element(app, "tournament.preview.moves").value as? String, count)
                    XCTAssertFalse(app.buttons["alkkagi.placeDone"].exists)
                    XCTAssertFalse(app.buttons["alkkagi.nextRound"].exists)
                }
                app.buttons["spectator.react"].tap()
                XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
                app.typeText("👏")
                for seat in [2, 3] {
                    let badge = element(app, "reaction.badge.\(seat)")
                    XCTAssertTrue(badge.waitForExistence(timeout: 3))
                    XCTAssertLessThanOrEqual(badge.frame.width, 40)
                    XCTAssertLessThanOrEqual(badge.frame.height, 40)
                    XCTAssertTrue(app.windows.firstMatch.frame.contains(badge.frame))
                }
                XCTAssertFalse(element(app, "reaction.burst").exists)
                capture(app, "match-\(game)-spectate-\(large ? "ax5" : "l")")
                leave.tap()
                // 큰 글자의 허브에서는 아래 게임 타일이 지연 생성되므로 위쪽 계정 단추로 복귀를 확인한다.
                XCTAssertTrue(app.buttons["hub.profile"].waitForExistence(timeout: 5))
                app.terminate()
            }
        }
    }

    @MainActor func test_관전_중에도_컴퓨터끼리_판을_이어_둔다() {
        for game in ["archery", "omok", "alkkagi"] {
            let app = launch(game, "spectate", paused: false)
            let count = element(app, "tournament.preview.moves")
            XCTAssertTrue(count.waitForExistence(timeout: 8))
            let start = Int(count.value as? String ?? "") ?? -1
            let advanced = NSPredicate { _, _ in (Int(count.value as? String ?? "") ?? -1) >= start + 2 }
            XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: advanced, evaluatedWith: nil)], timeout: 30), .completed)
            XCTAssertTrue(element(app, "spectator.banner").exists)
            app.terminate()
        }
    }
}
