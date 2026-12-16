import XCTest

final class MenuUITests: XCTestCase {

    @MainActor
    func test_활쏘기는_같은_너비의_다섯째_카드로_메뉴를_연다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter"]
        app.launchArguments += ["-openingNoTimeout", "-openingComputerHand", "scissors"]
        app.launch()
        let tile = app.buttons["hub.archery"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        XCTAssertEqual(tile.frame.width, app.buttons["hub.yacht"].frame.width, accuracy: 1)
        if !tile.isHittable { app.swipeUp() }
        tile.tap()
        XCTAssertTrue(app.buttons["menu.archery.local"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["menu.archery.online"].exists)
        app.buttons["menu.back"].tap()
        XCTAssertTrue(app.buttons["hub.archery"].waitForExistence(timeout: 5))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "fix-hub"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func test_아홉_게임의_격자에서_맞고_메뉴를_연다() {
        for large in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-UIPreferredContentSizeCategoryName",
                                   large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
            app.launch()
            XCTAssertTrue(app.buttons["hub.yacht"].waitForExistence(timeout: 10))
            var widths: [CGFloat] = []
            for game in ["yacht", "omok", "cuppong", "alkkagi", "archery", "matgo", "seotda", "snakes", "apple"] {
                let tile = app.buttons["hub.\(game)"]
                for _ in 0..<8 {
                    if tile.exists && tile.isHittable { break }
                    app.swipeUp()
                }
                XCTAssertTrue(tile.isHittable, game)
                widths.append(tile.frame.width)
            }
            XCTAssertLessThan((widths.max() ?? 0) - (widths.min() ?? 0), 1)
            if !large {
                XCTAssertEqual(app.buttons["hub.seotda"].frame.midY, app.buttons["hub.snakes"].frame.midY, accuracy: 1)
            }
            let hub = XCTAttachment(screenshot: app.screenshot())
            hub.name = large ? "hub-nine-ax5" : "hub-nine-l"; hub.lifetime = .keepAlways; add(hub)
            let tile = app.buttons["hub.matgo"]
            for _ in 0..<8 { if tile.isHittable { break }; app.swipeDown() }
            if large { XCTAssertGreaterThan(tile.frame.width, app.frame.width * 0.8) }
            else {
                XCTAssertLessThan(tile.frame.width, app.frame.width * 0.5)
                XCTAssertEqual(tile.frame.midY, app.buttons["hub.archery"].frame.midY, accuracy: 1)
            }
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = large ? "hub-nine-matgo-ax5" : "hub-nine-matgo-l"; shot.lifetime = .keepAlways; add(shot)
            tile.tap()
            XCTAssertTrue(app.buttons["menu.matgo.bot.easy"].waitForExistence(timeout: 8))
            XCTAssertTrue(app.buttons["menu.matgo.bot.normal"].exists)
            XCTAssertTrue(app.buttons["menu.matgo.bot.hard"].exists)
            app.terminate()
        }
    }

    @MainActor
    func test_요트_로컬은_이름_두_칸만_받는다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-openingNoTimeout"]
        app.launch(); app.openYachtMenu()
        let local = app.buttons["menu.local"]
        XCTAssertTrue(local.waitForExistence(timeout: 5))
        let menu = XCTAttachment(screenshot: app.screenshot())
        menu.name = "yacht-local-menu"; menu.lifetime = .keepAlways; add(menu)
        local.tap()
        XCTAssertTrue(app.textFields["menu.local.name.0"].waitForExistence(timeout: 5))
        let setup = XCTAttachment(screenshot: app.screenshot())
        setup.name = "yacht-local-setup"; setup.lifetime = .keepAlways; add(setup)
        XCTAssertFalse(app.descendants(matching: .any)["menu.local.count.3"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["menu.local.count.4"].exists)
        XCTAssertEqual(app.textFields.matching(NSPredicate(format: "identifier BEGINSWITH %@", "menu.local.name.")).count, 2)
        app.buttons["취소"].tap()
        XCTAssertTrue(local.label.contains("로컬 2인"))
    }

    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func scoreChoice(_ app: XCUIApplication) -> XCUIElement {
        let row = app.buttons["scoreboard.row.choice"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        // 작은 점수 영역에서는 큰 스와이프가 목표 행을 지나치므로 짧게 끌어 펼친다.
        for _ in 0..<24 {
            if row.isEnabled && row.isHittable { break }
            let scroll = app.scrollViews.firstMatch
            let downward = row.frame.midY < scroll.frame.midY
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5,dy: downward ? 0.4 : 0.6))
            let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5,dy: downward ? 0.6 : 0.4))
            start.press(forDuration: 0.05,thenDragTo: end,withVelocity: .slow,thenHoldForDuration: 0.05)
        }
        return row
    }

    @MainActor
    func test_컴퓨터_대전_한_턴() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter"]
        app.launchArguments += ["-openingNoTimeout", "-openingComputerHand", "scissors"]
        app.launch()
        app.openYachtMenu()

        let bot = app.buttons["menu.bot"]
        XCTAssertTrue(bot.waitForExistence(timeout: 10))
        bot.tap()
        let normal = app.buttons["menu.bot.normal"]
        XCTAssertTrue(normal.waitForExistence(timeout: 5))
        normal.tap()
        app.finishOpening()

        // combine된 요소는 타입이 고정되지 않으므로 어느 타입이든 찾는다
        XCTAssertTrue(app.descendants(matching: .any)["players.seat.1"].waitForExistence(timeout: 10), "참가자 띠가 없다")
        let roll = app.buttons["action.roll"]
        XCTAssertTrue(roll.waitForHittable(timeout: 10))
        roll.tap()
        let row = scoreChoice(app)
        XCTAssertTrue(row.isEnabled && row.isHittable)
        row.tap()

        // 봇 차례: 상태 표시가 뜨고 입력이 잠긴다
        XCTAssertTrue(app.staticTexts["header.status"].waitForExistence(timeout: 5), "봇 차례 표시가 없다")
        XCTAssertFalse(roll.isEnabled, "봇 차례인데 Roll이 활성이다")

        // 봇이 끝내면 내 차례로 돌아온다 (굴림 3회 연출 최대 ~8초)
        XCTAssertTrue(roll.waitForHittable(timeout: 30), "봇 턴이 끝나지 않았다")
        XCTAssertEqual(app.otherElements["header.turn"].label, "Turn 2/12")
    }

    @MainActor
    func test_로컬_2인_핸드오프() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter"]
        app.launchArguments += ["-openingNoTimeout", "-openingComputerHand", "scissors"]
        app.launch()
        app.openYachtMenu()

        let local = app.buttons["menu.local"]
        XCTAssertTrue(local.waitForExistence(timeout: 10))
        local.tap()
        let start = app.buttons["menu.local.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        app.finishOpening(local: true)

        let roll = app.buttons["action.roll"]
        XCTAssertTrue(roll.waitForHittable(timeout: 10))
        roll.tap()
        let row = scoreChoice(app)
        XCTAssertTrue(row.isEnabled && row.isHittable)
        row.tap()

        let handoff = app.buttons["handoff.start"]
        XCTAssertTrue(handoff.waitForExistence(timeout: 5), "핸드오프가 뜨지 않았다")
        handoff.tap()
        XCTAssertTrue(roll.waitForHittable(timeout: 5), "두 번째 사람이 굴릴 수 없다")
    }

    @MainActor
    func test_메뉴로_돌아가면_이어하기가_있다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter"]
        app.launchArguments += ["-openingNoTimeout", "-openingComputerHand", "scissors"]
        app.launch()
        app.openYachtMenu()
        let solo = app.buttons["menu.solo"]
        XCTAssertTrue(solo.waitForExistence(timeout: 10))
        solo.tap()
        let roll = app.buttons["action.roll"]
        XCTAssertTrue(roll.waitForHittable(timeout: 10))
        roll.tap()
        XCTAssertTrue(app.buttons["scoreboard.row.choice"].waitForHittable(timeout: 15))
        app.buttons["header.menu"].tap()
        XCTAssertTrue(app.buttons["menu.resume"].waitForExistence(timeout: 5), "이어하기가 없다")
    }

    @MainActor
    func test_허브에서_오목_메뉴가_열리고_돌아온다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter"]
        app.launchArguments += ["-openingNoTimeout", "-openingComputerHand", "scissors"]
        app.launch()
        let omok = app.buttons["hub.omok"]
        XCTAssertTrue(omok.waitForExistence(timeout: 10))
        omok.tap()
        XCTAssertTrue(app.buttons["menu.omok.local"].waitForExistence(timeout: 5))
        app.buttons["menu.back"].tap()
        XCTAssertTrue(app.buttons["hub.yacht"].waitForExistence(timeout: 5))
    }

    @MainActor
    func test_허브에서_컵퐁_메뉴가_열린다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter"]
        app.launchArguments += ["-openingNoTimeout", "-openingComputerHand", "scissors"]
        app.launch()
        let tile = app.buttons["hub.cuppong"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        XCTAssertTrue(tile.isEnabled)
        tile.tap()
        XCTAssertTrue(app.buttons["menu.cuppong.local"].waitForExistence(timeout: 5))
        app.buttons["menu.back"].tap()
        XCTAssertTrue(app.buttons["hub.yacht"].waitForExistence(timeout: 5))
    }

    @MainActor
    func test_허브에서_알까기_메뉴가_열린다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter"]
        app.launchArguments += ["-openingNoTimeout", "-openingComputerHand", "scissors"]
        app.launch()
        let tile = app.buttons["hub.alkkagi"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        XCTAssertTrue(tile.isEnabled)
        tile.tap()
        XCTAssertTrue(app.buttons["menu.alkkagi.local"].waitForExistence(timeout: 5))
        app.buttons["menu.back"].tap()
        XCTAssertTrue(app.buttons["hub.yacht"].waitForExistence(timeout: 5))
    }
}

