import XCTest

final class MapPickerUITests: XCTestCase {
    @MainActor func test_메뉴_캡처() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter"]
        app.launch()
        for game in ["archery", "snakes"] {
            let tile = app.buttons["hub.\(game)"]
            XCTAssertTrue(tile.waitForExistence(timeout: 10))
            for _ in 0..<6 where !tile.isHittable { app.swipeUp() }
            tile.tap()
            XCTAssertTrue(app.buttons["menu.\(game).bot"].waitForExistence(timeout: 10))
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "menu-\(game)"; shot.lifetime = .keepAlways; add(shot)
            app.buttons[game == "archery" ? "menu.back" : "snakes.menu.back"].tap()
        }
    }

    @MainActor func test_접힌_컴퓨터_카드_위에서_맵을_고른다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-snakesFixture", "menu"]
        app.launch()
        let choice = app.buttons["menu.snakes.map.ice"]
        XCTAssertTrue(choice.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["snakes.menu.start"].exists)
        app.revealSnakesMap(choice)
        choice.tap()
        XCTAssertTrue(choice.isSelected)
        app.buttons["menu.snakes.bot"].tap()
        app.revealMenuElement(app.buttons["snakes.menu.start"])
        app.buttons["snakes.menu.start"].tap()
        XCTAssertEqual(app.descendants(matching: .any)["snakes.fixture.choice"].firstMatch.value as? String, "start:1:ice")
    }
}
