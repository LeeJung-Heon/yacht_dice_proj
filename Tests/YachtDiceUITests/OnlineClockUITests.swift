import XCTest

final class OnlineClockUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }
    private let games = ["yacht", "omok", "cuppong", "alkkagi", "archery"]

    @MainActor
    private func open(_ game: String, scenario: String = "turn", large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-noGameCenter", "-noPush", "-resetMatch", "-fakeOnlineClock", game,
                               "-fakeClockScenario", scenario]
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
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
    @MainActor private func contained(_ child: XCUIElement, in parent: XCUIElement) {
        if parent.identifier.hasPrefix("players.seat.") {
            XCTAssertEqual(XCUIApplication().descendants(matching: .any).matching(identifier: parent.identifier).count, 1)
        }
        if !parent.frame.insetBy(dx: -1, dy: -1).contains(child.frame) { print(XCUIApplication().debugDescription) }
        XCTAssertTrue(parent.frame.insetBy(dx: -1, dy: -1).contains(child.frame), "\(child.identifier): \(child.frame) / \(parent.frame)")
    }

    @MainActor func test_온라인_머리에_지금_판돈이_있다() {
        for game in games {
            let app = open(game)
            let stake = element(app, "match.stake")
            XCTAssertTrue(stake.waitForExistence(timeout: 8), game)
            XCTAssertTrue(stake.label.contains("판돈"), stake.label)
            app.terminate()
        }
    }

    @MainActor func test_온라인_명패에서_내_돈과_상대_돈을_읽는다() {
        for game in games {
            let app = open(game)
            let mine = element(app, "players.seat.0")
            XCTAssertTrue(mine.waitForExistence(timeout: 10), game)
            XCTAssertTrue(mine.label.contains("보유금 125만 원"), mine.label)
            XCTAssertTrue(element(app, "players.seat.1").label.contains("보유금 30만 원"), game)
            app.terminate()
        }
    }

    @MainActor func test_다섯_게임의_내_고리와_서버_시간초과_결과() {
        for game in games {
            let app = open(game, scenario: "timeout")
            let ring = element(app, "clock.turn.0")
            XCTAssertTrue(ring.waitForExistence(timeout: 8), game)
            XCTAssertFalse(element(app, "clock.turn.1").exists)
            XCTAssertTrue((ring.value as? String)?.hasSuffix("초") == true)
            capture(app, "clock-\(game)-turn")
            let reason = app.staticTexts["result.reason"]
            XCTAssertTrue(reason.waitForExistence(timeout: 15), game)
            XCTAssertEqual(reason.label, "시간 초과로 졌다")
            XCTAssertFalse(element(app, "clock.turn.0").exists)
            if game == "yacht" {
                XCTAssertFalse(app.buttons["action.newGame"].exists)
                XCTAssertTrue(element(app, "result.rank.0").label.contains("상대"))
            }
            if game == "cuppong" {
                XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "컵 사진을 동기화하지 못")).firstMatch.exists)
            }
            capture(app, "clock-\(game)-timeout")
            app.terminate()
        }
    }
    @MainActor func test_다섯_게임의_상대_남은_몫은_명패_안에_있다() {
        for game in games {
            let app = open(game, scenario: "away")
            let badge = element(app, "clock.away.1")
            XCTAssertTrue(badge.waitForExistence(timeout: 8), game)
            XCTAssertFalse(element(app, "clock.turn.1").exists)
            XCTAssertTrue(badge.label.contains("0:"), badge.label)
            contained(badge, in: element(app, "players.seat.1"))
            capture(app, "clock-\(game)-away")
            app.terminate()
        }
    }
    @MainActor func test_마지막_10초_고리는_글자_없이_강조된다() {
        let app = open("omok")
        let ring = element(app, "clock.turn.0")
        XCTAssertTrue(ring.waitForExistence(timeout: 8))
        let urgent = NSPredicate { _, _ in
            guard let value = ring.value as? String, let seconds = Int(value.replacingOccurrences(of: "초", with: "")) else { return false }
            return seconds > 0 && seconds <= 10
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: urgent, object: nil)], timeout: 25), .completed)
        capture(app, "clock-omok-urgent")
        app.terminate()
    }

    @MainActor func test_상대_차례의_고리와_가위바위보_전_무효() {
        let app = open("omok", scenario: "opponent")
        XCTAssertTrue(element(app, "clock.turn.1").waitForExistence(timeout: 8))
        XCTAssertFalse(element(app, "clock.turn.0").exists)
        capture(app, "clock-omok-opponent"); app.terminate()
        for game in games {
            let void = open(game, scenario: "void")
            let reason = void.staticTexts["result.reason"]
            XCTAssertTrue(reason.waitForExistence(timeout: 15), game)
            XCTAssertEqual(reason.label, "무효가 된 경기다")
            let resultID = game == "yacht" ? "result.title" : "\(game).result"
            XCTAssertTrue(element(void, resultID).label.contains("무효"))
            XCTAssertFalse(void.buttons["opening.hand.rock"].exists)
            if game == "yacht" { XCTAssertFalse(element(void, "result.rank.0").exists) }
            capture(void, "clock-\(game)-void")
            void.terminate()
        }
    }
    @MainActor func test_가장_큰_글자의_고리와_몫은_다섯_명패_안에_있다() {
        for game in games {
            for scenario in ["turn", "away"] {
                let app = open(game, scenario: scenario, large: true)
                let seat = scenario == "turn" ? 0 : 1
                let clock = element(app, "clock.\(scenario).\(seat)")
                XCTAssertTrue(clock.waitForExistence(timeout: 8), game)
                contained(clock, in: element(app, "players.seat.\(seat)"))
                contained(element(app, "players.seat.\(seat)"), in: app)
                capture(app, "clock-\(game)-\(scenario)-ax5")
                app.terminate()
            }
        }
    }
}