extension MenuUITests {
    @MainActor
    func test_온라인_대전_화면이_열린다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter"]
        app.launchArguments += ["-openingNoTimeout", "-openingComputerHand", "scissors"]
        app.launch()
        app.openYachtMenu()
        let online = app.buttons["menu.online"]
        XCTAssertTrue(online.waitForExistence(timeout: 10))
        online.tap()
        // 새 앱은 익명 세션을 만들지 않으므로 로그인하지 않은 기기에서는 로그인부터 묻는다.
        XCTAssertTrue(app.buttons["login.apple"].waitForExistence(timeout: 10), "온라인 대전이 로그인을 묻지 않는다")
    }
}

extension MenuUITests {
    @MainActor
    func test_설정_시트가_열린다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter"]
        app.launchArguments += ["-openingNoTimeout", "-openingComputerHand", "scissors"]
        app.launch()
        let settings = app.buttons["menu.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        XCTAssertTrue(app.switches["settings.sound"].waitForExistence(timeout: 5), "사운드 토글이 없다")
        XCTAssertTrue(app.switches["settings.haptics"].exists, "햅틱 토글이 없다")
        let contact = app.descendants(matching: .any)["settings.contact"]
        XCTAssertTrue(contact.exists, "문의 주소가 없다")
        XCTAssertTrue(contact.label.contains("rarecandys@icloud.com"), contact.label)
    }
}

