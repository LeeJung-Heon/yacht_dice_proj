import XCTest

final class ArcheryUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func start(bot: Bool = false, reduceMotion: Bool = false, largest: Bool = false, level: String = "easy", venue: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-instantComputer", "-archeryMetrics"]
        if reduceMotion { app.launchArguments += ["-archeryReduceMotion"] }
        if largest { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launchArguments += ["-openingNoTimeout", "-openingComputerHand", "scissors"]
        app.launch()
        let tile = app.buttons["hub.archery"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        for _ in 0..<4 where !tile.isHittable { app.swipeUp() }
        tile.tap()
        if let venue {
            if venue == "snow" || venue == "coast" { app.scrollViews["menu.archery.venues"].swipeLeft() }
            let choice = app.buttons["menu.archery.venue.\(venue)"]
            for _ in 0..<4 where !choice.isHittable || choice.frame.maxX > app.frame.maxX - 8 { app.scrollViews["menu.archery.venues"].swipeLeft() }
            choice.tap()
            capture(app, "venue-\(venue)-menu")
        }
        if bot {
            app.buttons["menu.archery.bot"].tap()
            app.buttons["menu.archery.bot.\(level)"].tap()
        } else {
            app.buttons["menu.archery.local"].tap()
            app.buttons["menu.archery.local.start"].tap()
        }
        app.finishOpening(local: !bot)
        XCTAssertTrue(app.otherElements["archery.field"].waitForExistence(timeout: 10))
        if let venue, venue != "random" { XCTAssertEqual(app.otherElements["archery.field"].value as? String, venue) }
        let wind = app.otherElements["archery.wind"]
        XCTAssertTrue(wind.waitForExistence(timeout: 3))
        XCTAssertEqual(wind.label, "바람")
        XCTAssertFalse((wind.value as? String ?? "").isEmpty)
        XCTAssertFalse(app.otherElements["archery.wind.flag"].exists)
        return app
    }

    @MainActor
    private func reviewVenue(_ venue: String) {
        let app = start(venue: venue)
        for turn in 0..<13 {
            let bow = app.descendants(matching: .any)["archery.bow"]
            XCTAssertTrue(bow.waitForExistence(timeout: 12))
            if turn == 0 || turn == 12 { capture(app, "venue-\(venue)-aim-\(turn == 0 ? 1 : 3)") }
            if turn == 0 {
                let from = bow.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 20)), withVelocity: .slow, thenHoldForDuration: 0.2)
            } else { shoot(app) }
            if turn == 1 { capture(app, "venue-\(venue)-flight") }
            XCTAssertTrue(app.staticTexts["archery.impact"].waitForExistence(timeout: 4))
            if turn == 0 || turn == 12 { capture(app, "venue-\(venue)-\(turn == 0 ? "ground" : "impact")") }
        }
        app.terminate()
    }

    @MainActor func test_사로_dusk() { reviewVenue("dusk") }
    @MainActor func test_사로_forest() { reviewVenue("forest") }
    @MainActor func test_사로_snow() { reviewVenue("snow") }
    @MainActor func test_사로_coast() { reviewVenue("coast") }

    @MainActor func test_무작위와_온라인_씨앗_사로를_연다() {
        let app = start(venue: "random")
        XCTAssertTrue(["dusk", "forest", "snow", "coast"].contains(app.otherElements["archery.field"].value as? String ?? ""))
        app.terminate()
        for scenario in ["mine", "opponent"] {
            app.launchArguments = ["-noPush", "-noGameCenter", "-resetMatch", "-fakeOnlineClock", "archery", "-fakeClockScenario", scenario]
            app.launch()
            XCTAssertTrue(app.otherElements["archery.field"].waitForExistence(timeout: 15))
            XCTAssertEqual(app.otherElements["archery.field"].value as? String, "forest")
            app.terminate()
        }
    }

    @MainActor func test_온라인_양쪽과_관전에서_서버_사로를_연다() {
        for scenario in ["mine", "opponent", "spectator"] {
            let app = XCUIApplication()
            app.launchArguments = ["-noPush", "-noGameCenter", "-resetMatch", "-fakeOnlineClock", "archery",
                                   "-fakeClockScenario", scenario, "-fakeArcheryVenue", "snow"]
            app.launch()
            XCTAssertTrue(app.otherElements["archery.field"].waitForExistence(timeout: 20))
            XCTAssertEqual(app.otherElements["archery.field"].value as? String, "snow")
            capture(app, "archery-online-\(scenario)")
            app.terminate()
        }
    }

    @MainActor
    private func shoot(_ app: XCUIApplication) {
        let bow = app.descendants(matching: .any)["archery.bow"]
        XCTAssertTrue(bow.waitForExistence(timeout: 12))
        let from = bow.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let round = app.staticTexts["header.status"].label
        let distance: CGFloat = round.hasPrefix("1R") ? 90 : round.hasPrefix("2R") ? 118 : 142
        from.press(forDuration: 0.12, thenDragTo: from.withOffset(CGVector(dx: 0, dy: distance)), withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }

    @MainActor
    func test_조준_과녁과_활은_기본과_큰_글자에서_겹치지_않는다() {
        for largest in [false, true] {
            let app = start(largest: largest)
            let target = app.descendants(matching: .any)["archery.target"]
            let bow = app.descendants(matching: .any)["archery.bow"]
            XCTAssertTrue(target.waitForExistence(timeout: 5))
            capture(app, largest ? "fix-ax5" : "fix-bow")
            XCTAssertFalse(target.frame.intersects(bow.frame), "과녁 \(target.frame), 활 \(bow.frame)")
            XCTAssertFalse(app.staticTexts["archery.hint"].frame.intersects(bow.frame))
            if largest {
                let held = HeldScreenshot()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { held.take(app: app) }
                let from = bow.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 45)),
                           withVelocity: .slow, thenHoldForDuration: 2)
                if let screenshot = held.get() {
                    let attachment = XCTAttachment(screenshot: screenshot)
                    XCTAssertTrue(held.hasAimpoint, "큰 글자에서 조준점이 없다")
                    attachment.name = "aim-ax5"; attachment.lifetime = .keepAlways; add(attachment)
                } else { XCTFail("큰 글자 조준 캡처가 없다") }
            }
            app.terminate()
        }
    }

    @MainActor
    func test_검토_라운드별_조준을_캡처한다() throws {
        let app = start()
        for turn in 0..<13 {
            let bow = app.descendants(matching: .any)["archery.bow"]
            XCTAssertTrue(bow.waitForExistence(timeout: 10))
            let round = turn / 6 + 1
            let from = bow.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let distance: CGFloat = round == 1 ? 90 : round == 2 ? 118 : 142
            let held = HeldScreenshot()
            if turn.isMultiple(of: 6) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { held.take(app: app) }
            }
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: distance)),
                       withVelocity: XCUIGestureVelocity(rawValue: 800), thenHoldForDuration: 2.8)
            if turn.isMultiple(of: 6) {
                let screenshot = try XCTUnwrap(held.get(), "당기는 동안의 캡처가 없다")
                let attachment = XCTAttachment(screenshot: screenshot)
                XCTAssertTrue(held.hasAimpoint, "\(round)R에서 1초 뒤에도 조준점이 있어야 한다")
                attachment.name = "aim-\(round)r"; attachment.lifetime = .keepAlways; add(attachment)
            }
            XCTAssertTrue(app.staticTexts["archery.impact"].waitForExistence(timeout: 3))
            if round == 3 { capture(app, "fix-impact-3r") }
        }
    }

    @MainActor
    func test_짧은_발의_지면_탄착을_보인다() {
        let app = start(reduceMotion: true)
        let bow = app.descendants(matching: .any)["archery.bow"]
        let from = bow.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 20)),
                   withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(app.staticTexts["archery.impact"].waitForExistence(timeout: 2))
        XCTAssertEqual(app.staticTexts["archery.impact"].label, "+0")
        capture(app, "fix-miss")
    }

    @MainActor
    func test_각자_첫_발_안내와_저장_복원() {
        let app = start(reduceMotion: true, venue: "snow")
        XCTAssertTrue(app.staticTexts["archery.hint"].exists)
        shoot(app)
        XCTAssertTrue(app.staticTexts["archery.impact"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.descendants(matching: .any)["archery.bow"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["archery.hint"].exists, "로컬 상대의 첫 발 안내가 없다")
        shoot(app)
        XCTAssertTrue(app.descendants(matching: .any)["archery.bow"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["archery.hint"].exists)
        let score = app.descendants(matching: .any)["players.seat.0"].label
        let round = app.staticTexts["header.status"].label
        app.terminate()
        app.launchArguments = ["-noPush", "-noGameCenter", "-archeryReduceMotion"]
        app.launchArguments += ["-openingNoTimeout", "-openingComputerHand", "scissors"]
        app.launch()
        app.buttons["hub.resume"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["archery.bow"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.descendants(matching: .any)["players.seat.0"].label, score)
        XCTAssertEqual(app.staticTexts["header.status"].label, round)
        XCTAssertEqual(app.otherElements["archery.field"].value as? String, "snow")
        XCTAssertFalse(app.staticTexts["archery.hint"].exists)
    }

    @MainActor
    func test_동작_줄이기는_비행_없이_결과를_보인다() {
        let app = start(reduceMotion: true)
        shoot(app)
        XCTAssertTrue(app.staticTexts["archery.impact"].waitForExistence(timeout: 2))
        XCTAssertNotEqual(app.staticTexts["header.turn"].label, "비행 중")
        capture(app, "task6-impact")
    }

    @MainActor
    func test_컴퓨터_한_판을_완주한다() {
        completeComputerGame(level: "easy")
    }

    @MainActor
    func test_컴퓨터_보통도_뒷_라운드에서_득점한다() {
        completeComputerGame(level: "normal")
    }

    @MainActor
    private func completeComputerGame(level: String) {
        let app = start(bot: true, reduceMotion: true, level: level)
        XCTAssertTrue(app.staticTexts["archery.hint"].exists)
        let venue = app.otherElements["archery.field"].value as? String
        capture(app, "task6-aim")
        for _ in 0..<15 {
            if app.staticTexts["archery.result"].exists { break }
            shoot(app)
            let readyOrFinished = NSPredicate { _, _ in
                app.descendants(matching: .any)["archery.bow"].exists || app.staticTexts["archery.result"].exists
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: readyOrFinished, object: nil)], timeout: 12), .completed)
        }
        XCTAssertTrue(app.staticTexts["archery.result"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["archery.hint"].exists)
        XCTAssertTrue(app.buttons["archery.again"].exists)
        let laterScore = (2...3).reduce(0) { total, round in
            total + (Int(app.staticTexts["archery.score.\(round).1"].label) ?? 0)
        }
        XCTAssertGreaterThan(laterScore, 0)
        capture(app, "fix-result-\(level)")
        app.buttons["archery.again"].tap()
        XCTAssertTrue(app.buttons["opening.hand.rock"].waitForExistence(timeout: 5))
        app.finishOpening()
        XCTAssertTrue(app.staticTexts["archery.hint"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.otherElements["archery.field"].value as? String, venue)
    }

    @MainActor
    func test_비행_연출과_점수_반영() {
        let app = start(bot: true)
        shoot(app)
        let flying = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "비행 중"), object: app.staticTexts["header.turn"])
        XCTAssertEqual(XCTWaiter.wait(for: [flying], timeout: 2), .completed)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "비행 중")).count, 1)
        capture(app, "fix-flight")
        XCTAssertTrue(app.descendants(matching: .any)["archery.bow"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.descendants(matching: .any)["players.seat.0"].label.contains("남은 2발"))
        XCTAssertFalse(app.staticTexts["archery.hint"].exists)
    }

    /// 컴퓨터가 쏜 뒤 탄착을 비추던 카메라가 돌아오기 전에 화면을 그려도, 같은 라운드의 활과 과녁 자리는 첫 차례와 같다.
    @MainActor
    func test_컴퓨터가_쏜_뒤에도_활은_조준_화면의_제자리에_뜬다() {
        let app = start(bot: true, reduceMotion: true)
        let bow = app.descendants(matching: .any)["archery.bow"]
        let target = app.descendants(matching: .any)["archery.target"]
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        let first = (bow: bow.frame, target: target.frame)
        shoot(app)
        let computerShot = NSPredicate { _, _ in
            app.descendants(matching: .any)["players.seat.1"].label.contains("남은 2발") && bow.exists
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: computerShot, object: nil)], timeout: 12), .completed)
        XCTAssertEqual(app.staticTexts["header.status"].label.prefix(2), "1R")
        capture(app, "fix-bow-after-computer")
        XCTAssertEqual(target.frame, first.target, "컴퓨터가 쏜 뒤 과녁 영역이 탄착 화면의 크기로 남았다")
        XCTAssertEqual(bow.frame, first.bow, "컴퓨터가 쏜 뒤 활이 조준 화면의 제자리에 없다")
    }

    @MainActor
    func test_가장_큰_글자에서_머리글_명패_바람이_화면_안이다() {
        let app = start(largest: true)
        for identifier in ["archery.header", "players.seat.0", "players.seat.1", "archery.wind"] {
            let element = app.descendants(matching: .any)[identifier]
            XCTAssertTrue(element.exists, identifier)
            XCTAssertTrue(app.frame.insetBy(dx: -1, dy: -1).contains(element.frame), identifier)
        }
        capture(app, "task6-ax5")
    }

    @MainActor
    func test_가위바위보를_이긴_컴퓨터가_첫_발을_쏜다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-instantComputer", "-openingNoTimeout", "-archeryReduceMotion",
                               "-openingComputerHand", "paper", "-openingComputerChoice", "first"]
        app.launch()
        let tile = app.buttons["hub.archery"]
        for _ in 0..<4 where !tile.isHittable { app.swipeUp() }
        tile.tap(); app.buttons["menu.archery.bot"].tap(); app.buttons["menu.archery.bot.easy"].tap()
        XCTAssertTrue(app.buttons["opening.hand.rock"].waitForExistence(timeout: 10))
        app.buttons["opening.hand.rock"].tap()
        let fired = NSPredicate { _, _ in app.descendants(matching: .any)["players.seat.1"].label.contains("남은 2발") }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: fired, object: nil)], timeout: 10), .completed)
        XCTAssertTrue(app.descendants(matching: .any)["archery.bow"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["players.seat.0"].label.contains("남은 3발"))
    }

    @MainActor
    func test_디자인_짧은_발의_비행과_지면_탄착을_캡처한다() {
        let app = start()
        let bow = app.descendants(matching: .any)["archery.bow"]
        let from = bow.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 20)),
                   withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(app.staticTexts["archery.impact"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["archery.impact"].label, "+0")
        capture(app, "design-ground-flight")
    }

    @MainActor
    func test_디자인_빗나간_발과_동작_줄이기를_캡처한다() {
        for reduced in [false, true] {
            let app = start(reduceMotion: reduced)
            let bow = app.descendants(matching: .any)["archery.bow"]
            let from = bow.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 55, dy: 90)),
                       withVelocity: .slow, thenHoldForDuration: 0.2)
            XCTAssertTrue(app.staticTexts["archery.impact"].waitForExistence(timeout: 3))
            XCTAssertEqual(app.staticTexts["archery.impact"].label, "+0")
            capture(app, reduced ? "design-reduced-miss" : "design-outside")
            app.terminate()
        }
    }

    @MainActor
    func test_로컬_들판이_열린다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter"]
        app.launchArguments += ["-openingNoTimeout", "-openingComputerHand", "scissors"]
        app.launch()
        let tile = app.buttons["hub.archery"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        if !tile.isHittable { app.swipeUp() }
        tile.tap()
        app.buttons["menu.archery.local"].tap()
        app.buttons["menu.archery.local.start"].tap()
        app.finishOpening(local: true)
        XCTAssertTrue(app.otherElements["archery.field"].waitForExistence(timeout: 10))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "task5-scene"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

/// 제스처 호출이 끝나기 전에 실제 화면을 읽고, 첨부는 테스트 스레드에서 남긴다.
private final class HeldScreenshot: @unchecked Sendable {
    private let lock = NSLock()
    private var screenshot: XCUIScreenshot?
    private var foundAimpoint = false
    var hasAimpoint: Bool { lock.withLock { foundAimpoint } }
    @MainActor func take(app: XCUIApplication) {
        let value = XCUIScreen.main.screenshot()
        let marker = app.descendants(matching: .any)["archery.aimpoint"]
        let found = marker.exists && marker.label == "조준점" && marker.frame.width >= 14
        lock.withLock { screenshot = value; foundAimpoint = found }
    }
    func get() -> XCUIScreenshot? { lock.withLock { screenshot } }
}
