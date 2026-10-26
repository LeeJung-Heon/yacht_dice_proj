import XCTest

final class ArcheryUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func test_로컬_들판이_열린다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter"]
        app.launch()
        let tile = app.buttons["hub.archery"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        if !tile.isHittable { app.swipeUp() }
        tile.tap()
        app.buttons["menu.archery.local"].tap()
        app.buttons["menu.archery.local.start"].tap()
        XCTAssertTrue(app.otherElements["archery.field"].waitForExistence(timeout: 10))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "task5-scene"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