extension MenuUITests {
    @MainActor
    func test_진행_중인_다른_게임만_보이고_같은_시계로_돌아간다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeOnlineMenu", "active"]
        app.launch()
        XCTAssertTrue(app.buttons["menu.online"].waitForExistence(timeout: 8)); app.buttons["menu.online"].tap(); app.enterCodeMenu()
        let resume = app.buttons["online.resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        XCTAssertTrue(resume.label.contains("오목"))
        XCTAssertFalse(app.buttons["online.create"].exists)
        XCTAssertFalse(app.textFields["online.code"].exists)
        XCTAssertFalse(app.buttons["online.join"].exists)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "online.delete.")).count, 0)
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "clock-active-menu"; capture.lifetime = .keepAlways; add(capture)
        resume.tap()
        XCTAssertTrue(app.descendants(matching: .any)["omok.board"].waitForExistence(timeout: 8))
        let ring = app.descendants(matching: .any).matching(identifier: "clock.turn.0").firstMatch
        XCTAssertTrue(ring.waitForExistence(timeout: 5))
        let seconds = Int((ring.value as? String ?? "").replacingOccurrences(of: "초", with: ""))
        XCTAssertNotNil(seconds)
        XCTAssertLessThanOrEqual(seconds ?? 30, 18, "기존 판의 남은 18초를 새로 채웠다")
    }

    @MainActor
    func test_이전_방과_기다리는_방은_새_경기_제한으로_세지_않는다() {
        for scenario in ["legacy", "waiting"] {
            let app = XCUIApplication()
            app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeOnlineMenu", scenario]
            app.launch()
            XCTAssertTrue(app.buttons["menu.online"].waitForExistence(timeout: 8)); app.buttons["menu.online"].tap(); app.enterCodeMenu()
            XCTAssertFalse(app.buttons["online.resume"].waitForExistence(timeout: 1))
            if scenario == "legacy" {
                XCTAssertTrue(app.buttons["online.create"].waitForExistence(timeout: 5))
                XCTAssertTrue(app.textFields["online.code"].exists)
                XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "online.delete.")).count, 1)
            } else {
                XCTAssertTrue(app.staticTexts["online.roomCode"].waitForExistence(timeout: 5))
                XCTAssertTrue(app.buttons["online.cancelWait"].exists)
            }
            app.terminate()
        }
    }

}

