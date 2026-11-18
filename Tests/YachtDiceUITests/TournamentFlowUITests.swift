import XCTest

/// 고정 대기실(-fakeRoom tournament: 나 0·상대 1·컴퓨터 2)에서 시작해 고정 토너먼트 흐름(-fakeTournamentFlow)을 끝까지 탄다.
final class TournamentFlowUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func launch(_ flow: String? = nil, reduced: Bool = true, large: Bool = false, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeAccount", "나#0001", "-fakeWallet",
                               "-fakeRoom", "tournament", "-instantComputer", "-archeryReduceMotion",
                               "-UIPreferredContentSizeCategoryName", large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
        if reduced { app.launchArguments += ["-tournamentReduceMotion"] }
        if let flow { app.launchArguments += ["-fakeTournamentFlow", flow] }
        app.launchArguments += extra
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

    @MainActor func test_무효면_오지_않은_참가자와_돌려받은_내_판돈을_보인다() {
        for large in [false, true] {
            let app = launch("voidRefunded", large: large)
            start(app)
            XCTAssertTrue(element(app, "tournament.void").waitForExistence(timeout: 15))
            capture(app, "tournament-void-\(large ? "ax5" : "l")")
            let reason = element(app, "tournament.void.reason")
            XCTAssertTrue(reason.label.contains("나#0001"))
            XCTAssertTrue(reason.label.contains("컴퓨터"))
            XCTAssertEqual(element(app, "tournament.pot").label, "10만 원")
            let leave = app.buttons["tournament.void.leave"]
            if !leave.isHittable { app.swipeUp() }
            XCTAssertTrue(leave.isHittable)
            leave.tap()
            XCTAssertTrue(element(app, "room.title").waitForExistence(timeout: 8))
            app.terminate()
        }
    }

    @MainActor func test_컴퓨터가_우승하면_결승에서_진_사람이_상금을_받았다고_보인다() {
        for (flow, person) in [("paidToMe", "내가"), ("paidToOther", "상대#0007")] {
            for large in [false, true] {
                let app = launch(flow, large: large)
                start(app)
                let note = element(app, "tournament.money.note")
                XCTAssertTrue(note.waitForExistence(timeout: 15))
                capture(app, "tournament-paid-to-loser-\(flow)-\(large ? "ax5" : "l")")
                XCTAssertTrue(note.label.contains("컴퓨터가 우승"))
                XCTAssertTrue(note.label.contains("결승에서 진"))
                XCTAssertTrue(note.label.contains(person))
                XCTAssertEqual(element(app, "tournament.pot").label, "20만 원")
                let leave = app.buttons["tournament.continue"]
                if !leave.isHittable { app.swipeUp() }
                leave.tap()
                XCTAssertTrue(element(app, "room.title").waitForExistence(timeout: 8))
                app.terminate()
            }
        }
    }

    @MainActor func test_관전하던_결승이_끝나면_우승_화면을_보고_나간다() {
        for large in [false, true] {
            let app = launch("spectatorChampion", large: large)
            start(app)
            let watch = app.buttons["tournament.watch"]
            XCTAssertTrue(watch.waitForExistence(timeout: 15))
            watch.tap()
            XCTAssertTrue(element(app, "spectator.banner").waitForExistence(timeout: 8))
            let champion = element(app, "tournament.champion")
            XCTAssertTrue(champion.waitForExistence(timeout: 15))
            XCTAssertEqual(champion.label, "우승, 컴퓨터 (보통)")
            XCTAssertTrue(element(app, "tournament.money.note").label.contains("상대#0007"))
            capture(app, "tournament-spectator-champion-\(large ? "ax5" : "l")")
            app.buttons["tournament.continue"].tap()
            XCTAssertTrue(element(app, "room.title").waitForExistence(timeout: 8))
            app.terminate()
        }
    }

    /// 빈 좌석 3을 컴퓨터(보통)로 채우고 방장이 시작 확인 팝업까지 거쳐 시작한다.
    @MainActor private func start(_ app: XCUIApplication) {
        let bot = app.buttons["room.seat.3.bot"]
        XCTAssertTrue(bot.waitForExistence(timeout: 8))
        bot.tap()
        let normal = app.buttons["room.bot.normal"]
        XCTAssertTrue(normal.waitForExistence(timeout: 5))
        normal.tap()
        let start = app.buttons["room.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        let enabled = expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: start)
        wait(for: [enabled], timeout: 5)
        start.tap()
        let confirm = app.buttons["room.tournament.confirm.start"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
    }

    /// 동작 줄이기면 추첨이 2초 안에 끝나 칸을 보기 전에 판이 열리므로, 이 시험만 추첨 연출을 끝까지 보인다.
    @MainActor func test_방장이_시작하면_추첨_뒤_준결승_판이_머리띠와_함께_열린다() {
        let app = launch(reduced: false)
        start(app)
        XCTAssertTrue(element(app, "tournament.screen").waitForExistence(timeout: 8))
        XCTAssertTrue(element(app, "tournament.slot.0").waitForExistence(timeout: 5))
        let band = element(app, "tournament.band")
        XCTAssertTrue(band.waitForExistence(timeout: 25))
        XCTAssertEqual(band.label, "준결승 B, 상금 20만 원")
        XCTAssertFalse(element(app, "spectator.banner").exists)
    }

    @MainActor func test_준결승에서_지면_결승_보기로_관전한다() {
        let app = launch("eliminated")
        start(app)
        XCTAssertTrue(element(app, "tournament.eliminated").waitForExistence(timeout: 15))
        XCTAssertFalse(element(app, "tournament.semi.A").exists, "탈락 팝업 뒤 대진표가 읽힌다")
        app.buttons["tournament.watch"].tap()
        XCTAssertTrue(element(app, "spectator.banner").waitForExistence(timeout: 15))
        let react = app.buttons["spectator.react"]
        XCTAssertTrue(react.isEnabled)
        react.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        app.typeText("👏")
        XCTAssertFalse(react.isEnabled)
        XCTAssertTrue(element(app, "spectator.cooldown").label.contains("초 뒤에 다시 보낼 수 있다"))
        let ready = expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: react)
        wait(for: [ready], timeout: 5)
        XCTAssertEqual(element(app, "tournament.band").label, "결승, 상금 20만 원")
        XCTAssertTrue(element(app, "archery.field").waitForExistence(timeout: 10))
        XCTAssertEqual(element(app, "archery.field").value as? String, "dusk")
        let leave = app.buttons["tournament.match.leave"]
        XCTAssertTrue(leave.isHittable)
        leave.tap()
        XCTAssertTrue(element(app, "room.title").waitForExistence(timeout: 8))
    }

    @MainActor func test_관전_로딩이_끝나도_반응_입력을_유지한다() {
        for venue in ["dusk", "snow", "coast"] {
            let app = launch("eliminated", extra: ["-archeryLoadDelay", "15000", "-fakeArcheryVenue", venue])
            start(app)
            XCTAssertTrue(app.buttons["tournament.watch"].waitForExistence(timeout: 15))
            app.buttons["tournament.watch"].tap()
            let cover = element(app, "archery.loading")
            XCTAssertTrue(cover.waitForExistence(timeout: 8))
            let react = app.buttons["spectator.react"]
            XCTAssertTrue(react.isHittable)
            react.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
            XCTAssertTrue(cover.exists, "로딩 중 입력을 열어야 한다")
            XCTAssertTrue(cover.waitForNonExistence(timeout: 20))
            XCTAssertEqual(element(app, "archery.field").value as? String, venue)
            XCTAssertTrue(app.keyboards.firstMatch.exists, "로딩 완료 후에도 입력 초점을 유지해야 한다")
            capture(app, "spectator-loading-ready-keyboard-\(venue)")
            app.typeText("👏")
            XCTAssertFalse(react.isEnabled)
            capture(app, "spectator-field-ready-\(venue)")
            app.terminate()
        }
    }

    @MainActor func test_준결승을_이기고_기다리는_동안_대기실로_나갔다가_돌아온다() {
        let app = launch("waiting")
        start(app)
        XCTAssertTrue(element(app, "tournament.waiting").waitForExistence(timeout: 15))
        XCTAssertTrue(element(app, "tournament.toRoom.note").exists)
        app.buttons["tournament.toRoom"].tap()
        XCTAssertTrue(element(app, "room.title").waitForExistence(timeout: 8))
        let rejoin = app.buttons["room.rejoin"]
        XCTAssertTrue(rejoin.waitForExistence(timeout: 8))
        rejoin.tap()
        XCTAssertTrue(element(app, "tournament.waiting").waitForExistence(timeout: 8), "대기실에서 토너먼트로 돌아오지 못했다")
    }

    @MainActor func test_둘_다_없어_떨어지면_탈락_안내를_보이고_대진표로_간다() {
        let app = launch("bothOut")
        start(app)
        let notice = element(app, "tournament.eliminated")
        XCTAssertTrue(notice.waitForExistence(timeout: 15))
        XCTAssertTrue(notice.label.contains("둘 다 떨어졌다"), notice.label)
        app.buttons["tournament.watch"].tap()
        XCTAssertTrue(element(app, "tournament.slot.0").waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "tournament.eliminated").exists)
    }

    @MainActor func test_대진_판을_읽지_못하면_판으로로_다시_연다() {
        let app = launch(extra: ["-fakeTournamentMatchFailures", "3"])
        start(app)
        let retry = app.buttons["tournament.match.retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["🪙 20만 원"].exists, "판돈 있는 토너먼트의 상금 줄이 없다")
        retry.tap()
        XCTAssertTrue(element(app, "tournament.band").waitForExistence(timeout: 15))
    }

    @MainActor func test_사람이_하나뿐인_토너먼트는_돈_줄과_돌려받았다는_말이_없다() {
        let app = launch("solo", extra: ["-fakeTournamentMatchFailures", "99"])
        start(app)
        XCTAssertTrue(app.buttons["tournament.match.retry"].waitForExistence(timeout: 20))
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '🪙'")).count, 0, "판돈 없는 토너먼트에 돈 줄이 보인다")
        app.terminate()
        let void = launch("soloVoid")
        start(void)
        let notice = element(void, "tournament.void")
        XCTAssertTrue(notice.waitForExistence(timeout: 15))
        XCTAssertEqual(notice.label, "토너먼트가 무효가 되었다")
    }

    @MainActor func test_우승하면_상금을_보고_대기실로_돌아온다() {
        let app = launch("champion")
        start(app)
        let champion = element(app, "tournament.champion")
        XCTAssertTrue(champion.waitForExistence(timeout: 15))
        XCTAssertEqual(champion.value as? String, "우승했다")
        XCTAssertEqual(element(app, "tournament.pot").label, "20만 원")
        app.buttons["tournament.continue"].tap()
        XCTAssertTrue(element(app, "room.title").waitForExistence(timeout: 8))
    }
}
