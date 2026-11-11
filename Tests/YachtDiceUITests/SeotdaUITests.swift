import XCTest

final class SeotdaUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor func test_나갈_때_추가로_내는_돈과_돌려받을_돈을_구별한다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-seotdaFixture", "online-leave", "-seotdaReduceMotion"]
        app.launch()
        XCTAssertTrue(app.buttons["seotda.leave"].waitForExistence(timeout: 10))
        app.buttons["seotda.leave"].tap()
        let cost = item(app, "seotda.leave.cost")
        XCTAssertTrue(cost.waitForExistence(timeout: 3))
        XCTAssertTrue(cost.label.contains("19만 원") && cost.label.contains("더 낸다"), cost.label)
        XCTAssertEqual(item(app, "seotda.leave.returned").label, "돌려받을 판 칩 30만 원")
        capture(app, "p22-seotda-leave")
    }

    @MainActor private func launch(_ scene: String, large: Bool = false, reduced: Bool = true, hold: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-seotdaFixture", scene,
                               "-UIPreferredContentSizeCategoryName", large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
        if reduced { app.launchArguments.append("-seotdaReduceMotion") }
        if hold { app.launchArguments.append("-seotdaHoldShowdown") }
        app.launch()
        return app
    }

    private func item(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor private func reveal(_ app: XCUIApplication, _ element: XCUIElement, nested: Bool = false) {
        for _ in 0..<40 {
            let visible = app.scrollViews.firstMatch.frame.intersection(app.windows.firstMatch.frame).insetBy(dx: 0, dy: 10)
            if element.exists && element.isHittable && visible.contains(element.frame) { return }
            let scroll = app.scrollViews.firstMatch
            // 화면 밖이라 아직 접근성에 잡히지 않은 아래쪽 요소는 위치를 모르므로 화면 절반씩 아래로 넘긴다.
            // 멀리 있는 요소(큰 글자의 긴 족보)는 화면 높이의 60%까지 한 번에 옮기고, 가까우면 남은 거리만 옮긴다.
            let step = max(140, visible.height * 0.6)
            let delta = !element.exists
                ? -min(300, visible.height / 2)
                : element.frame.minY < visible.minY
                    ? min(step, visible.minY - element.frame.minY + 12)
                    : -min(step, max(0, element.frame.maxY - visible.maxY + 12))
            // 대상을 지나치지 않게 필요한 거리만 옮긴다. 안쪽 목록이 있으면 바깥 가장자리를 끈다.
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: nested ? 0.01 : 0.5, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: delta)),
                        withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        XCTFail("요소를 화면 안에 펼치지 못했다: \(element.identifier)")
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "seotda-" + name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor func test_낱장_패는_소유자와_순서와_펼침을_읽는다() {
        let app = launch("second-round")
        XCTAssertTrue(item(app, "seotda.fixture.ready").waitForExistence(timeout: 8))
        let first = app.buttons["seotda.myCard.0"], second = app.buttons["seotda.myCard.1"]
        XCTAssertEqual(first.label, "내 패 첫째 장, 덮임")
        XCTAssertEqual(second.label, "내 패 둘째 장, 덮임")
        first.tap()
        XCTAssertEqual(first.label, "내 패 첫째 장, 1월 광")
        second.tap()
        XCTAssertEqual(second.label, "내 패 둘째 장, 8월 광")
    }

    @MainActor func test_첫_패_배지는_내_패부터_읽는다() {
        let app = launch("two-my-turn")
        XCTAssertTrue(item(app, "seotda.fixture.ready").waitForExistence(timeout: 8))
        app.buttons["seotda.myCard.0"].tap()
        let badge = app.buttons["seotda.firstOutcome.badge"]
        XCTAssertTrue(badge.waitForExistence(timeout: 3))
        XCTAssertTrue(badge.label.hasPrefix("내 패 8월 광"))
    }

    @MainActor func test_공개된_내_카드는_상대_카드와_구별해_읽는다() {
        let app = launch("showdown-folded", hold: true)
        XCTAssertTrue(item(app, "seotda.showdown.hand.2").waitForExistence(timeout: 8))
        XCTAssertEqual(item(app, "seotda.seat.0.card.0").label, "내 패 첫째 장, 3월 광")
        XCTAssertEqual(item(app, "seotda.seat.0.card.1").label, "내 패 둘째 장, 8월 광")
        XCTAssertEqual(item(app, "seotda.seat.1.card.0").label, "덮인 패")
        XCTAssertFalse(item(app, "seotda.seat.2.card.0").label.hasPrefix("내 패"))
    }

    @MainActor func test_첫_패를_편_뒤에만_가능한_족보_배지를_보인다() {
        let app = launch("two-my-turn")
        XCTAssertTrue(item(app, "seotda.fixture.ready").waitForExistence(timeout: 8))
        let badge = item(app, "seotda.firstOutcome.badge")
        XCTAssertFalse(badge.exists)
        app.buttons["seotda.myCard.0"].tap()
        XCTAssertTrue(badge.waitForExistence(timeout: 3))
        XCTAssertTrue(badge.label.contains("8월 광"))
        XCTAssertTrue(badge.label.contains("12가지"))
        XCTAssertTrue(badge.label.contains("38광땡 1단계"))
        XCTAssertTrue(badge.label.contains("8끗 외 6가지"))
        XCTAssertFalse(item(app, "seotda.myHand").exists)
        capture(app, "first-badge-L")
    }

    @MainActor func test_꺼진_베팅은_금액을_숨기고_단추_크기를_유지한다() {
        for large in [false, true] {
            for scene in ["four-my-turn", "opponent-turn"] {
                let app = launch(scene, large: large)
                XCTAssertTrue(item(app, "seotda.fixture.ready").waitForExistence(timeout: 8))
                var disabled = 0
                for (move, title) in [("die", "다이"), ("check", "체크"), ("call", "콜"), ("ttadang", "따당"), ("half", "하프")] {
                    let button = app.buttons["seotda.button.\(move)"]
                    if large { reveal(app, button) }
                    XCTAssertTrue(app.windows.firstMatch.frame.contains(button.frame))
                    if !button.isEnabled {
                        disabled += 1
                        XCTAssertEqual(button.label, title)
                        XCTAssertEqual(button.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "원")).count, 0)
                    } else {
                        XCTAssertTrue(button.label.contains("원"))
                    }
                    XCTAssertEqual(button.frame.height, app.buttons["seotda.button.call"].frame.height, accuracy: 1)
                }
                XCTAssertGreaterThan(disabled, 0)
                capture(app, "disabled-bets-\(scene)-\(large ? "AX5" : "L")")
                app.terminate()
            }
        }
    }

    @MainActor func test_컴퓨터_판_나가기는_패배와_이어하기_삭제를_알린다() {
        for large in [false, true] {
            let app = launch("two-my-turn", large: large)
            XCTAssertTrue(item(app, "seotda.fixture.ready").waitForExistence(timeout: 8))
            app.buttons["seotda.leave"].tap()
            let message = app.staticTexts["진 것으로 끝나고 이어 하기가 지워진다."]
            XCTAssertTrue(message.waitForExistence(timeout: 3))
            let confirm = app.buttons["seotda.leave.confirm"].firstMatch
            XCTAssertTrue(app.windows.firstMatch.frame.contains(message.frame))
            XCTAssertFalse(message.frame.intersects(confirm.frame))
            XCTAssertTrue(confirm.isHittable)
            capture(app, "local-leave-\(large ? "AX5" : "L")")
            app.terminate()
        }
    }

    @MainActor func test_보상_상한은_L과_AX5에서_오늘_합계와_재충전_시간을_보인다() {
        for large in [false, true] {
            let app = launch("reward-capped", large: large)
            XCTAssertTrue(item(app, "seotda.result").waitForExistence(timeout: 12))
            let title = item(app, "seotda.result.rewardLimit.title")
            let amount = item(app, "seotda.result.rewardLimit.amount")
            let reset = item(app, "seotda.result.rewardLimit.reset")
            XCTAssertTrue(title.exists)
            XCTAssertEqual(title.label, "오늘 받을 수 있는 보상을 다 받았다")
            XCTAssertEqual(amount.label, "오늘 받은 보상 50만 원 / 50만 원")
            XCTAssertEqual(reset.label, "내일 0시에 다시 채워진다")
            XCTAssertFalse(item(app, "seotda.result.reward").exists)
            for notice in [title, amount, reset] {
                reveal(app, notice)
                XCTAssertTrue(app.windows.firstMatch.frame.contains(notice.frame))
                for other in [title, amount, reset] where other.identifier != notice.identifier {
                    XCTAssertFalse(notice.frame.intersects(other.frame))
                }
                XCTAssertFalse(notice.frame.intersects(app.buttons["seotda.result.again"].frame))
                XCTAssertFalse(notice.frame.intersects(app.buttons["seotda.leave"].frame))
            }
            capture(app, "reward-capped-\(large ? "AX5" : "L")")
            let again = app.buttons["seotda.result.again"]
            reveal(app, again)
            again.tap()
            XCTAssertEqual(item(app, "seotda.fixture.choice").value as? String, "again")
            app.terminate()
        }
    }

    @MainActor func test_배지와_편_패로_목록을_열고_순위와_장수를_읽고_닫는다() {
        let app = launch("two-my-turn")
        XCTAssertTrue(item(app, "seotda.fixture.ready").waitForExistence(timeout: 8))
        app.buttons["seotda.myCard.0"].tap()
        let cardFrame = app.buttons["seotda.myCard.0"].frame
        let betFrame = app.buttons["seotda.button.check"].frame
        app.buttons["seotda.firstOutcome.badge"].tap()
        let list = app.scrollViews["seotda.firstOutcome.list"]
        XCTAssertTrue(list.waitForExistence(timeout: 3))
        let rows = list.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "seotda.firstOutcome.row."))
        XCTAssertEqual(rows.count, 12)
        XCTAssertEqual(rows.element(boundBy: 0).label, "38광땡, 28단계 가운데 1단계, 남은 패 1장")
        XCTAssertEqual(app.buttons["seotda.myCard.0"].frame, cardFrame)
        XCTAssertEqual(app.buttons["seotda.button.check"].frame, betFrame)
        capture(app, "first-list-L")
        list.swipeUp()
        XCTAssertTrue(item(app, "seotda.firstOutcome.row.28-1").isHittable)
        app.buttons["seotda.firstOutcome.close"].tap()
        XCTAssertFalse(list.exists)
        app.buttons["seotda.myCard.0"].tap()
        XCTAssertTrue(list.waitForExistence(timeout: 3))
        item(app, "seotda.pot").tap()
        XCTAssertFalse(list.exists)
    }

    @MainActor func test_둘째_패는_실제_단계로_확정하고_새_판은_목록까지_초기화한다() {
        let app = launch("second-round")
        XCTAssertTrue(item(app, "seotda.fixture.ready").waitForExistence(timeout: 8))
        app.buttons["seotda.myCard.0"].tap()
        app.buttons["seotda.firstOutcome.badge"].tap()
        let list = app.scrollViews["seotda.firstOutcome.list"]
        XCTAssertTrue(list.waitForExistence(timeout: 3))
        XCTAssertTrue(item(app, "seotda.firstOutcome.row.2-1").label.contains("13광땡"))
        XCTAssertTrue(item(app, "seotda.firstOutcome.row.2-2").label.contains("18광땡"))
        app.buttons["seotda.myCard.1"].tap()
        XCTAssertFalse(item(app, "seotda.firstOutcome.badge").exists)
        XCTAssertFalse(list.exists)
        let hand = item(app, "seotda.myHand")
        XCTAssertTrue(hand.waitForExistence(timeout: 3))
        XCTAssertEqual(hand.label, "내 패 18광땡, 28단계 가운데 2단계")
        capture(app, "first-confirmed-L")
        app.buttons["seotda.fixture.next"].tap()
        XCTAssertTrue(item(app, "seotda.fixture.ready").waitForExistence(timeout: 8))
        XCTAssertFalse(hand.exists)
        XCTAssertFalse(item(app, "seotda.firstOutcome.badge").exists)
        app.buttons["seotda.myCard.0"].tap()
        XCTAssertTrue(item(app, "seotda.firstOutcome.badge").exists)
        XCTAssertFalse(list.exists)
        app.buttons["seotda.firstOutcome.badge"].tap()
        app.buttons["seotda.fixture.next"].tap()
        XCTAssertTrue(item(app, "seotda.fixture.ready").waitForExistence(timeout: 8))
        app.buttons["seotda.myCard.0"].tap()
        XCTAssertFalse(list.exists)
        app.buttons["seotda.firstOutcome.badge"].tap()
        app.buttons["seotda.button.check"].tap()
        XCTAssertFalse(list.exists)
        XCTAssertTrue(hand.exists)
        XCTAssertEqual(item(app, "seotda.fixture.choice").value as? String, "bet:check")
    }

    @MainActor func test_온라인과_상대_차례에서도_첫_패_후보와_특수패를_읽는다() {
        for scene in ["online-my-turn", "opponent-turn"] {
            let app = launch(scene)
            XCTAssertTrue(item(app, "seotda.fixture.ready").waitForExistence(timeout: 8))
            app.buttons["seotda.myCard.0"].tap()
            let badge = app.buttons["seotda.firstOutcome.badge"]
            XCTAssertTrue(badge.label.contains("13가지"))
            capture(app, "first-\(scene)-badge-L")
            badge.tap()
            let list = app.scrollViews["seotda.firstOutcome.list"]
            XCTAssertTrue(list.waitForExistence(timeout: 3))
            let first = item(app, "seotda.firstOutcome.row.1-1")
            XCTAssertTrue(first.isHittable)
            XCTAssertTrue(list.frame.contains(first.frame))
            capture(app, "first-\(scene)-list-L")
            let rows = list.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "seotda.firstOutcome.row."))
            XCTAssertEqual(rows.count, 13)
            for _ in 0..<8 where !item(app, "seotda.firstOutcome.row.28-1").isHittable { list.swipeUp() }
            XCTAssertTrue(item(app, "seotda.firstOutcome.row.28-1").label.contains("땡잡이"))
            XCTAssertTrue(item(app, "seotda.firstOutcome.row.28-1").label.contains("1–9땡을 잡는다"))
            XCTAssertTrue(item(app, "seotda.firstOutcome.row.28-2").exists)
            capture(app, "first-\(scene)-special-L")
            app.terminate()
        }
    }

    @MainActor func test_첫_패_목록과_배지는_L과_AX5에서_자리와_베팅을_가리지_않는다() {
        for large in [false, true] {
            for (scene, count) in [("two-my-turn", 2), ("four-my-turn", 4), ("online-my-turn", 4)] {
                let app = launch(scene, large: large)
                XCTAssertTrue(item(app, "seotda.fixture.ready").waitForExistence(timeout: 8))
                let first = app.buttons["seotda.myCard.0"]
                if large { reveal(app, first) }
                first.tap()
                let badge = app.buttons["seotda.firstOutcome.badge"]
                if large { reveal(app, badge) }
                XCTAssertTrue(app.windows.firstMatch.frame.contains(badge.frame))
                XCTAssertFalse(badge.frame.intersects(first.frame))
                let suffix = "\(scene)-\(large ? "AX5" : "L")"
                capture(app, "first-badge-\(suffix)")
                let controls = ["seotda.myCard.0", "seotda.myCard.1", "seotda.pot"]
                    + (0..<count).flatMap { ["seotda.seat.\($0)", "seotda.seat.\($0).chips", "seotda.seat.\($0).bet"] }
                    + ["die", "check", "call", "ttadang", "half"].map { "seotda.button.\($0)" }
                let before = controls.map { item(app, $0).frame }
                badge.tap()
                let list = app.scrollViews["seotda.firstOutcome.list"]
                XCTAssertTrue(list.waitForExistence(timeout: 3))
                if large { reveal(app, list, nested: true) }
                XCTAssertTrue(app.windows.firstMatch.frame.contains(list.frame))
                let rows = list.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "seotda.firstOutcome.row."))
                capture(app, "first-list-\(suffix)")
                XCTAssertTrue(list.frame.contains(rows.element(boundBy: 0).frame), "첫 행 \(rows.element(boundBy: 0).frame)이 목록 \(list.frame) 안에 들어와야 한다")
                if !large {
                    let panel = list.frame.union(app.buttons["seotda.firstOutcome.close"].frame)
                    for (index, id) in controls.enumerated() {
                        XCTAssertEqual(item(app, id).frame, before[index], id)
                        XCTAssertFalse(panel.intersects(item(app, id).frame), "\(id)의 영역 \(item(app, id).frame)이 목록 \(panel)과 겹친다")
                    }
                }
                if large {
                    for move in ["die", "check", "call", "ttadang", "half"] {
                        let button = app.buttons["seotda.button.\(move)"]
                        reveal(app, button, nested: true)
                        XCTAssertTrue(app.windows.firstMatch.frame.contains(button.frame))
                        // 화면 밖의 안쪽 ScrollView는 접근성 트리에서 빠진다. 남아 있으면 조작과 겹치지 않아야 한다.
                        if list.exists { XCTAssertFalse(button.frame.intersects(list.frame)) }
                    }
                    capture(app, "first-actions-\(suffix)")
                }
                app.terminate()
            }
        }
    }

    @MainActor func test_동작_줄이기와_AX5에서도_첫_패_목록을_닫고_끌어_확정한다() {
        for (large, reduced) in [(false, false), (false, true), (true, true)] {
            let app = launch("second-round", large: large, reduced: reduced)
            XCTAssertTrue(item(app, "seotda.fixture.ready").waitForExistence(timeout: 8))
            let first = app.buttons["seotda.myCard.0"]
            if large { reveal(app, first) }
            first.tap()
            let badge = app.buttons["seotda.firstOutcome.badge"]
            if large { reveal(app, badge) }
            badge.tap()
            let list = app.scrollViews["seotda.firstOutcome.list"]
            XCTAssertTrue(list.waitForExistence(timeout: 3))
            let close = app.buttons["seotda.firstOutcome.close"]
            if large { reveal(app, close, nested: true) }
            close.tap()
            XCTAssertFalse(list.exists)
            if large { reveal(app, first) }
            first.tap()
            XCTAssertTrue(list.waitForExistence(timeout: 3))
            let second = app.buttons["seotda.myCard.1"]
            second.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: second.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)))
            XCTAssertFalse(list.exists)
            XCTAssertFalse(badge.exists)
            let hand = item(app, "seotda.myHand")
            if large { reveal(app, hand) }
            XCTAssertTrue(app.windows.firstMatch.frame.contains(hand.frame))
            XCTAssertTrue(hand.label.contains("18광땡"))
            capture(app, "first-confirmed-\(large ? "AX5" : "L")-\(reduced ? "reduced" : "motion")")
            app.terminate()
        }
    }

    @MainActor func test_온라인_여섯_장면의_시계_접속_반환_손익을_읽는다() {
        for large in [false, true] {
            for scene in ["online-my-turn", "online-away", "online-leave", "online-house-win", "online-house-refund", "online-result"] {
                let app = launch(scene, large: large, reduced: !scene.contains("house"))
                XCTAssertTrue(item(app, "seotda.fixture.ready").waitForExistence(timeout: 15))
                let suffix = large ? "-AX5" : "-L"
                if scene != "online-leave" { capture(app, scene + suffix + "-top") }
                if scene == "online-my-turn" { capture(app, scene + suffix) }
                if scene == "online-away" {
                    if large { reveal(app, item(app, "clock.away.2")) }
                    capture(app, scene + suffix)
                }
                if scene == "online-result" {
                    XCTAssertEqual(item(app, "seotda.result.net").label, "3만 원 잃음")
                    XCTAssertFalse(app.buttons["seotda.result.again"].exists)
                    let room = app.buttons["seotda.result.room"]
                    reveal(app, room)
                    capture(app, scene + suffix)
                    room.tap()
                    XCTAssertEqual(item(app, "seotda.fixture.choice").value as? String, "leave")
                } else if scene == "online-leave" {
                    app.buttons["seotda.leave"].tap()
                    let returned = item(app, "seotda.leave.returned")
                    XCTAssertTrue(returned.waitForExistence(timeout: 3))
                    XCTAssertEqual(returned.label, "돌려받을 판 칩 30만 원")
                    let confirm = app.buttons["seotda.leave.confirm"].firstMatch
                    XCTAssertTrue(confirm.isHittable)
                    XCTAssertTrue(app.buttons["계속"].exists)
                    capture(app, scene + suffix)
                    confirm.tap()
                    let left = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "leave"), object: item(app, "seotda.fixture.choice"))
                    XCTAssertEqual(XCTWaiter.wait(for: [left], timeout: 3), .completed)
                } else {
                    let count = scene.contains("house") ? 3 : 4
                    if scene == "online-my-turn" || scene == "online-away" {
                        // 고정 장면의 차례 시계는 띄운 뒤 18초면 다 줄어든다. 좌석을 하나씩 펼치기 전에 먼저 확인한다.
                        let seat = scene == "online-my-turn" ? 0 : 2
                        let turn = item(app, "clock.turn.\(seat)")
                        if large { reveal(app, turn) }
                        XCTAssertTrue(turn.exists)
                        XCTAssertTrue(app.windows.firstMatch.frame.contains(turn.frame))
                        XCTAssertFalse(turn.frame.intersects(item(app, "seotda.seat.\(seat).chips").frame))
                        if scene == "online-away" {
                            let away = item(app, "clock.away.2")
                            XCTAssertTrue(away.exists)
                            XCTAssertFalse(away.frame.intersects(item(app, "seotda.seat.2").frame))
                        }
                    }
                    for seat in 0..<count {
                        let name = item(app, "seotda.seat.\(seat)")
                        if large { reveal(app, name) }
                        XCTAssertTrue(app.windows.firstMatch.frame.contains(name.frame))
                        let presence = item(app, "seotda.seat.\(seat).present")
                        XCTAssertEqual(presence.exists, seat == 0 || seat == 2)
                        if presence.exists { XCTAssertFalse(name.frame.intersects(presence.frame)) }
                        for field in ["chips", "bet"] {
                            let value = item(app, "seotda.seat.\(seat).\(field)")
                            if large { reveal(app, value) }
                            XCTAssertTrue(app.windows.firstMatch.frame.contains(value.frame))
                            if !large && seat != 0 { XCTAssertTrue(app.scrollViews.firstMatch.frame.contains(value.frame)) }
                        }
                        if scene.contains("house") {
                            let amounts = scene == "online-house-win" ? ["52만 원", "46만 원", "46만 원"] : ["49만 원", "49만 원", "49만 원"]
                            XCTAssertEqual(item(app, "seotda.seat.\(seat).chips").label, "판 칩 " + amounts[seat])
                        }
                    }
                    if scene != "online-my-turn" && scene != "online-away" { XCTAssertEqual(item(app, "seotda.pot").label, "판돈 3만 원") }
                    if scene != "online-my-turn" && scene != "online-away" { capture(app, scene + suffix) }
                    for move in ["die", "check", "call", "ttadang", "half"] {
                        let button = app.buttons["seotda.button.\(move)"]
                        if large { reveal(app, button) }
                        XCTAssertTrue(app.windows.firstMatch.frame.contains(button.frame))
                        for seat in 0..<count {
                            XCTAssertFalse(button.frame.intersects(item(app, "seotda.seat.\(seat)").frame))
                            let clock = item(app, "clock.turn.\(seat)")
                            if clock.exists { XCTAssertFalse(button.frame.intersects(clock.frame)) }
                        }
                    }
                    if large { capture(app, scene + suffix + "-actions") }
                }
                app.terminate()
            }
        }
    }

    @MainActor func test_온라인_공개_음성은_승자가_받는_판돈을_읽는다() {
        for (scene, announcement) in [("online-house-win", "나 장땡으로 이김, 판돈 6만 원"),
                                      ("online-house-refund", "컴퓨터 1 장땡으로 이김, 판돈 3만 원")] {
            let app = launch(scene, hold: true)
            let result = item(app, "seotda.showdown")
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", announcement), object: result)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 12), .completed)
            capture(app, scene + "-announcement")
            app.terminate()
        }
    }

    @MainActor func test_내_패_라벨과_특수패_안내의_선택을_읽는다() {
        for scene in ["my-ttaeng", "my-special"] {
            let app = launch(scene)
            XCTAssertTrue(item(app, "seotda.fixture.ready").waitForExistence(timeout: 8))
            app.buttons["seotda.myCard.0"].tap()
            app.buttons["seotda.myCard.1"].tap()
            XCTAssertEqual(item(app, "seotda.myHand").label, scene == "my-ttaeng" ? "내 패 9땡, 28단계 가운데 4단계" : "내 패 암행어사, 28단계 가운데 27단계")
            if scene == "my-special" {
                app.buttons["seotda.guide"].tap()
                let selected = item(app, "seotda.guide.special.amhaengeosa")
                reveal(app, selected)
                XCTAssertTrue(selected.isSelected)
                capture(app, "guide-special")
            }
            app.terminate()
        }
    }

    @MainActor func test_허브의_일곱째_게임을_누를_수_있다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter"]
        app.launch()
        XCTAssertTrue(app.buttons["hub.yacht"].waitForExistence(timeout: 8))
        reveal(app, app.buttons["hub.seotda"])
        XCTAssertTrue(app.buttons["hub.seotda"].isEnabled)
        capture(app, "hub")
    }

    @MainActor private func openSeotdaMenu(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["hub.yacht"].waitForExistence(timeout: 8))
        reveal(app, app.buttons["hub.seotda"])
        app.buttons["hub.seotda"].tap()
        XCTAssertTrue(app.buttons["menu.seotda.bot"].waitForExistence(timeout: 8))
    }

    @MainActor private func waitEnabled(_ element: XCUIElement, timeout: TimeInterval = 30) -> Bool {
        let done = expectation(for: NSPredicate(format: "exists == true AND isEnabled == true"), evaluatedWith: element)
        return XCTWaiter().wait(for: [done], timeout: timeout) == .completed
    }

    @MainActor func test_허브에서_컴퓨터_판을_열어_두고_나가면_저장_없이_메뉴로_간다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-instantComputer", "-seotdaReduceMotion",
                               "-openingComputerHand", "scissors"]
        app.launch()
        openSeotdaMenu(app)
        XCTAssertFalse(item(app, "seotda.menu.resume").exists)
        app.buttons["menu.seotda.bot"].tap()
        app.buttons["seotda.menu.computers.2"].tap()
        app.buttons["seotda.menu.level.easy"].tap()
        // 컴퓨터 둘은 가위를 낸다: 바위를 낸 내가 혼자 남아 방향을 고른다.
        XCTAssertTrue(app.buttons["multi.hand.rock"].waitForExistence(timeout: 8))
        XCTAssertFalse(item(app, "seotda.table").exists)
        app.buttons["multi.hand.rock"].tap()
        XCTAssertTrue(app.buttons["multi.direction.clockwise"].waitForExistence(timeout: 8))
        app.buttons["multi.direction.clockwise"].tap()
        XCTAssertTrue(item(app, "seotda.table").waitForExistence(timeout: 8))
        for seat in 0..<3 { XCTAssertTrue(item(app, "seotda.seat.\(seat)").exists) }
        XCTAssertFalse(item(app, "seotda.seat.3").exists)
        // 컴퓨터가 화면 재생을 기다려 두고 내 차례가 오면 단추가 켜진다. 다이하면 다음 판에서 다시 내 차례가 온다.
        XCTAssertTrue(waitEnabled(app.buttons["seotda.button.die"]))
        app.buttons["seotda.button.die"].tap()
        XCTAssertTrue(waitEnabled(app.buttons["seotda.button.die"]))
        app.buttons["seotda.leave"].tap()
        let confirmation = app.buttons["seotda.leave.confirm"].firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout: 4))
        confirmation.tap()
        XCTAssertTrue(app.buttons["menu.seotda.bot"].waitForExistence(timeout: 8))
        XCTAssertFalse(item(app, "seotda.menu.resume").exists)
    }

    @MainActor func test_앱을_다시_열면_섯다_판을_이어_한다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-instantComputer", "-seotdaReduceMotion",
                               "-openingComputerHand", "scissors"]
        app.launch()
        openSeotdaMenu(app)
        app.buttons["menu.seotda.bot"].tap()
        app.buttons["seotda.menu.computers.1"].tap()
        app.buttons["seotda.menu.level.normal"].tap()
        // 컴퓨터 하나는 두 사람 가위바위보다: 바위로 이기고 선을 고른다.
        XCTAssertTrue(app.buttons["opening.hand.rock"].waitForExistence(timeout: 8))
        app.buttons["opening.hand.rock"].tap()
        XCTAssertTrue(app.buttons["opening.first"].waitForExistence(timeout: 8))
        app.buttons["opening.first"].tap()
        XCTAssertTrue(waitEnabled(app.buttons["seotda.button.die"]))
        app.terminate()
        app.launchArguments = ["-noPush", "-noGameCenter", "-instantComputer", "-seotdaReduceMotion"]
        app.launch()
        openSeotdaMenu(app)
        let resume = item(app, "seotda.menu.resume")
        XCTAssertTrue(resume.waitForExistence(timeout: 4))
        XCTAssertTrue(resume.label.contains("컴퓨터 1명 · 보통"))
        resume.tap()
        XCTAssertTrue(item(app, "seotda.table").waitForExistence(timeout: 8))
        XCTAssertTrue(item(app, "seotda.seat.1").exists)
        XCTAssertFalse(item(app, "seotda.seat.2").exists)
        XCTAssertTrue(waitEnabled(app.buttons["seotda.button.die"]))
    }

    @MainActor func test_두세네_자리와_베팅_금액_활성을_모형대로_그린다() {
        for (scene, count) in [("two-my-turn", 2), ("three-my-turn", 3), ("four-my-turn", 4)] {
            let app = launch(scene)
            XCTAssertTrue(app.buttons["seotda.button.die"].waitForExistence(timeout: 8))
            XCTAssertTrue(item(app, "seotda.fixture.ready").waitForExistence(timeout: 8))
            for seat in 0..<count { XCTAssertTrue(item(app, "seotda.seat.\(seat)").exists) }
            XCTAssertFalse(item(app, "seotda.seat.\(count)").exists)
            XCTAssertTrue(app.buttons["seotda.button.die"].isEnabled)
            XCTAssertEqual(app.buttons["seotda.button.check"].isEnabled, count != 4)
            let call = app.buttons["seotda.button.call"]
            if call.isEnabled { XCTAssertTrue(call.label.contains(count == 4 ? "2만 원" : "0원")) }
            else { XCTAssertEqual(call.label, "콜") }
            XCTAssertTrue(app.buttons["seotda.button.ttadang"].label.contains(count == 4 ? "4만 원" : "2만 원"))
            let window = app.windows.firstMatch.frame
            for move in ["die", "check", "call", "ttadang", "half"] {
                let button = app.buttons["seotda.button.\(move)"]
                XCTAssertTrue(window.contains(button.frame))
                if button.isEnabled { XCTAssertTrue(button.isHittable) }
                for seat in 0..<count {
                    XCTAssertFalse(button.frame.intersects(item(app, "seotda.seat.\(seat)").frame))
                }
            }
            for seat in 0..<count {
                for suffix in ["chips", "bet"] {
                    let field = item(app, "seotda.seat.\(seat).\(suffix)")
                    XCTAssertTrue(window.contains(field.frame))
                    let visible = seat == 0 ? window : app.scrollViews.firstMatch.frame
                    XCTAssertTrue(visible.contains(field.frame))
                    for move in ["die", "check", "call", "ttadang", "half"] {
                        XCTAssertFalse(field.frame.intersects(app.buttons["seotda.button.\(move)"].frame))
                    }
                }
            }
            if count == 4 {
                XCTAssertTrue(app.scrollViews.firstMatch.frame.contains(item(app, "seotda.seat.3.folded").frame))
            }
            capture(app, "\(count)-L")
            app.terminate()
        }
    }

    @MainActor func test_누르기와_끌기로_내_패를_펴고_족보를_연다() {
        let app = launch("second-round")
        XCTAssertTrue(item(app, "seotda.fixture.ready").waitForExistence(timeout: 8))
        let first = app.buttons["seotda.myCard.0"]
        let second = app.buttons["seotda.myCard.1"]
        XCTAssertEqual(first.label, "내 패 첫째 장, 덮임")
        first.tap()
        XCTAssertEqual(first.label, "내 패 첫째 장, 1월 광")
        XCTAssertFalse(item(app, "seotda.myHand").exists)
        second.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: second.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)))
        XCTAssertTrue(item(app, "seotda.myHand").waitForExistence(timeout: 3))
        XCTAssertTrue(item(app, "seotda.myHand").label.contains("18광땡"))
        app.buttons["seotda.guide"].tap()
        XCTAssertTrue(item(app, "seotda.guideSheet").waitForExistence(timeout: 3))
        let selected = item(app, "seotda.guide.step.2")
        reveal(app, selected)
        XCTAssertTrue(selected.isSelected)
        capture(app, "guide")
    }

    @MainActor func test_덮인_패에서도_베팅하고_새_판은_다시_덮는다() {
        let app = launch("second-round")
        XCTAssertTrue(item(app, "seotda.fixture.ready").waitForExistence(timeout: 8))
        app.buttons["seotda.button.check"].tap()
        XCTAssertEqual(item(app, "seotda.fixture.choice").value as? String, "bet:check")
        XCTAssertEqual(app.buttons["seotda.myCard.0"].label, "내 패 첫째 장, 1월 광")
        app.buttons["seotda.fixture.next"].tap()
        XCTAssertTrue(item(app, "seotda.fixture.ready").waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["seotda.myCard.0"].label, "내 패 첫째 장, 덮임")
        XCTAssertFalse(item(app, "seotda.myHand").exists)
    }

    @MainActor func test_공개_잡기_재경기_혼자남음을_구분한다() {
        for scene in ["showdown-win", "showdown-lose", "catch-amhaeng", "catch-ttaeng", "rematch-gusa", "rematch-tie", "uncontested"] {
            let app = launch(scene, reduced: false, hold: true)
            let comparison = item(app, "seotda.showdown")
            if scene == "uncontested" {
                XCTAssertTrue(item(app, "seotda.payout").waitForExistence(timeout: 8))
                XCTAssertFalse(comparison.exists)
                XCTAssertFalse(item(app, "seotda.showdown.hand.0").exists)
            } else {
                XCTAssertTrue(comparison.waitForExistence(timeout: 8))
                XCTAssertTrue(item(app, "seotda.showdown.hand.1").waitForExistence(timeout: 8))
                if scene.hasPrefix("catch") { XCTAssertTrue(item(app, "seotda.catch").waitForExistence(timeout: 8)) }
                if scene.hasPrefix("rematch") {
                    XCTAssertTrue(item(app, "seotda.rematch").waitForExistence(timeout: 8))
                    XCTAssertTrue(item(app, "seotda.pot").label.contains("2만 원"))
                }
            }
            capture(app, scene)
            if scene != "uncontested" {
                reveal(app, item(app, "seotda.showdown.hand.0"))
                capture(app, scene + "-ladder")
            }
            app.terminate()
        }
    }

    @MainActor func test_다이한_패는_공개하지_않고_동작줄이기에서도_광땡을_보인다() {
        for reduced in [false, true] {
            let app = launch("showdown-folded", reduced: reduced, hold: true)
            XCTAssertTrue(item(app, "seotda.showdown.hand.2").waitForExistence(timeout: 8))
            XCTAssertFalse(item(app, "seotda.showdown.hand.1").exists)
            XCTAssertEqual(item(app, "seotda.seat.1.card.0").label, "덮인 패")
            XCTAssertTrue(item(app, "seotda.showdown.hand.0").label.contains("38광땡"))
            capture(app, reduced ? "gwang-reduced" : "gwang-folded")
            app.terminate()
        }
    }

    @MainActor func test_경기_결과와_다시하기_나가기를_전달한다() {
        for scene in ["match-won", "match-lost"] {
            let app = launch(scene)
            XCTAssertTrue(item(app, "seotda.result").waitForExistence(timeout: 12))
            if scene == "match-won" { XCTAssertTrue(item(app, "seotda.result.reward").label.contains("2만 5,000원")) }
            app.buttons["seotda.result.again"].tap()
            XCTAssertEqual(item(app, "seotda.fixture.choice").value as? String, "again")
            capture(app, scene)
            app.buttons["seotda.leave"].tap()
            XCTAssertEqual(item(app, "seotda.fixture.choice").value as? String, "leave")
            app.terminate()
        }
    }

    @MainActor func test_메뉴의_컴퓨터_수와_단계를_선택하고_이어하기와_출처를_연다() {
        let app = launch("menu")
        XCTAssertTrue(app.buttons["menu.seotda.bot"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["seotda.menu.level.normal"].exists)
        app.buttons["menu.seotda.bot"].tap()
        app.buttons["seotda.menu.level.normal"].tap()
        XCTAssertEqual(item(app, "seotda.fixture.choice").value as? String, "start:1:normal")
        for computers in 1...3 {
            app.buttons["seotda.menu.computers.\(computers)"].tap()
            for level in ["easy", "normal", "hard"] {
                app.buttons["seotda.menu.level.\(level)"].tap()
                XCTAssertEqual(item(app, "seotda.fixture.choice").value as? String, "start:\(computers):\(level)")
            }
        }
        capture(app, "menu")
        reveal(app, app.buttons["seotda.menu.resume"])
        app.buttons["seotda.menu.resume"].tap()
        XCTAssertEqual(item(app, "seotda.fixture.choice").value as? String, "resume")
        reveal(app, app.buttons["seotda.menu.attribution"])
        app.buttons["seotda.menu.attribution"].tap()
        XCTAssertTrue(item(app, "hwatu.credits.author").waitForExistence(timeout: 4))
    }

    @MainActor func test_AX5의_메뉴_족보_결과와_나가기_확인을_읽는다() {
        let menu = launch("menu", large: true)
        let bot = menu.buttons["menu.seotda.bot"]
        menu.revealMenuElement(bot)
        capture(menu, "menu-AX5-collapsed")
        bot.tap()
        menu.revealMenuElement(menu.buttons["seotda.menu.level.hard"])
        XCTAssertTrue(menu.windows.firstMatch.frame.contains(menu.buttons["seotda.menu.level.hard"].frame))
        capture(menu, "menu-AX5-expanded")
        reveal(menu, menu.buttons["seotda.menu.guide"])
        menu.buttons["seotda.menu.guide"].tap()
        XCTAssertTrue(item(menu, "seotda.guideSheet").waitForExistence(timeout: 4))
        capture(menu, "guide-AX5")
        reveal(menu, item(menu, "seotda.guide.step.28"))
        capture(menu, "guide-AX5-bottom")
        menu.terminate()
        let result = launch("match-won", large: true)
        XCTAssertTrue(item(result, "seotda.result").waitForExistence(timeout: 12))
        reveal(result, result.buttons["seotda.result.again"])
        capture(result, "result-AX5")
        result.terminate()
        let table = launch("two-my-turn")
        XCTAssertTrue(item(table, "seotda.fixture.ready").waitForExistence(timeout: 8))
        table.buttons["seotda.leave"].tap()
        let confirmation = table.buttons["seotda.leave.confirm"].firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout: 3))
        XCTAssertEqual(item(table, "seotda.fixture.choice").value as? String, "")
        XCTAssertTrue(confirmation.isHittable)
        capture(table, "leave-confirm")
        confirmation.tap()
        let left = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "leave"),
                                             object: item(table, "seotda.fixture.choice"))
        XCTAssertEqual(XCTWaiter.wait(for: [left], timeout: 3), .completed)
    }

    @MainActor func test_AX5에서도_자리와_다섯_단추가_겹치지_않고_모두_닿는다() {
        for (scene, count) in [("two-my-turn", 2), ("three-my-turn", 3), ("four-my-turn", 4)] {
            let app = launch(scene, large: true)
            XCTAssertTrue(item(app, "seotda.fixture.ready").waitForExistence(timeout: 8))
            capture(app, "\(count)-AX5-top")
            for seat in 0..<count {
                let name = item(app, "seotda.seat.\(seat)")
                reveal(app, name)
                XCTAssertTrue(app.windows.firstMatch.frame.contains(name.frame))
                let chips = item(app, "seotda.seat.\(seat).chips")
                XCTAssertFalse(name.frame.intersects(chips.frame))
            }
            for move in ["die", "check", "call", "ttadang", "half"] {
                let button = app.buttons["seotda.button.\(move)"]
                reveal(app, button)
                XCTAssertTrue(app.windows.firstMatch.frame.contains(button.frame))
                for other in ["die", "check", "call", "ttadang", "half"] where other != move {
                    XCTAssertFalse(button.frame.intersects(app.buttons["seotda.button.\(other)"].frame))
                }
            }
            capture(app, "\(count)-AX5-actions")
            app.terminate()
        }
    }
}
