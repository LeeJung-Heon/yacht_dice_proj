import XCTest

/// 실제 온라인 화면과 긴 이름 고정 장면을 두 기기·두 글자 크기에서 확인한다.
final class P22ScreenLayoutUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func item(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "p22-" + name; shot.lifetime = .keepAlways; add(shot)
    }

    @MainActor private func reveal(_ app: XCUIApplication, _ child: XCUIElement, horizontal: Bool = false) {
        let scroll = app.scrollViews.firstMatch
        let screen = scroll.frame.intersection(app.windows.firstMatch.frame).insetBy(dx: 1, dy: 8)
        for _ in 0..<16 {
            if child.exists && screen.contains(child.frame) { return }
            guard scroll.exists else { return }
            if horizontal {
                let delta = child.frame.minX < screen.minX
                    ? min(140, screen.minX - child.frame.minX + 12)
                    : -min(140, child.frame.maxX - screen.maxX + 12)
                let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: delta, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.1)
            } else {
                let delta = child.frame.minY < screen.minY
                    ? min(140, screen.minY - child.frame.minY + 12)
                    : -min(140, child.frame.maxY - screen.maxY + 12)
                let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: delta)), withVelocity: .slow, thenHoldForDuration: 0.1)
            }
        }
    }

    @MainActor private func check(_ game: String, long: Bool = false) {
        for large in [false, true] {
            let app = XCUIApplication()
            var arguments = ["-resetMatch", "-noPush", "-noGameCenter", "-seotdaReduceMotion", "-snakesReduceMotion", "-matgoReduceMotion",
                             "-UIPreferredContentSizeCategoryName", large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
            let seats: [String]
            switch game {
            case "group":
                arguments += ["-fakeGroupMatch", "play"]
                seats = (0..<4).map { "players.seat.\($0)" }
            case "matgo":
                arguments += long ? ["-matgoFixture", "online-my-turn"] : ["-fakeMatgoOnline"]
                seats = ["matgo.me", "matgo.opponent"]
            case "seotda":
                arguments += long ? ["-seotdaFixture", "online-my-turn"] : ["-fakeSeotdaOnline"]
                seats = (0..<4).map { "seotda.seat.\($0)" }
            case "snakes":
                arguments += long ? ["-snakesFixture", "online-my-turn"] : ["-fakeSnakesOnline"]
                seats = (0..<4).map { "snakes.seat.\($0)" }
            default:
                arguments += ["-fakeOnlineClock", game]
                seats = ["players.seat.0", "players.seat.1"]
            }
            if long { arguments += ["-p22LongNames"] }
            app.launchArguments = arguments
            app.launch()
            if game == "snakes" && !long {
                XCTAssertTrue(app.buttons["snakes.intro.start"].waitForExistence(timeout: 10))
                app.buttons["snakes.intro.start"].tap()
            }
            let stake = item(app, "match.stake")
            XCTAssertTrue(stake.waitForExistence(timeout: 10))
            let screen = app.windows.firstMatch.frame.insetBy(dx: -1, dy: -1)
            XCTAssertTrue(screen.contains(stake.frame), stake.debugDescription)
            if game == "alkkagi" && large {
                let title = app.staticTexts["알까기"]
                let status = item(app, "header.status")
                let turn = item(app, "header.turn")
                XCTAssertGreaterThanOrEqual(status.frame.minY, title.frame.maxY, "큰 글자의 상태는 제목 아래에서 읽는다")
                XCTAssertFalse(status.frame.intersects(turn.frame))
                for label in [title, status, turn] { XCTAssertTrue(screen.contains(label.frame)) }
            }
            let suffix = "\(game)\(long ? "-long" : "")-\(large ? "ax5" : "l")"
            capture(app, suffix)
            for id in seats {
                let seat = item(app, id)
                XCTAssertTrue(seat.exists, id)
                if large && ["seotda", "group"].contains(game) { reveal(app, seat) }
                if large && long && game == "snakes" { reveal(app, seat, horizontal: true) }
                XCTAssertTrue(screen.contains(seat.frame), "\(id): \(seat.frame)")
                XCTAssertFalse(stake.frame.intersects(seat.frame), "판돈과 명패가 겹친다: \(id)")
                if long {
                    XCTAssertTrue((seat.label + (seat.value as? String ?? "")).contains("보유금"), seat.debugDescription)
                }
            }
            if game == "snakes" {
                let roll = app.buttons["snakes.roll"]
                XCTAssertTrue(roll.isHittable)
                for id in seats { XCTAssertFalse(item(app, id).frame.intersects(roll.frame)) }
            }
            if game == "yacht" && large {
                let roll = app.buttons["action.roll"]
                reveal(app, roll)
                XCTAssertTrue(roll.isHittable)
                XCTAssertTrue(screen.contains(roll.frame), "큰 글자에서도 주사위를 굴릴 수 있어야 한다")
                capture(app, suffix + "-controls")
            }
            if game == "matgo" && long && large {
                let viewport = app.scrollViews.firstMatch.frame.intersection(screen)
                XCTAssertGreaterThanOrEqual(viewport.height, 280, "명패가 패를 조작할 영역을 가린다")
                let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'matgo.hand.'")).firstMatch
                reveal(app, card)
                XCTAssertTrue(card.isHittable)
                capture(app, suffix + "-hand")
            }
            if large && ["seotda", "group"].contains(game) { capture(app, suffix + "-seats") }
            app.terminate()
        }
    }

    @MainActor func test_다섯_컴퓨터_게임에는_보유금과_판돈이_없다() {
        for game in ["yacht", "omok", "cuppong", "alkkagi", "archery"] {
            let app = XCUIApplication()
            app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-openingNoTimeout", "-openingComputerHand", "scissors"]
            app.launch()
            if game == "yacht" { app.openYachtMenu() }
            else {
                let tile = app.buttons["hub.\(game)"]
                XCTAssertTrue(tile.waitForExistence(timeout: 10))
                for _ in 0..<4 where !tile.isHittable { app.swipeUp() }
                tile.tap()
            }
            let prefix = game == "yacht" ? "menu.bot" : "menu.\(game).bot"
            let button = app.buttons[prefix]
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            button.tap()
            app.buttons[prefix + (game == "yacht" ? ".normal" : ".easy")].tap()
            app.finishOpening()
            XCTAssertTrue(item(app, "players.seat.0").waitForExistence(timeout: 10))
            XCTAssertFalse(item(app, "match.stake").exists)
            XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "보유금")).firstMatch.exists)
            XCTAssertFalse(app.buttons["reaction.button"].exists)
            app.terminate()
        }
    }

    @MainActor func test_요트_온라인() { check("yacht") }
    @MainActor func test_오목_온라인() { check("omok") }
    @MainActor func test_컵퐁_온라인() { check("cuppong") }
    @MainActor func test_알까기_온라인() { check("alkkagi") }
    @MainActor func test_활쏘기_온라인() { check("archery") }
    @MainActor func test_맞고_온라인() { check("matgo") }
    @MainActor func test_섯다_온라인() { check("seotda") }
    @MainActor func test_뱀주사위_온라인() { check("snakes") }
    @MainActor func test_요트_네_명패의_긴_이름과_큰_돈() { check("group", long: true) }
    @MainActor func test_맞고_명패의_긴_이름과_큰_돈() { check("matgo", long: true) }
    @MainActor func test_섯다_네_명패의_긴_이름과_큰_돈() { check("seotda", long: true) }
    @MainActor func test_뱀주사위_네_명패의_긴_이름과_큰_돈() { check("snakes", long: true) }
}
