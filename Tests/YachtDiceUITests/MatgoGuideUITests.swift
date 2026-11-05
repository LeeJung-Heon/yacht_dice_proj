import XCTest

/// 안내 진입과 절 펼침, 판 상태 보존, 큰 글자의 탐색을 실제 화면에서 확인한다.
final class MatgoGuideUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func launch(_ arguments: [String], large: Bool = false, phone17e: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-matgoReduceMotion",
                               "-UIPreferredContentSizeCategoryName", large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"] + arguments
        if phone17e { app.launchArguments.append("-matgo17e") }
        app.launch()
        return app
    }

    private func item(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "matgo-guide-" + name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor private func reveal(_ app: XCUIApplication, _ target: XCUIElement, scroll: XCUIElement? = nil) {
        let container = scroll ?? app.scrollViews.firstMatch
        for _ in 0..<45 {
            let visible = container.frame.intersection(app.windows.firstMatch.frame).insetBy(dx: 0, dy: 8)
            if target.exists && target.isHittable && target.frame.minY >= visible.minY && target.frame.minY < visible.maxY - 44 { return }
            let upward = !target.exists || target.frame.minY >= visible.maxY - 44
            if upward { container.swipeUp(velocity: .slow) }
            else { container.swipeDown(velocity: .slow) }
        }
        XCTFail("대상에 닿지 못했다: \(target)")
    }

    @MainActor private func openMenuGuide(_ app: XCUIApplication) {
        let tile = app.buttons["hub.matgo"]
        XCTAssertTrue(app.scrollViews.firstMatch.waitForExistence(timeout: 8))
        reveal(app, tile); tile.tap()
        let guide = app.buttons["menu.matgo.guide"]
        XCTAssertTrue(guide.waitForExistence(timeout: 5))
        reveal(app, guide); guide.tap()
        XCTAssertTrue(app.buttons["matgo.guide.tab.jokbo"].waitForExistence(timeout: 5))
    }

    @MainActor private func expandSheet(_ app: XCUIApplication) {
        let close = app.buttons["matgo.guide.close"]
        let window = app.windows.firstMatch.frame
        let start = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: window.midX, dy: close.frame.minY - 18))
        start.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: window.midX, dy: 65)), withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    private func guideScroll(_ app: XCUIApplication, rules: Bool) -> XCUIElement {
        app.scrollViews.containing(.button, identifier: "matgo.guide.section." + (rules ? "deal" : "gwang")).firstMatch
    }

    @MainActor
    func test_판과_메뉴에서_족보와_규칙을_열고_절을_펼치고_접는다() {
        let table = launch(["-matgoFixture", "my-turn"])
        let guide = table.buttons["matgo.guide"]
        XCTAssertTrue(guide.waitForExistence(timeout: 8))
        XCTAssertEqual(guide.label, "족보와 규칙")
        guide.tap()
        let gwang = table.buttons["matgo.guide.section.gwang"]
        XCTAssertTrue(gwang.waitForExistence(timeout: 5))
        XCTAssertEqual(gwang.value as? String, "펼침")
        XCTAssertEqual(table.buttons["matgo.guide.section.yeol"].value as? String, "접힘")
        XCTAssertEqual(item(table, "matgo.guide.item.gwang3").label, "광 3장, 3점, 광은 1·3·8·11·12월에 한 장씩 있다.")
        gwang.tap()
        XCTAssertEqual(gwang.value as? String, "접힘")
        XCTAssertFalse(item(table, "matgo.guide.item.gwang3").exists)
        gwang.tap()
        XCTAssertEqual(gwang.value as? String, "펼침")
        table.buttons["matgo.guide.tab.rules"].tap()
        XCTAssertTrue(table.buttons["matgo.guide.tab.rules"].isSelected)
        XCTAssertEqual(table.buttons["matgo.guide.section.deal"].value as? String, "펼침")
        XCTAssertFalse(table.buttons["matgo.guide.section.online"].exists)
        table.buttons["matgo.guide.close"].tap()
        XCTAssertTrue(guide.isHittable)
        table.terminate()

        let menu = launch(["-fakeAccount", "주사위#0042", "-fakeWallet"])
        openMenuGuide(menu)
        menu.buttons["matgo.guide.tab.rules"].tap()
        let online = menu.buttons["matgo.guide.section.online"]
        reveal(menu, online, scroll: guideScroll(menu, rules: true))
        XCTAssertEqual(online.value as? String, "접힘")
        online.tap()
        XCTAssertEqual(online.value as? String, "펼침")
        XCTAssertTrue(item(menu, "matgo.guide.item.clock").exists)
    }

    @MainActor
    func test_물음_창이_떠_있어도_안내를_열고_닫을_수_있다() {
        for scene in ["go-stop", "choose-floor"] {
            let app = launch(["-matgoFixture", scene])
            let question = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'matgo.choice.'")).firstMatch
            XCTAssertTrue(question.waitForExistence(timeout: 8))
            let id = question.identifier
            let label = question.label
            let guide = app.buttons["matgo.guide"]
            if !guide.isHittable {
                let tree = XCTAttachment(string: app.debugDescription)
                tree.name = "물음 창의 접근성 구조"
                tree.lifetime = .keepAlways
                add(tree)
            }
            XCTAssertTrue(guide.isHittable, "\(scene)의 족보 단추를 누를 수 없다: \(guide.frame)")
            XCTAssertTrue(app.alerts.firstMatch.buttons["matgo.guide"].isHittable, "물음의 접근성 범위에 족보 단추가 없다")
            XCTAssertFalse(app.buttons["matgo.play"].isHittable, "물음 뒤의 판 입력이 열린다")
            guide.tap()
            XCTAssertTrue(app.buttons["matgo.guide.close"].waitForExistence(timeout: 5))
            capture(app, scene + "-sheet-l")
            app.buttons["matgo.guide.close"].tap()
            XCTAssertTrue(app.buttons[id].isHittable)
            XCTAssertEqual(app.buttons[id].label, label)
            XCTAssertEqual(item(app, "matgo.fixture.choice").value as? String, "없음")
            app.terminate()
        }
    }

    @MainActor
    func test_온라인_내_차례에_안내를_열면_남은_초가_보이고_닫으면_그대로다() {
        let app = launch(["-fakeMatgoOnline"])
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'matgo.hand.'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        let id = card.identifier
        // 동적인 첫 항목 대신 처음 고른 패의 식별자로 같은 패를 검증한다.
        let selectedCard = app.buttons[id]
        selectedCard.tap()
        XCTAssertEqual(selectedCard.value as? String, "들어 올림")
        app.buttons["matgo.guide"].tap()
        let clock = item(app, "matgo.guide.seconds")
        XCTAssertTrue(clock.waitForExistence(timeout: 5))
        let initial = clock.label
        XCTAssertTrue(initial.contains("초"), initial)
        let ticking = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", initial), object: clock)
        XCTAssertEqual(XCTWaiter.wait(for: [ticking], timeout: 4), .completed, "안내를 보는 동안에도 시계가 흐른다")
        capture(app, "online-clock-l")
        app.buttons["matgo.guide.close"].tap()
        XCTAssertEqual(app.buttons[id].value as? String, "들어 올림")
        XCTAssertTrue(app.buttons["matgo.play"].isEnabled)
    }

    @MainActor
    func test_가장_큰_글자에서_안내의_모든_줄에_닿는다() {
        let app = launch(["-fakeAccount", "주사위#0042", "-fakeWallet"], large: true, phone17e: true)
        openMenuGuide(app)
        expandSheet(app)
        let jokbo = [("gwang", ["gwang3", "gwang3bi", "gwang4", "gwang5"]), ("yeol", ["yeol5"]),
                     ("tti", ["tti5", "tti12"]), ("pi", ["pi10", "ssangpi", "gukjin"]),
                     ("sets", ["godori", "hongdan", "cheongdan", "chodan"])]
        let rules = [("deal", ["deal", "turn", "match"]),
                     ("special", ["ppeok", "jjok", "ttadak", "sseul", "steal", "shakeHow", "bombHow", "chongtong"]),
                     ("goStop", ["goStopRule", "goAdd", "autoStop"]),
                     ("multipliers", ["piBak", "gwangBak", "meongTta", "shake", "bomb", "goBak", "nagari"]),
                     ("nagariRule", ["nagariHow"]), ("online", ["point", "seat", "hold", "clock", "leave"])]
        for (tab, sections) in [("jokbo", jokbo), ("rules", rules)] {
            app.buttons["matgo.guide.tab.\(tab)"].tap()
            let scroll = guideScroll(app, rules: tab == "rules")
            for (sectionID, rows) in sections {
                let header = app.buttons["matgo.guide.section.\(sectionID)"]
                reveal(app, header, scroll: scroll)
                if header.value as? String == "접힘" { header.tap() }
                XCTAssertEqual(header.value as? String, "펼침")
                for rowID in rows {
                    let row = item(app, "matgo.guide.item.\(rowID)")
                    reveal(app, row, scroll: scroll)
                    XCTAssertTrue(row.isHittable, rowID)
                    XCTAssertGreaterThanOrEqual(row.label.components(separatedBy: ", ").count, 3, row.label)
                    XCTAssertTrue(row.label.hasSuffix("다."), row.label)
                    XCTAssertEqual(row.images.count, 0, "패 그림을 중복해서 읽는다")
                    if rowID == "goAdd" {
                        let example = item(app, "matgo.guide.go.5")
                        reveal(app, example, scroll: scroll)
                        XCTAssertEqual(example.label, "5고, +2, ×8")
                    }
                }
                capture(app, "\(tab)-\(sectionID)-ax5-17e")
            }
        }
    }

    @MainActor
    func test_판과_메뉴의_안내를_L_AX5_17e로_담는다() {
        for (size, large, phone17e) in [("l", false, false), ("ax5", true, false), ("l-17e", false, true), ("ax5-17e", true, true)] {
            let app = launch(["-matgoFixture", "my-turn"], large: large, phone17e: phone17e)
            XCTAssertTrue(app.buttons["matgo.guide"].waitForExistence(timeout: 8))
            app.buttons["matgo.guide"].tap()
            XCTAssertTrue(app.buttons["matgo.guide.tab.jokbo"].waitForExistence(timeout: 5))
            capture(app, "table-jokbo-" + size)
            expandSheet(app)
            capture(app, "table-jokbo-expanded-" + size)
            app.buttons["matgo.guide.tab.rules"].tap()
            capture(app, "table-rules-" + size)
            app.terminate()
            let menu = launch(["-fakeAccount", "주사위#0042", "-fakeWallet"], large: large, phone17e: phone17e)
            openMenuGuide(menu)
            capture(menu, "menu-jokbo-" + size)
            menu.buttons["matgo.guide.tab.rules"].tap()
            capture(menu, "menu-rules-" + size)
            menu.terminate()
        }
    }
}
