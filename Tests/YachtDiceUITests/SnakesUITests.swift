import XCTest

final class SnakesUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func open(_ scene: String, large: Bool = false, reduced: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-snakesFixture", scene,
                               "-UIPreferredContentSizeCategoryName", large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
        if reduced { app.launchArguments.append("-snakesReduceMotion") }
        app.launch()
        return app
    }

    @MainActor private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    @MainActor private func ready(_ app: XCUIApplication) {
        XCTAssertTrue(element(app, "snakes.fixture.ready").waitForExistence(timeout: 25))
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "snakes-\(name)"; shot.lifetime = .keepAlways; add(shot)
    }

    @MainActor func test_두명_세명_네명_명패와_굴리기_상태다() {
        for (scene, count) in [("two-my-turn", 2), ("three-my-turn", 3), ("four-my-turn", 4)] {
            let app = open(scene)
            ready(app)
            for seat in 0..<count { XCTAssertTrue(element(app, "snakes.seat.\(seat)").exists) }
            XCTAssertTrue(app.buttons["snakes.roll"].isEnabled)
            app.buttons["snakes.roll"].tap()
            XCTAssertEqual(element(app, "snakes.fixture.choice").value as? String, "roll")
            capture(app, scene); app.terminate()
        }
        let app = open("opponent-turn")
        ready(app)
        XCTAssertFalse(app.buttons["snakes.roll"].isEnabled)
    }

    @MainActor func test_다섯_맵의_팝업과_시작_규칙이다() {
        for map in ["gym", "ice", "pool", "workshop", "moon"] {
            let app = open("intro-\(map)")
            XCTAssertTrue(element(app, "snakes.intro").waitForExistence(timeout: 10))
            capture(app, "intro-\(map)")
            app.buttons["snakes.intro.start"].tap()
            XCTAssertFalse(element(app, "snakes.intro").exists)
            XCTAssertTrue(app.buttons["snakes.roll"].isEnabled)
            capture(app, "map-\(map)-l")
            app.buttons["snakes.rules"].tap()
            XCTAssertTrue(element(app, "snakes.guideSheet").waitForExistence(timeout: 5))
            capture(app, "guide-\(map)"); app.terminate()
        }
    }

    @MainActor func test_특수_사건_뒤_칸이_엔진과_같다() {
        let cases: [(String, [Int])] = [("climb", [27, 1]), ("descend", [9, 1]), ("ice-slide", [10, 1]),
            ("wave", [23, 38, 67, 50]), ("conveyor", [34, 1]), ("crater", [32, 1]),
            ("bounce", [98, 1]), ("stack-four", [5, 5, 5, 5]), ("double", [5, 1])]
        for reduced in [false, true] {
            for (scene, cells) in cases {
                let app = open(scene, reduced: reduced)
                if !reduced {
                    XCTAssertTrue(app.buttons["snakes.roll"].waitForExistence(timeout: 10))
                    XCTAssertFalse(app.buttons["snakes.roll"].isEnabled)
                    capture(app, "motion-\(scene)")
                }
                ready(app)
                for (seat, cell) in cells.enumerated() {
                    XCTAssertEqual(element(app, "snakes.seat.\(seat).cell").label, "\(cell)칸", scene)
                }
                capture(app, "\(scene)-\(reduced ? "reduced" : "animated")"); app.terminate()
            }
        }
    }

    @MainActor func test_결과_공동_순위_보상과_단추다() {
        for scene in ["won", "lost", "won-four"] {
            let app = open(scene)
            XCTAssertTrue(element(app, "snakes.result").waitForExistence(timeout: 20))
            if scene == "won-four" {
                XCTAssertTrue(element(app, "snakes.result.row.1").label.contains("공동 2등"))
                XCTAssertTrue(element(app, "snakes.result.row.2").label.contains("공동 2등"))
                XCTAssertTrue(element(app, "snakes.result.reward").label.contains("15,000"))
            }
            capture(app, scene)
            app.buttons["snakes.result.again"].tap()
            XCTAssertEqual(element(app, "snakes.fixture.choice").value as? String, "again")
            app.buttons["snakes.leave"].tap()
            XCTAssertEqual(element(app, "snakes.fixture.choice").value as? String, "leave")
            app.terminate()
        }
    }

    @MainActor func test_판에서_나가기는_한번_확인한다() {
        let app = open("two-my-turn")
        ready(app)
        app.buttons["snakes.leave"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        app.alerts.buttons["나가기"].tap()
        XCTAssertEqual(element(app, "snakes.fixture.choice").value as? String, "leave")
    }

    @MainActor func test_메뉴는_컴퓨터와_맵을_고른다() {
        let app = open("menu")
        XCTAssertTrue(app.buttons["snakes.menu.start"].waitForExistence(timeout: 10))
        app.buttons["snakes.menu.start"].tap()
        XCTAssertEqual(element(app, "snakes.fixture.choice").value as? String, "start:1:gym")
        for map in ["gym", "ice", "pool", "workshop", "moon", "random"] {
            app.buttons["snakes.menu.map.\(map)"].tap()
            app.buttons["snakes.menu.computers.3"].tap()
            app.buttons["snakes.menu.start"].tap()
            XCTAssertEqual(element(app, "snakes.fixture.choice").value as? String, "start:3:\(map)")
        }
        capture(app, "menu")
        app.buttons["snakes.menu.resume"].tap()
        XCTAssertEqual(element(app, "snakes.fixture.choice").value as? String, "resume")
        app.buttons["snakes.menu.back"].tap()
        XCTAssertEqual(element(app, "snakes.fixture.choice").value as? String, "back")
        app.buttons["snakes.menu.guide"].tap()
        XCTAssertTrue(element(app, "snakes.guideSheet").waitForExistence(timeout: 5))
    }

    @MainActor func test_가장_큰_글자에서_판과_단추가_겹치지_않는다() {
        for map in ["gym", "ice", "pool", "workshop", "moon"] {
            let app = open("intro-\(map)", large: true)
            XCTAssertTrue(app.buttons["snakes.intro.start"].waitForExistence(timeout: 10))
            app.buttons["snakes.intro.start"].tap()
            let roll = app.buttons["snakes.roll"]
            XCTAssertTrue(roll.isHittable)
            XCTAssertTrue(app.frame.contains(roll.frame))
            XCTAssertFalse(roll.frame.intersects(element(app, "snakes.seat.0").frame))
            XCTAssertFalse(roll.frame.intersects(element(app, "snakes.dice").frame))
            capture(app, "map-\(map)-ax5"); app.terminate()
        }
        let app = open("four-my-turn", large: true)
        ready(app)
        for seat in 0..<4 { XCTAssertTrue(app.frame.contains(element(app, "snakes.seat.\(seat)").frame)) }
        capture(app, "four-ax5")
    }
}