extension MenuUITests {
    @MainActor
    func test_섯다_메뉴가_카드_순서와_접힘_펼침을_지킨다() {
        checkGameMenu("seotda", title: "섯다", cards: ["seotda.menu.resume", "menu.seotda.bot", "menu.seotda.online", "seotda.menu.guide", "seotda.menu.attribution"],
                      choices: (1...3).map { "seotda.menu.computers.\($0)" } + ["easy", "normal", "hard"].map { "seotda.menu.level.\($0)" })
    }

    @MainActor
    func test_뱀주사위_메뉴가_카드_순서와_접힘_펼침을_지킨다() {
        checkGameMenu("snakes", title: "뱀주사위", cards: ["snakes.menu.resume", "menu.snakes.bot", "menu.snakes.online", "snakes.menu.guide"],
                      choices: (1...3).map { "snakes.menu.computers.\($0)" } + ["snakes.menu.start"])
    }

    @MainActor
    func test_뱀주사위_맵_줄은_카드_밖_맨_위에_늘_보인다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-snakesFixture", "menu"]
        app.launch()
        let row = app.scrollViews["menu.snakes.maps"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        // 접힌 컴퓨터 카드 위에 있으며 예전 카드 안 격자 식별자는 없다.
        XCTAssertLessThan(row.frame.maxY, app.buttons["menu.snakes.bot"].frame.minY)
        XCTAssertFalse(app.buttons["snakes.menu.map.gym"].exists)
        for key in ["random", "gym", "ice", "pool", "workshop", "moon"] {
            let choice = app.buttons["menu.snakes.map.\(key)"]
            app.revealSnakesMap(choice)
            XCTAssertGreaterThanOrEqual(choice.frame.height, 44, key)
        }
    }

