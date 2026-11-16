import XCTest

final class SnakesUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func open(_ scene: String, large: Bool = false, reduced: Bool = true, measure: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-snakesFixture", scene,
                               "-UIPreferredContentSizeCategoryName", large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
        if reduced { app.launchArguments.append("-snakesReduceMotion") }
        if measure { app.launchArguments.append("-snakesMeasureFrames") }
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

    @MainActor func test_컴퓨터_판_나가기는_패배와_이어하기_삭제를_알린다() {
        for large in [false, true] {
            let app = open("two-my-turn", large: large)
            ready(app)
            app.buttons["snakes.leave"].tap()
            let message = app.alerts.staticTexts["진 것으로 끝나고 이어 하기가 지워진다."]
            XCTAssertTrue(message.waitForExistence(timeout: 3))
            XCTAssertTrue(app.windows.firstMatch.frame.contains(message.frame))
            XCTAssertFalse(message.frame.intersects(app.alerts.buttons["나가기"].frame))
            XCTAssertTrue(app.alerts.buttons["나가기"].isHittable)
            capture(app, "local-leave-\(large ? "AX5" : "L")")
            app.terminate()
        }
    }

    @MainActor func test_첫_굴림_전에는_가짜_눈과_합을_읽지_않는다() {
        for large in [false, true] {
            let app = open("intro-gym", large: large)
            XCTAssertTrue(app.buttons["snakes.intro.start"].waitForExistence(timeout: 10))
            app.buttons["snakes.intro.start"].tap()
            let dice = element(app, "snakes.dice")
            XCTAssertEqual(dice.label, "아직 굴리지 않음")
            XCTAssertTrue(app.windows.firstMatch.frame.contains(dice.frame))
            XCTAssertFalse(dice.frame.intersects(app.buttons["snakes.roll"].frame))
            capture(app, "unrolled-\(large ? "AX5" : "L")")
            app.terminate()
        }
        let app = open("two-my-turn")
        ready(app)
        XCTAssertEqual(element(app, "snakes.dice").label, "1와 3, 합 4")
    }

    @MainActor func test_보상_상한은_L과_AX5에서_오늘_합계와_재충전_시간을_보인다() {
        for large in [false, true] {
            let app = open("reward-capped", large: large)
            XCTAssertTrue(element(app, "snakes.result").waitForExistence(timeout: 20))
            let title = element(app, "snakes.result.rewardLimit.title")
            let amount = element(app, "snakes.result.rewardLimit.amount")
            let reset = element(app, "snakes.result.rewardLimit.reset")
            XCTAssertTrue(title.exists)
            XCTAssertEqual(title.label, "오늘 받을 수 있는 보상을 다 받았다")
            XCTAssertEqual(amount.label, "오늘 받은 보상 50만 원 / 50만 원")
            XCTAssertEqual(reset.label, "내일 0시에 다시 채워진다")
            XCTAssertFalse(element(app, "snakes.result.reward").exists)
            let scroll = app.scrollViews.firstMatch
            for notice in [title, amount, reset] {
                for _ in 0..<10 {
                    if scroll.frame.contains(notice.frame) && notice.isHittable { break }
                    scroll.swipeUp(velocity: .slow)
                }
                XCTAssertTrue(scroll.frame.contains(notice.frame))
                for other in [title, amount, reset] where other.identifier != notice.identifier {
                    XCTAssertFalse(notice.frame.intersects(other.frame))
                }
                XCTAssertFalse(notice.frame.intersects(element(app, "snakes.result.row.3").frame))
                XCTAssertFalse(notice.frame.intersects(app.buttons["snakes.result.again"].frame))
                XCTAssertFalse(notice.frame.intersects(app.buttons["snakes.leave"].frame))
            }
            capture(app, "reward-capped-\(large ? "AX5" : "L")")
            app.buttons["snakes.result.again"].tap()
            XCTAssertEqual(element(app, "snakes.fixture.choice").value as? String, "again")
            app.terminate()
        }
    }

    @MainActor func test_온라인_차례와_자리비움의_시계와_접속점을_보인다() {
        for large in [false, true] {
            for scene in ["online-my-turn", "online-away"] {
                let app = open(scene, large: large)
                ready(app)
                capture(app, "\(scene)-\(large ? "ax5" : "l")")
                XCTAssertTrue(element(app, "clock.turn.0").exists)
                XCTAssertTrue(element(app, "snakes.seat.0.present").exists)
                XCTAssertFalse(element(app, "snakes.seat.1.present").exists)
                XCTAssertEqual(element(app, "snakes.seat.2.present").value as? String, scene == "online-away" ? "접속 끊김" : "접속 중")
                if scene == "online-away" {
                    let away = element(app, "clock.away.2")
                    XCTAssertTrue(away.exists)
                    XCTAssertTrue(app.frame.contains(away.frame))
                    XCTAssertFalse(away.frame.intersects(element(app, "snakes.seat.2").frame))
                    XCTAssertFalse(away.frame.intersects(element(app, "snakes.seat.2.cell").frame))
                }
                let dice = element(app, "snakes.dice"), roll = app.buttons["snakes.roll"]
                for seat in 0..<4 {
                    let name = element(app, "snakes.seat.\(seat)")
                    XCTAssertTrue(app.frame.contains(name.frame))
                    XCTAssertFalse(name.frame.intersects(dice.frame))
                    XCTAssertFalse(name.frame.intersects(roll.frame))
                }
                XCTAssertTrue(app.frame.contains(roll.frame))
                XCTAssertFalse(roll.frame.intersects(dice.frame))
                app.terminate()
            }
        }
    }

    @MainActor func test_나간_좌석은_명패에_남고_판과_시계에서_빠진다() {
        for large in [false, true] {
            let app = open("online-left", large: large, reduced: false)
            ready(app)
            XCTAssertTrue(element(app, "snakes.seat.1.left").exists)
            XCTAssertFalse(element(app, "clock.turn.1").exists)
            XCTAssertFalse(element(app, "clock.away.1").exists)
            XCTAssertTrue(element(app, "snakes.seat.1").exists)
            XCTAssertFalse(element(app, "snakes.result").exists)
            capture(app, "online-left-\(large ? "ax5" : "l")"); app.terminate()
        }
    }

    @MainActor func test_온라인_나가기에서_잃을_판돈과_계속을_확인한다() {
        for large in [false, true] {
            let app = open("online-leave", large: large)
            ready(app)
            app.buttons["snakes.leave"].tap()
            let stake = element(app, "snakes.leave.stake")
            XCTAssertTrue(stake.waitForExistence(timeout: 5))
            XCTAssertTrue(stake.label.contains("10,000"))
            for id in ["snakes.leave.confirm", "snakes.leave.continue"] {
                XCTAssertTrue(app.frame.contains(app.buttons[id].frame))
                XCTAssertFalse(app.buttons[id].frame.intersects(stake.frame))
            }
            capture(app, "online-leave-\(large ? "ax5" : "l")")
            app.buttons["snakes.leave.continue"].tap()
            XCTAssertFalse(stake.exists)
            XCTAssertEqual(element(app, "snakes.fixture.choice").value as? String, "")
            app.buttons["snakes.leave"].tap(); app.buttons["snakes.leave.confirm"].tap()
            XCTAssertEqual(element(app, "snakes.fixture.choice").value as? String, "leave")
            app.terminate()
        }
    }

    @MainActor func test_온라인_이김과_나감과_혼자_남은_결과는_손익과_대기실만_보인다() {
        for large in [false, true] {
            for (scene, money) in [("online-result-win", "+20,000"), ("online-result-lost", "−10,000"), ("online-last", "+10,000")] {
                let app = open(scene, large: large)
                let room = app.buttons["snakes.result.room"]
                XCTAssertTrue(room.waitForExistence(timeout: 20))
                XCTAssertEqual(room.label, "대기실로")
                XCTAssertFalse(app.buttons["snakes.result.again"].exists)
                XCTAssertFalse(element(app, "snakes.result.reward").exists)
                let net = element(app, "snakes.result.net")
                for _ in 0..<5 { if net.isHittable { break }; app.scrollViews.firstMatch.swipeUp() }
                XCTAssertTrue(net.label.contains(money), net.label)
                XCTAssertTrue(app.frame.contains(room.frame))
                XCTAssertFalse(room.frame.intersects(net.frame))
                capture(app, "\(scene)-\(large ? "ax5" : "l")")
                room.tap()
                XCTAssertEqual(element(app, "snakes.fixture.choice").value as? String, "leave")
                app.terminate()
            }
        }
    }

    @MainActor func test_두명_세명_네명_명패와_굴리기_상태다() {
        for (scene, count) in [("two-my-turn", 2), ("three-my-turn", 3), ("four-my-turn", 4)] {
            let app = open(scene)
            ready(app)
            for id in ["snakes.table","snakes.board","snakes.dice"] { XCTAssertTrue(element(app,id).exists,id) }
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
                XCTAssertLessThanOrEqual(element(app,"snakes.result.reward").frame.maxY,app.scrollViews.firstMatch.frame.maxY)
            }
            capture(app, scene)
            app.buttons["snakes.result.again"].tap()
            XCTAssertEqual(element(app, "snakes.fixture.choice").value as? String, "again")
            app.buttons["snakes.leave"].tap()
            XCTAssertEqual(element(app, "snakes.fixture.choice").value as? String, "leave")
            app.terminate()
        }
    }

    @MainActor func test_판을_핀치로_확대하고_두_손가락으로_돌리며_원래대로_돌아온다() {
        let app = open("two-my-turn")
        ready(app)
        let board = element(app, "snakes.board")
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        let reset = app.buttons["snakes.board.reset"]
        XCTAssertFalse(reset.exists)
        board.pinch(withScale: 2.4, velocity: 1.5)
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        capture(app, "board-zoomed")
        reset.tap()
        XCTAssertFalse(reset.waitForExistence(timeout: 2))
        board.rotate(.pi / 3, withVelocity: 1.2)
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        capture(app, "board-rotated")
        board.doubleTap()
        XCTAssertFalse(reset.waitForExistence(timeout: 2))
    }

    @MainActor func test_판에서_나가기는_한번_확인한다() {
        let app = open("two-my-turn")
        ready(app)
        app.buttons["snakes.leave"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        app.alerts.buttons["나가기"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
        let choice = element(app, "snakes.fixture.choice")
        let left = expectation(for: NSPredicate(format: "value == %@", "leave"), evaluatedWith: choice)
        XCTAssertEqual(XCTWaiter.wait(for: [left], timeout: 3), .completed)
    }

    @MainActor func test_메뉴는_컴퓨터와_맵을_고른다() {
        let app = open("menu")
        XCTAssertTrue(app.buttons["menu.snakes.bot"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["snakes.menu.start"].exists)
        // 온라인 대전 카드가 컴퓨터 대전 카드 아래에 있다(21b).
        XCTAssertTrue(app.buttons["menu.snakes.online"].exists)
        app.buttons["menu.snakes.bot"].tap()
        app.revealSnakesMap(app.buttons["menu.snakes.map.random"])
        app.buttons["menu.snakes.map.random"].tap()
        XCTAssertTrue(app.buttons["menu.snakes.map.random"].isSelected)
        app.revealMenuElement(app.buttons["snakes.menu.start"])
        app.buttons["snakes.menu.start"].tap()
        XCTAssertEqual(element(app, "snakes.fixture.choice").value as? String, "start:1:random")
        for map in ["gym", "ice", "pool", "workshop", "moon", "random"] {
            app.revealSnakesMap(app.buttons["menu.snakes.map.\(map)"])
            app.buttons["menu.snakes.map.\(map)"].tap()
            XCTAssertTrue(app.buttons["menu.snakes.map.\(map)"].isSelected)
            app.revealMenuElement(app.buttons["snakes.menu.computers.3"])
            app.buttons["snakes.menu.computers.3"].tap()
            app.revealMenuElement(app.buttons["snakes.menu.start"])
            app.buttons["snakes.menu.start"].tap()
            XCTAssertEqual(element(app, "snakes.fixture.choice").value as? String, "start:3:\(map)")
        }
        capture(app, "menu")
        app.revealMenuElement(app.buttons["snakes.menu.resume"])
        app.buttons["snakes.menu.resume"].tap()
        XCTAssertEqual(element(app, "snakes.fixture.choice").value as? String, "resume")
        app.buttons["snakes.menu.back"].tap()
        XCTAssertEqual(element(app, "snakes.fixture.choice").value as? String, "back")
        app.revealMenuElement(app.buttons["menu.snakes.online"])
        app.buttons["menu.snakes.online"].tap()
        XCTAssertEqual(element(app, "snakes.fixture.choice").value as? String, "online")
        app.revealMenuElement(app.buttons["snakes.menu.guide"])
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

    @MainActor func test_다섯_맵의_장면_프레임_간격을_기록한다() throws {
        for (map,scene) in [("gym","climb"),("ice","ice-slide"),("pool","wave"),("workshop","conveyor"),("moon","crater")] {
            let app = open(scene,reduced: false,measure: true)
            let measured = element(app,"snakes.fixture.metrics")
            XCTAssertTrue(measured.waitForExistence(timeout: 20))
            let text = try XCTUnwrap(measured.value as? String)
            let attachment = XCTAttachment(string: text)
            attachment.name = "snakes-metrics-\(map)"; attachment.lifetime = .keepAlways; add(attachment)
            capture(app,"measured-\(map)"); app.terminate()
        }
    }

    @MainActor func test_가장_큰_글자의_메뉴와_결과에서도_단추를_누른다() {
        let menu = open("menu",large: true)
        let bot = menu.buttons["menu.snakes.bot"]
        menu.revealMenuElement(bot)
        bot.tap()
        let start = menu.buttons["snakes.menu.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertEqual(menu.buttons["snakes.menu.computers.1"].frame.height,menu.buttons["snakes.menu.computers.2"].frame.height,accuracy: 1)
        capture(menu,"menu-ax5-top")
        menu.revealMenuElement(menu.buttons["snakes.menu.computers.3"])
        menu.buttons["snakes.menu.computers.3"].tap()
        let moon = menu.buttons["menu.snakes.map.moon"]
        menu.revealSnakesMap(moon)
        XCTAssertTrue(moon.isHittable)
        moon.tap()
        menu.revealMenuElement(start)
        XCTAssertTrue(menu.frame.contains(start.frame))
        start.tap()
        XCTAssertEqual(element(menu,"snakes.fixture.choice").value as? String,"start:3:moon")
        capture(menu,"menu-ax5"); menu.terminate()

        let result = open("won-four",large: true)
        let again = result.buttons["snakes.result.again"], leave = result.buttons["snakes.leave"]
        XCTAssertTrue(again.waitForExistence(timeout: 20))
        XCTAssertTrue(result.frame.contains(again.frame))
        XCTAssertTrue(result.frame.contains(leave.frame))
        XCTAssertFalse(again.frame.intersects(leave.frame))
        capture(result,"won-four-ax5")
        again.tap()
        XCTAssertEqual(element(result,"snakes.fixture.choice").value as? String,"again")
        leave.tap()
        XCTAssertEqual(element(result,"snakes.fixture.choice").value as? String,"leave")
    }
}
