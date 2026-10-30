import XCTest

/// 서버에 쓰지 않는 P18c 연출. 전달받은 대진 순서와 단계별 화면을 검증한다.
final class TournamentUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ stage: String, large: Bool = false, reduced: Bool = false, mine: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeAccount", "나#0001", "-fakeWallet",
                               "-fakeTournament", stage, "-UIPreferredContentSizeCategoryName",
                               large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
        if reduced { app.launchArguments += ["-tournamentReduceMotion"] }
        if mine { app.launchArguments += ["-tournamentChampionMe"] }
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

    @MainActor func test_우승자는_상금을_받고_완료_단추로_돌아간다() {
        for large in [false, true] {
            let app = launch("champion", large: large)
            let champion = element(app, "tournament.champion")
            XCTAssertTrue(champion.waitForExistence(timeout: 8))
            XCTAssertEqual(champion.label, "우승, 주사위#0042")
            let pot = element(app, "tournament.pot")
            let paid = NSPredicate { _, _ in pot.exists && pot.label == "40만 원" }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: paid, object: nil)], timeout: 6), .completed)
            let done = app.buttons["tournament.continue"]
            if !done.isHittable { app.swipeUp() }
            XCTAssertTrue(done.isHittable)
            XCTAssertTrue(onScreen(app, done))
            capture(app, "tournament-champion\(large ? "-ax5" : "")")
            done.tap()
            XCTAssertTrue(app.buttons["hub.yacht"].waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    @MainActor func test_관전_반응은_두_프로필_옆에_작게_뜬다() {
        for large in [false, true] {
            let app = launch("spectator", large: large)
            XCTAssertTrue(element(app, "spectator.banner").waitForExistence(timeout: 8))
            let react = app.buttons["spectator.react"]
            XCTAssertTrue(react.isHittable)
            react.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
            app.typeText("👏")
            for seat in [0, 2] {
                let badge = element(app, "reaction.badge.\(seat)")
                XCTAssertTrue(badge.waitForExistence(timeout: 5))
                XCTAssertLessThanOrEqual(badge.frame.width, 40)
                XCTAssertLessThanOrEqual(badge.frame.height, 40)
                XCTAssertTrue(onScreen(app, badge))
            }
            XCTAssertFalse(element(app, "reaction.burst").exists)
            capture(app, "tournament-spectator\(large ? "-ax5" : "")")
            app.terminate()
        }
    }

    @MainActor func test_동작_줄이기의_우승_금액은_최종액으로_나타난다() {
        let app = launch("champion", large: true, reduced: true)
        let pot = element(app, "tournament.pot")
        XCTAssertTrue(pot.waitForExistence(timeout: 8))
        XCTAssertEqual(pot.label, "40만 원")
        XCTAssertFalse(element(app, "tournament.coins").exists)
        capture(app, "tournament-champion-reduce-motion")
    }

    @MainActor func test_내가_우승하면_우승했다라고_보인다() {
        let app = launch("champion", large: true, reduced: true, mine: true)
        let champion = element(app, "tournament.champion")
        XCTAssertTrue(champion.waitForExistence(timeout: 8))
        XCTAssertEqual(champion.label, "우승, 나#0001")
        XCTAssertEqual(champion.value as? String, "우승했다")
        capture(app, "tournament-champion-me-ax5")
    }

    @MainActor private func assertMoneyState(_ mode: String, note: String?, amount: String?, champion: String?) {
        for large in [false, true] {
            let app = launch("champion-\(mode)", large: large)
            let done = app.buttons["tournament.continue"]
            XCTAssertTrue(done.waitForExistence(timeout: 8))
            // 돈을 확인하거나 돌려주는 화면에서는 우승자에게 동전을 보내지 않는다.
            XCTAssertFalse(element(app, "tournament.coins").exists)
            let moneyNote = element(app, "tournament.money.note")
            let pot = element(app, "tournament.pot")
            if let note { XCTAssertEqual(moneyNote.label, note) }
            else { XCTAssertFalse(moneyNote.exists) }
            if let amount { XCTAssertEqual(pot.label, amount) }
            else { XCTAssertFalse(pot.exists) }
            if let champion {
                XCTAssertEqual(element(app, "tournament.champion").label, champion)
                XCTAssertTrue(onScreen(app, element(app, "tournament.champion")))
            }
            else { XCTAssertFalse(element(app, "tournament.champion").exists) }
            capture(app, "tournament-champion-\(mode)\(large ? "-ax5" : "")")
            XCTAssertTrue(done.isHittable)
            XCTAssertTrue(onScreen(app, done))
            for child in [moneyNote, pot] where child.exists {
                XCTAssertTrue(onScreen(app, child), "돈 설명과 금액을 잘리지 않게 읽을 수 있어야 한다")
            }
            app.terminate()
        }
    }

    @MainActor func test_컴퓨터가_우승해도_돈을_받는_사람을_따로_보인다() {
        assertMoneyState("bot", note: "컴퓨터가 우승했다. 결승에서 진 주사위#0042이 상금을 받았다",
                         amount: "30만 원", champion: "우승, 컴퓨터 (보통)")
    }

    @MainActor func test_컴퓨터_우승의_사람_수령자가_나면_내가_받았다고_보인다() {
        let app = launch("champion-bot", large: true, reduced: true, mine: true)
        let note = element(app, "tournament.money.note")
        XCTAssertTrue(note.waitForExistence(timeout: 8))
        XCTAssertEqual(note.label, "컴퓨터가 우승했다. 결승에서 진 내가 상금을 받았다")
        XCTAssertEqual(element(app, "tournament.champion").label, "우승, 컴퓨터 (보통)")
        XCTAssertEqual(element(app, "tournament.pot").label, "30만 원")
        XCTAssertFalse(element(app, "tournament.coins").exists)
        capture(app, "tournament-champion-bot-me-ax5")
        for child in [note, element(app, "tournament.pot"), app.buttons["tournament.continue"]] {
            XCTAssertTrue(onScreen(app, child))
        }
    }

    @MainActor func test_무효면_우승자_없이_내_판돈을_돌려받았다고_보인다() {
        assertMoneyState("void", note: "무효가 된 토너먼트다. 판돈을 모두 돌려받았다",
                         amount: "10만 원", champion: nil)
    }

    @MainActor func test_정산_확인_중에는_금액_대신_확인_문구를_보인다() {
        assertMoneyState("pending", note: nil, amount: "결과를 확인하고 있다", champion: "우승, 주사위#0042")
    }

    @MainActor func test_사람이_하나면_돈_줄을_숨긴다() {
        assertMoneyState("free", note: nil, amount: nil, champion: "우승, 나#0001")
    }

    @MainActor func test_다툼이면_환불과_관리자_확인을_보인다() {
        assertMoneyState("dispute", note: "결과가 맞지 않아 판돈을 돌려받았다. 관리자가 확인한다",
                         amount: "10만 원", champion: nil)
    }

    @MainActor func test_준결승을_이기면_다른_경기를_기다린다() {
        for large in [false, true] {
            let app = launch("waiting", large: large, reduced: large)
            let waiting = element(app, "tournament.waiting")
            XCTAssertTrue(waiting.waitForExistence(timeout: 8))
            XCTAssertEqual(waiting.label, "준결승을 이겼다")
            XCTAssertTrue(element(app, "tournament.semi.A").label.contains("진행 중"))
            XCTAssertTrue(element(app, "tournament.semi.B").label.contains("나#0001 이김"))
            XCTAssertEqual(element(app, "tournament.slot.2").value as? String, "이김")
            let help = app.staticTexts["다른 준결승이 끝나면 결승이 열린다"]
            XCTAssertTrue(help.exists)
            for child in [waiting, help, element(app, "tournament.semi.A"), element(app, "tournament.semi.B"), element(app, "tournament.final")] {
                XCTAssertTrue(onScreen(app, child))
            }
            XCTAssertFalse(app.buttons["tournament.continue"].exists)
            XCTAssertFalse(app.buttons["tournament.watch"].exists)
            capture(app, "tournament-waiting\(large ? "-ax5" : "")")
            app.terminate()
        }
    }

    /// 덮개가 화면 전체를 덮으므로 카드 밖 화면 구석을 눌러도 덮개가 받아 "대기실로"처럼 닫힌다.
    @MainActor func test_탈락_팝업의_덮개는_화면_구석까지_덮는다() {
        let app = launch("eliminated", reduced: true)
        let popup = element(app, "tournament.eliminated")
        XCTAssertTrue(popup.waitForExistence(timeout: 8))
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.1)).tap()
        XCTAssertTrue(popup.waitForNonExistence(timeout: 5), "화면 구석을 눌렀는데 덮개가 받지 않았다")
        XCTAssertFalse(element(app, "tournament.screen").exists)
    }

    @MainActor func test_탈락_팝업은_전체를_덮고_관전을_고를_수_있다() {
        for large in [false, true] {
            let app = launch("eliminated", large: large, reduced: large)
            let popup = element(app, "tournament.eliminated")
            XCTAssertTrue(popup.waitForExistence(timeout: 8))
            XCTAssertTrue(popup.label.contains("준결승에서 졌다"))
            XCTAssertTrue(popup.label.contains("주사위#0042이 결승에 올라간다. 결승을 지켜보며 반응을 보낼 수 있다."))
            XCTAssertFalse(popup.label.contains("판돈"))
            let watch = app.buttons["tournament.watch"]
            let leave = app.buttons["tournament.leave"]
            XCTAssertEqual(watch.label, "결승 보기")
            XCTAssertEqual(leave.label, "대기실로")
            for child in [popup, watch, leave] { XCTAssertTrue(onScreen(app, child)) }
            XCTAssertTrue(watch.isHittable)
            XCTAssertTrue(leave.isHittable)
            // 18b부터 전체 화면 덮개는 장식이라 "닫기" 단추로 읽지 않는다. 덮는 동안 뒤 대진표도 읽히지 않는다.
            XCTAssertFalse(app.buttons["닫기"].exists, "장식 덮개가 닫기 단추로 중복해서 읽힌다")
            XCTAssertFalse(element(app, "tournament.semi.A").exists, "덮개 뒤 대진표가 읽힌다")
            capture(app, "tournament-eliminated\(large ? "-ax5" : "")")
            watch.tap()
            XCTAssertTrue(element(app, "spectator.banner").waitForExistence(timeout: 5))
            XCTAssertFalse(popup.exists)
            XCTAssertTrue(app.buttons["spectator.react"].isHittable)
            app.terminate()
        }
    }

    @MainActor func test_탈락_팝업에서_대기실로를_누르면_미리보기를_닫는다() {
        let app = launch("eliminated")
        let leave = app.buttons["tournament.leave"]
        XCTAssertTrue(leave.waitForExistence(timeout: 8))
        leave.tap()
        XCTAssertTrue(app.buttons["hub.yacht"].waitForExistence(timeout: 5))
    }
}