    @MainActor
    private func checkGameMenu(_ game: String, title: String, cards: [String], choices: [String]) {
        for large in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-\(game)Fixture", "menu",
                                   "-UIPreferredContentSizeCategoryName", large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
            if large { app.launchArguments.append("-\(game)ReduceMotion") }
            app.launch()
            let bot = app.buttons["menu.\(game).bot"]
            XCTAssertTrue(bot.waitForExistence(timeout: 10))
            let heading = app.staticTexts[title]
            XCTAssertTrue(heading.exists)
            XCTAssertEqual(heading.frame.midX, app.windows.firstMatch.frame.midX, accuracy: 1)
            XCTAssertLessThan(heading.frame.maxY, app.buttons[cards[0]].frame.minY)
            XCTAssertEqual(app.buttons.allElementsBoundByIndex.map(\.identifier).filter { cards.contains($0) }, cards)
            for id in choices { XCTAssertFalse(app.buttons[id].exists, id) }
            let suffix = large ? "AX5" : "L"
            menuCapture(app, "\(game)-collapsed-\(suffix)-top")
            for id in cards {
                let card = app.buttons[id]
                app.revealMenuElement(card)
                checkMenuBounds(app, card, peers: cards)
            }
            menuCapture(app, "\(game)-collapsed-\(suffix)-bottom")
            app.revealMenuElement(bot)
            bot.tap()
            XCTAssertEqual(bot.value as? String, "펼침")
            let first = app.buttons["\(game).menu.computers.1"]
            app.revealMenuElement(first)
            XCTAssertTrue(first.isSelected)
            menuCapture(app, "\(game)-expanded-\(suffix)-top")
            for id in choices {
                let choice = app.buttons[id]
                app.revealMenuElement(choice)
                checkMenuBounds(app, choice, peers: choices + cards)
                XCTAssertGreaterThanOrEqual(choice.frame.height, 44, id)
                if large { menuCapture(app, "\(game)-expanded-\(suffix)-\(id)") }
            }
            menuCapture(app, "\(game)-expanded-\(suffix)-bottom")
            let third = app.buttons["\(game).menu.computers.3"]
            app.revealMenuElement(third)
            third.tap()
            XCTAssertTrue(third.isSelected)
            XCTAssertFalse(first.isSelected)
            app.revealMenuElement(bot)
            bot.tap()
            for id in choices { XCTAssertFalse(app.buttons[id].exists, id) }
            bot.tap()
            app.revealMenuElement(third)
            XCTAssertTrue(third.isSelected)
            app.terminate()
        }
    }

    @MainActor
    private func checkMenuBounds(_ app: XCUIApplication, _ element: XCUIElement, peers: [String]) {
        let window = app.windows.firstMatch.frame
        XCTAssertTrue(window.contains(element.frame), element.identifier)
        XCTAssertTrue(element.isHittable, element.identifier)
        XCTAssertGreaterThanOrEqual(element.frame.minX, window.minX + 16)
        XCTAssertLessThanOrEqual(element.frame.maxX, window.maxX - 16)
        for id in peers where id != element.identifier {
            let other = app.buttons[id]
            if other.exists { XCTAssertFalse(element.frame.intersects(other.frame), "\(element.identifier), \(id)") }
        }
    }

    @MainActor
    private func menuCapture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "menu-layout-" + name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func test_비교용_요트와_맞고_메뉴를_기록한다() {
        for large in [false, true] {
            for game in ["yacht", "matgo"] {
                let app = XCUIApplication()
                app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-UIPreferredContentSizeCategoryName",
                                       large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
                app.launch()
                let tile = app.buttons["hub.\(game)"]
                XCTAssertTrue(tile.waitForExistence(timeout: 10))
                app.revealMenuElement(tile)
                tile.tap()
                let first = app.buttons[game == "yacht" ? "menu.solo" : "menu.matgo.bot.easy"]
                XCTAssertTrue(first.waitForExistence(timeout: 8))
                menuCapture(app, "\(game)-reference-\(large ? "AX5" : "L")")
                app.terminate()
            }
        }
    }
}

extension XCUIApplication {
    @MainActor
    func revealMenuElement(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let scroll = scrollViews.firstMatch
        XCTAssertTrue(scroll.waitForExistence(timeout: 5), "메뉴 스크롤 영역이 없다", file: file, line: line)
        for _ in 0..<40 {
            let visible = scroll.frame.intersection(windows.firstMatch.frame).insetBy(dx: 0, dy: 6)
            // 지연 생성되는 맵은 스크롤로 화면 가까이 가져온 뒤 찾는다.
            if element.exists && element.isHittable && visible.contains(element.frame) { return }
            let down = element.exists && element.frame.minY < visible.minY
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.4 : 0.6))
            let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.6 : 0.4))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.05)
        }
        XCTFail("메뉴 요소가 스크롤 뒤에도 화면 안에 들어오지 않았다", file: file, line: line)
    }
}


extension XCUIApplication {
    @MainActor
    func revealSnakesMap(_ element: XCUIElement) {
        let row = scrollViews["menu.snakes.maps"]
        for _ in 0..<12 where !row.isHittable || row.frame.minY < 80 { scrollViews.firstMatch.swipeDown() }
        for _ in 0..<8 {
            // 맨 끝 썸네일은 줄 테두리에 딱 붙으므로 소수점 오차를 1pt 허용한다.
            if element.isHittable && row.frame.insetBy(dx: -1, dy: -1).contains(element.frame) { return }
            if element.frame.minX < row.frame.minX { row.swipeRight() }
            else { row.swipeLeft() }
        }
        XCTFail("맵 썸네일이 화면 안에 들어오지 않았다")
    }
}
