import XCTest

/// 허브에서 여는 실제 뱀주사위 컴퓨터 대전 흐름: 메뉴 → 가위바위보 → 시작 팝업 → 굴림 → 이어 하기.
final class SnakesFlowUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private let titles = ["gym": "구름 정글짐", "ice": "얼음 골짜기", "pool": "햇살 물놀이장", "workshop": "황동 공방", "moon": "달빛 분화구"]

    private func item(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor private func reveal(_ app: XCUIApplication, _ element: XCUIElement) {
        for _ in 0..<24 {
            let visible = app.scrollViews.firstMatch.frame.intersection(app.windows.firstMatch.frame).insetBy(dx: 0, dy: 10)
            if element.exists && element.isHittable && visible.contains(element.frame) { return }
            if element.exists && element.frame.minY < visible.minY { app.scrollViews.firstMatch.swipeDown(velocity: .slow) }
            else { app.scrollViews.firstMatch.swipeUp(velocity: .slow) }
        }
        XCTFail("요소를 화면 안에 펼치지 못했다: \(element.identifier)")
    }

    @MainActor private func waitEnabled(_ element: XCUIElement, _ enabled: Bool = true, timeout: TimeInterval = 30) -> Bool {
        let done = expectation(for: NSPredicate(format: "exists == true AND isEnabled == %@", NSNumber(value: enabled)), evaluatedWith: element)
        return XCTWaiter().wait(for: [done], timeout: timeout) == .completed
    }

    /// 그 좌석의 칸 표시가 출발 칸(1칸)에서 움직일 때까지 기다린다.
    @MainActor private func moved(_ app: XCUIApplication, seat: Int, timeout: TimeInterval = 20) -> Bool {
        let cell = item(app, "snakes.seat.\(seat).cell")
        let done = expectation(for: NSPredicate(format: "exists == true AND label != '1칸'"), evaluatedWith: cell)
        return XCTWaiter().wait(for: [done], timeout: timeout) == .completed
    }

    @MainActor private func launch(reset: Bool = true, seed: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = (reset ? ["-resetMatch"] : []) + ["-noPush", "-noGameCenter", "-instantComputer", "-snakesReduceMotion",
                                                              "-openingComputerHand", "scissors"]
        if let seed { app.launchArguments += ["-snakesSeed", seed] }
        app.launch()
        return app
    }

    @MainActor private func openMenu(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["hub.yacht"].waitForExistence(timeout: 8))
        reveal(app, app.buttons["hub.snakes"])
        app.buttons["hub.snakes"].tap()
        XCTAssertTrue(app.buttons["menu.snakes.bot"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["snakes.menu.start"].exists)
        XCTAssertTrue(app.buttons["menu.snakes.online"].exists)
    }

    /// 컴퓨터 수·맵을 고르고 시작해, 컴퓨터가 가위를 내므로 바위로 이겨 선이 된다.
    @MainActor private func start(_ app: XCUIApplication, computers: Int, map: String) {
        let bot = app.buttons["menu.snakes.bot"]
        app.revealMenuElement(bot)
        bot.tap()
        let count = item(app, "snakes.menu.computers.\(computers)")
        app.revealMenuElement(count); count.tap()
        let choice = item(app, "menu.snakes.map.\(map)")
        app.revealSnakesMap(choice); choice.tap()
        let begin = item(app, "snakes.menu.start")
        app.revealMenuElement(begin); begin.tap()
        if computers == 1 {
            XCTAssertTrue(app.buttons["opening.hand.rock"].waitForExistence(timeout: 8))
            app.buttons["opening.hand.rock"].tap()
            XCTAssertTrue(app.buttons["opening.first"].waitForExistence(timeout: 8))
            app.buttons["opening.first"].tap()
        } else {
            XCTAssertTrue(app.buttons["multi.hand.rock"].waitForExistence(timeout: 8))
            app.buttons["multi.hand.rock"].tap()
            XCTAssertTrue(app.buttons["multi.direction.clockwise"].waitForExistence(timeout: 8))
            app.buttons["multi.direction.clockwise"].tap()
        }
    }

    @MainActor func test_다섯_맵을_메뉴에서_골라_시작하면_그_맵의_팝업_뒤에_굴린다() {
        for map in ["gym", "ice", "pool", "workshop", "moon"] {
            let app = launch()
            openMenu(app)
            start(app, computers: 1, map: map)
            let intro = item(app, "snakes.intro")
            XCTAssertTrue(intro.waitForExistence(timeout: 10), map)
            XCTAssertEqual(intro.label, titles[map], map)
            XCTAssertFalse(app.buttons["snakes.roll"].isEnabled)
            app.buttons["snakes.intro.start"].tap()
            XCTAssertTrue(waitEnabled(app.buttons["snakes.roll"]), map)
            XCTAssertEqual(item(app, "snakes.wavesIn").exists, map == "pool", map)
            XCTAssertEqual(item(app, "snakes.seat.0.cell").label, "1칸", map)
            app.buttons["snakes.roll"].tap()
            XCTAssertTrue(moved(app, seat: 0), map)
            app.terminate()
        }
    }

    @MainActor func test_선택은_재실행해도_남고_무작위도_시작한다() {
        let app = launch()
        openMenu(app)
        let moon = app.buttons["menu.snakes.map.moon"]
        app.revealSnakesMap(moon); moon.tap()
        app.terminate(); app.launch()
        openMenu(app)
        app.revealSnakesMap(moon)
        XCTAssertTrue(moon.isSelected)
        start(app, computers: 1, map: "random")
        let intro = item(app, "snakes.intro")
        XCTAssertTrue(intro.waitForExistence(timeout: 15))
        XCTAssertTrue(titles.values.contains(intro.label))
    }

    @MainActor func test_컴퓨터_둘과_굴리면_컴퓨터가_이어_굴리고_다시_내_차례가_온다() {
        // 첫 세 굴림은 (6, 2), (1, 6), (4, 3)이다. 더블 없이 세 좌석의 차례가 한 바퀴 도는 흐름을 확인한다.
        let app = launch(seed: "1")
        openMenu(app)
        start(app, computers: 2, map: "ice")
        XCTAssertTrue(item(app, "snakes.intro").waitForExistence(timeout: 10))
        app.buttons["snakes.intro.start"].tap()
        for seat in 0..<3 { XCTAssertTrue(item(app, "snakes.seat.\(seat)").exists) }
        XCTAssertFalse(item(app, "snakes.seat.3").exists)
        XCTAssertTrue(waitEnabled(app.buttons["snakes.roll"]))
        app.buttons["snakes.roll"].tap()
        // 내가 굴린 뒤 두 컴퓨터가 차례로 이어 굴리고 다시 내 차례가 온다.
        for seat in 0..<3 { XCTAssertTrue(moved(app, seat: seat), "\(seat)") }
        XCTAssertTrue(waitEnabled(app.buttons["snakes.roll"]) || item(app, "snakes.result").exists)
    }

    @MainActor func test_앱을_다시_열면_같은_판을_팝업_없이_이어_한다() {
        var app = launch()
        openMenu(app)
        XCTAssertFalse(item(app, "snakes.menu.resume").exists)
        start(app, computers: 1, map: "moon")
        XCTAssertTrue(item(app, "snakes.intro").waitForExistence(timeout: 10))
        app.buttons["snakes.intro.start"].tap()
        XCTAssertTrue(waitEnabled(app.buttons["snakes.roll"]))
        app.terminate()
        app = launch(reset: false)
        openMenu(app)
        let resume = item(app, "snakes.menu.resume")
        reveal(app, resume)
        XCTAssertTrue(resume.label.contains("달빛 분화구 · 컴퓨터 1명"), resume.label)
        resume.tap()
        XCTAssertTrue(item(app, "snakes.table").waitForExistence(timeout: 8))
        XCTAssertFalse(item(app, "snakes.intro").exists)
        XCTAssertTrue(waitEnabled(app.buttons["snakes.roll"]))
        XCTAssertTrue(item(app, "snakes.seat.1").exists && !item(app, "snakes.seat.2").exists)
    }
}
