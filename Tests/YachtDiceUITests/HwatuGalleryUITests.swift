import XCTest

final class HwatuGalleryUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(large: Bool, reducedMotion: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeHwatuGallery",
                               "-UIPreferredContentSizeCategoryName",
                               large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
        if reducedMotion { app.launchArguments.append("-fakeHwatuReduceMotion") }
        app.launch()
        return app
    }

    @MainActor
    private func checkGallery(large: Bool, reducedMotion: Bool = false) {
        let app = launch(large: large, reducedMotion: reducedMotion)
        let first = app.images["hwatu.card.01-gwang"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        let kinds = [
            ["gwang", "hongdan", "pi-1", "pi-2"], ["yeol", "hongdan", "pi-1", "pi-2"],
            ["gwang", "hongdan", "pi-1", "pi-2"], ["yeol", "chodan", "pi-1", "pi-2"],
            ["yeol", "chodan", "pi-1", "pi-2"], ["yeol", "cheongdan", "pi-1", "pi-2"],
            ["yeol", "chodan", "pi-1", "pi-2"], ["gwang", "yeol", "pi-1", "pi-2"],
            ["yeol", "cheongdan", "pi-1", "pi-2"], ["yeol", "cheongdan", "pi-1", "pi-2"],
            ["gwang", "ssangpi", "pi-1", "pi-2"], ["gwang", "yeol", "tti", "ssangpi"],
        ]
        let names = ["gwang": "광", "yeol": "열끗", "hongdan": "홍단", "cheongdan": "청단",
                     "chodan": "초단", "pi-1": "피", "pi-2": "피", "ssangpi": "쌍피", "tti": "띠"]
        let bounds = app.scrollViews.firstMatch.frame
        for (index, month) in kinds.enumerated() {
            for kind in month {
                let id = String(format: "%02d-%@", index + 1, kind)
                let card = app.images["hwatu.card.\(id)"]
                XCTAssertTrue(card.exists, id)
                let name = index == 11 && kind == "gwang" ? "비광" : names[kind]!
                XCTAssertEqual(card.label, "\(index + 1)월 \(name)")
                XCTAssertTrue(bounds.contains(card.frame), "\(id): \(card.frame), \(bounds)")
                XCTAssertEqual(card.frame.width / card.frame.height, 92.0 / 144.0, accuracy: 0.01)
            }
        }
        let normal = app.buttons["hwatu.state.normal"]
        XCTAssertEqual(normal.label, "1월 광")
        XCTAssertEqual(app.images["hwatu.state.lifted"].value as? String, "선택됨")
        XCTAssertEqual(app.images["hwatu.state.playable"].value as? String, "낼 수 있음, 쌍피로 씀")
        XCTAssertEqual(app.images["hwatu.state.dimmed"].value as? String, "낼 수 없음")
        XCTAssertEqual(app.images["hwatu.state.back"].label, "뒷면")
        XCTAssertEqual(app.images["hwatu.state.back"].value as? String, "20장")
        for id in ["normal", "lifted", "playable", "dimmed", "back"] {
            let card = app.descendants(matching: .any).matching(identifier: "hwatu.state.\(id)").firstMatch
            XCTAssertTrue(bounds.contains(card.frame), id)
        }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "hwatu-gallery" + (large ? "-ax5" : "-l") + (reducedMotion ? "-reduce-motion" : "")
        shot.lifetime = .keepAlways
        add(shot)
        normal.tap()
        XCTAssertEqual(normal.value as? String, "선택됨")
        normal.tap()
        XCTAssertEqual(normal.value as? String, "")
    }

    @MainActor func test_패_48장과_상태_L() { checkGallery(large: false) }
    @MainActor func test_패_48장과_상태_AX5() { checkGallery(large: true) }
    @MainActor func test_동작_줄이기에서도_선택을_바꾼다() { checkGallery(large: true, reducedMotion: true) }
}
