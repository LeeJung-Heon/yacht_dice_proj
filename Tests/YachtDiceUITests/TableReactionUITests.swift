import XCTest

final class TableReactionUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func check(_ game: String, rival: Int) {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fake\(game)Online", "-fakeRivalReactions",
                               "-seotdaReduceMotion", "-snakesReduceMotion"]
        app.launch()
        if game == "Snakes" {
            XCTAssertTrue(app.buttons["snakes.intro.start"].waitForExistence(timeout: 10))
            app.buttons["snakes.intro.start"].tap()
        }
        let button = app.buttons["reaction.button"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        XCTAssertTrue(button.waitForHittable(timeout: 10), button.debugDescription)
        XCTAssertEqual(button.frame.width, 32, accuracy: 1)
        XCTAssertEqual(button.frame.height, 36, accuracy: 1)
        let badge = app.descendants(matching: .any).matching(identifier: "reaction.badge.\(rival)").firstMatch
        XCTAssertTrue(badge.waitForExistence(timeout: 10))
        XCTAssertTrue(badge.label.contains("반응"))
        button.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        app.typeText("👏")
        let mine = app.descendants(matching: .any).matching(identifier: "reaction.badge.0").firstMatch
        XCTAssertTrue(mine.waitForExistence(timeout: 5))
        XCTAssertTrue(mine.label.contains("👏"))
        app.terminate()
    }

    @MainActor func test_컴퓨터_표에는_보유금_판돈_반응이_없다() {
        for (game, scene, ready) in [("matgo", "my-turn", "matgo.me"), ("seotda", "four-my-turn", "seotda.table"), ("snakes", "four-my-turn", "snakes.table")] {
            let app = XCUIApplication()
            app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-\(game)Fixture", scene,
                                   "-matgoReduceMotion", "-seotdaReduceMotion", "-snakesReduceMotion"]
            app.launch()
            XCTAssertTrue(app.descendants(matching: .any).matching(identifier: ready).firstMatch.waitForExistence(timeout: 10))
            XCTAssertFalse(app.buttons["reaction.button"].exists)
            XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "match.stake").firstMatch.exists)
            XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "보유금")).firstMatch.exists)
            app.terminate()
        }
    }

    @MainActor func test_맞고에서_반응을_받고_보낸다() { check("Matgo", rival: 1) }
    @MainActor func test_섯다에서_반응을_받고_보낸다() { check("Seotda", rival: 2) }
    @MainActor func test_뱀주사위에서_반응을_받고_보낸다() { check("Snakes", rival: 2) }
}
