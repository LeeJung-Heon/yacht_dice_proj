import XCTest

/// 실제 판 보기에서 누른 선택이 계약의 어떤 동작으로 나갔는지 확인한다.
final class MatgoUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch(_ scene: String, large: Bool = false, narrow: Bool = false, reduced: Bool = false, hold: Bool = false, phone17e: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-matgoFixture", scene,
                               "-UIPreferredContentSizeCategoryName", large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
        if narrow { app.launchArguments.append("-matgoNarrow") }
        if phone17e { app.launchArguments.append("-matgo17e") }
        if reduced { app.launchArguments.append("-matgoReduceMotion") }
        if hold { app.launchArguments.append("-matgoHoldEvents") }
        app.launch()
        return app
    }

    @MainActor private func item(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor private func choice(_ app: XCUIApplication, _ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        let marker = item(app, "matgo.fixture.choice")
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: marker)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 3), .completed,
                      "선택이 다르다: \(marker.value ?? "없음")", file: file, line: line)
    }

    @MainActor private func reveal(_ app: XCUIApplication, _ element: XCUIElement) {
        let containing = app.scrollViews.containing(.any, identifier: element.identifier).firstMatch
        let scroll = containing.exists ? containing : app.scrollViews.firstMatch
        if !scroll.exists { XCTAssertTrue(element.isHittable); return }
        for _ in 0..<10 {
            if element.exists && element.isHittable && scroll.frame.insetBy(dx: 0, dy: 8).contains(element.frame) { return }
            let upward = !element.exists || element.frame.midY > scroll.frame.midY
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: upward ? 0.75 : 0.25))
            let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: upward ? 0.35 : 0.65))
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        XCTAssertTrue(element.isHittable, "\(element.identifier)를 누를 수 없다")
    }

    @MainActor private func capture(_ app: XCUIApplication, _ scene: String, large: Bool = false, narrow: Bool = false, phone17e: Bool = false) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "matgo-\(scene)" + (large ? "-ax5" : "-l") + (narrow ? "-375pt" : "") + (phone17e ? "-17e-390x844" : "")
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func test_겹친_바닥은_가만히_있다가_좌우로_쓸면_넘어간다() {
        for reduced in [false, true] {
            let app = launch("event-ppeok", reduced: reduced)
            let slot = item(app, "matgo.floor.3")
            XCTAssertTrue(slot.waitForExistence(timeout: 8))
            let settled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: item(app, "matgo.event"))
            XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 10), .completed)
            // 두 피의 읽는 이름이 같으므로 광을 맨 위에 두고 한 장 이동을 비교한다.
            slot.swipeRight()
            XCTAssertEqual(slot.value as? String, "3월 광")
            let initial = slot.value as? String ?? ""
            XCTAssertFalse(initial.isEmpty, "맨 위 패 이름을 접근성 값으로 읽는다")
            let label = slot.label
            let bounds = slot.frame
            capture(app, reduced ? "floor-swipe-reduced-first" : "floor-swipe-first")
            let unchanged = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", initial), object: slot)
            unchanged.isInverted = true
            XCTAssertEqual(XCTWaiter.wait(for: [unchanged], timeout: 4), .completed)
            slot.swipeLeft()
            let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", initial), object: slot)
            XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 3), .completed)
            XCTAssertEqual(slot.label, label, "모든 패를 읽는 라벨은 순환 중에도 바뀌지 않는다")
            XCTAssertEqual(slot.frame, bounds, "비행 도착 자리는 움직이지 않는다")
            XCTAssertTrue(slot.label.contains("뻑"))
            capture(app, reduced ? "floor-swipe-reduced-second" : "floor-swipe-second")
            slot.swipeRight()
            XCTAssertEqual(slot.value as? String, initial)
            XCTAssertEqual(slot.label, label)
            XCTAssertEqual(slot.frame, bounds)
            app.terminate()
        }
    }

    @MainActor
    func test_피_묶음에서_가로_팝업을_열고_광으로_바꾼다() {
        let app = launch("captured-many", reduced: true)
        let entry = app.buttons["matgo.captured.me.3"]
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        entry.tap()
        XCTAssertTrue(item(app, "matgo.capturedSheet.me.3.count").waitForExistence(timeout: 5))
        XCTAssertFalse(item(app, "matgo.capturedSheet.me.0.count").exists)
        let first = item(app, "matgo.capturedSheet.me.card.09-yeol")
        let lastVisible = item(app, "matgo.capturedSheet.me.card.01-pi-2")
        XCTAssertEqual(first.frame.midY, lastVisible.frame.midY, accuracy: 1)
        XCTAssertGreaterThanOrEqual(first.frame.width, 60)
        XCTAssertLessThanOrEqual(first.frame.width, 68)
        XCTAssertTrue(first.label.contains("쌍피로 씀"))
        app.buttons["matgo.capturedSheet.tab.0"].tap()
        XCTAssertTrue(item(app, "matgo.capturedSheet.me.0.count").exists)
        XCTAssertFalse(item(app, "matgo.capturedSheet.me.3.count").exists)
        XCTAssertTrue(app.buttons["matgo.capturedSheet.tab.0"].isSelected)
    }

    @MainActor
    func test_스무_장이_넘는_피도_끝까지_가로로_민다() {
        for large in [false, true] {
            let app = launch("captured-pi-many", large: large, reduced: true)
            let entry = app.buttons["matgo.captured.me.3"]
            XCTAssertTrue(entry.waitForExistence(timeout: 8))
            reveal(app, entry)
            entry.tap()
            let first = item(app, "matgo.capturedSheet.me.card.09-yeol")
            XCTAssertTrue(first.waitForExistence(timeout: 5))
            let heading = item(app, "matgo.capturedSheet.me")
            let count = item(app, "matgo.capturedSheet.me.3.count")
            XCTAssertGreaterThan(first.frame.minY, heading.frame.maxY)
            XCTAssertGreaterThan(first.frame.minY, count.frame.maxY)
            XCTAssertTrue(first.isHittable)
            let cards = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'matgo.capturedSheet.me.card.'"))
            XCTAssertGreaterThan(cards.count, 20)
            let scroll = app.scrollViews.containing(.any, identifier: first.identifier).allElementsBoundByIndex.min { $0.frame.height < $1.frame.height }!
            let initialY = first.frame.midY
            let last = item(app, "matgo.capturedSheet.me.card.11-pi-2")
            // 접근성 좌표의 Float·Double 변환 오차만 0.001pt 안으로 허용한다.
            for _ in 0..<12 {
                if last.isHittable && scroll.frame.insetBy(dx: -0.001, dy: -0.001).contains(last.frame) { break }
                scroll.swipeLeft(velocity: .fast)
            }
            capture(app, "captured-pi-many-end", large: large)
            XCTAssertTrue(last.isHittable)
            XCTAssertTrue(scroll.frame.insetBy(dx: -0.001, dy: -0.001).contains(last.frame), "스크롤 영역 \(scroll.frame), 마지막 패 \(last.frame)")
            XCTAssertEqual(last.frame.midY, initialY, accuracy: 1)
            app.buttons["matgo.capturedSheet.tab.0"].tap()
            XCTAssertEqual(item(app, "matgo.capturedSheet.me.0.count").label, "0장 · 0점")
            XCTAssertTrue(app.buttons["matgo.capturedSheet.close"].isHittable)
            app.terminate()
        }
    }

    @MainActor
    func test_빈_묶음도_열리고_다음_점수까지_남은_수를_읽는다() {
        let app = launch("my-turn", reduced: true)
        XCTAssertTrue(app.buttons["matgo.captured.me.3"].waitForExistence(timeout: 8))
        app.buttons["matgo.captured.me.3"].tap()
        XCTAssertTrue(item(app, "matgo.capturedSheet.me.3.next").waitForExistence(timeout: 5))
        XCTAssertEqual(item(app, "matgo.capturedSheet.me.3.next").label, "다음 점수까지 10피 더")
        app.buttons["matgo.capturedSheet.tab.0"].tap()
        XCTAssertEqual(item(app, "matgo.capturedSheet.me.0.next").label, "다음 점수까지 3장 더")
        app.buttons["matgo.capturedSheet.close"].tap()
        app.buttons["matgo.captured.opponent.1"].tap()
        XCTAssertTrue(item(app, "matgo.capturedSheet.opponent.1.next").waitForExistence(timeout: 5))
        XCTAssertEqual(item(app, "matgo.capturedSheet.opponent.1.next").label, "다음 점수까지 5장 더")
    }

    @MainActor
    func test_AX5에서도_손패를_미끄러뜨려_들어_올린다() {
        let app = launch("my-turn", large: true)
        let first = app.buttons["matgo.hand.01-pi-1"]
        let last = app.buttons["matgo.hand.10-yeol"]
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        reveal(app, first)
        first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.2, thenDragTo: last.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
                   withVelocity: .slow, thenHoldForDuration: 0.3)
        choice(app, "없음")
        XCTAssertEqual(last.value as? String, "들어 올림")
        capture(app, "slide-selected", large: true)
    }

    @MainActor
    func test_이미_들린_패_안에서_미끄러져도_내지_않는다() {
        for reduced in [false, true] {
            let app = launch("my-turn", reduced: reduced)
            let card = app.buttons["matgo.hand.01-pi-1"]
            XCTAssertTrue(card.waitForExistence(timeout: 8))
            card.tap()
            XCTAssertEqual(card.value as? String, "들어 올림")
            card.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
                .press(forDuration: 0.2, thenDragTo: card.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)),
                       withVelocity: .slow, thenHoldForDuration: 0.3)
            choice(app, "없음")
            XCTAssertEqual(card.value as? String, "들어 올림")
            app.terminate()
        }
    }

    @MainActor
    func test_팝업에는_패_이름_캡션과_빈_묶음_설명이_없다() {
        let app = launch("my-turn", reduced: true)
        let entry = app.buttons["matgo.captured.me.0"]
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        entry.tap()
        XCTAssertTrue(item(app, "matgo.capturedSheet.me").waitForExistence(timeout: 5))
        XCTAssertFalse(item(app, "matgo.capturedSheet.seconds").exists)
        XCTAssertFalse(app.staticTexts["아직 먹은 패가 없다"].exists)
        XCTAssertFalse(app.staticTexts["모두 모았다"].exists)
        app.buttons["matgo.capturedSheet.close"].tap()
        app.terminate()
        let filled = launch("captured-many", reduced: true)
        XCTAssertTrue(filled.buttons["matgo.captured.opponent.0"].waitForExistence(timeout: 8))
        filled.buttons["matgo.captured.opponent.0"].tap()
        let card = item(filled, "matgo.capturedSheet.opponent.card.01-gwang")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(card.label.contains("1월 광"))
        XCTAssertEqual(card.staticTexts.count, 0, "패 이름은 접근성 라벨로만 남긴다")
    }

    @MainActor
    func test_들린_패의_윗부분을_눌러도_그_패를_낸다() {
        let app = launch("my-turn", reduced: true)
        let card = app.buttons["matgo.hand.01-pi-1"]
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        let visibleTop = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: card.frame.midX, dy: card.frame.minY - 13))
        card.tap()
        XCTAssertEqual(card.value as? String, "들어 올림")
        for group in 0...3 {
            XCTAssertFalse(card.frame.intersects(app.buttons["matgo.captured.me.\(group)"].frame))
        }
        capture(app, "raised-card-top")
        visibleTop.tap()
        choice(app, "play:01-pi-1:false")
        XCTAssertFalse(item(app, "matgo.capturedSheet.me").exists)
    }

    @MainActor
    func test_재생_중에도_현재_먹은_패를_펼쳐_본다() {
        let app = launch("motion-opponent")
        let replay = app.buttons["matgo.fixture.replay"]
        XCTAssertTrue(replay.waitForExistence(timeout: 8))
        replay.tap()
        XCTAssertTrue(item(app, "matgo.flight.01-hongdan").exists)
        let entry = app.buttons["matgo.captured.opponent.0"]
        XCTAssertTrue(entry.isEnabled)
        entry.tap()
        XCTAssertTrue(item(app, "matgo.capturedSheet.opponent").waitForExistence(timeout: 3))
        XCTAssertEqual(item(app, "matgo.capturedSheet.opponent.0.count").label, "0장 · 0점")
    }

    @MainActor
    func test_먹은_패_묶음의_단추에서_장수와_족보를_읽는다() {
        let app = launch("captured-many", reduced: true)
        XCTAssertTrue(app.buttons["matgo.captured.opponent.0"].waitForExistence(timeout: 8))
        for (group, words) in [["광 3장"], ["열끗 4장", "고도리"], ["띠 7장", "청단", "초단"], ["피 4피"]].enumerated() {
            let entry = app.buttons["matgo.captured.opponent.\(group)"]
            XCTAssertTrue(entry.isEnabled)
            for word in words { XCTAssertTrue(entry.label.contains(word), entry.label) }
        }
    }

    @MainActor
    func test_먹은_패_팝업을_보는_동안에도_내_차례_시계가_흐른다() {
        for large in [false, true] {
            let app = launch("online-my-turn", large: large, reduced: true)
            let entry = app.buttons["matgo.captured.opponent.0"]
            XCTAssertTrue(entry.waitForExistence(timeout: 8))
            reveal(app, entry)
            entry.tap()
            let clock = item(app, "matgo.capturedSheet.seconds")
            XCTAssertTrue(clock.waitForExistence(timeout: 5))
            XCTAssertTrue(clock.isHittable)
            let initial = clock.label
            XCTAssertTrue(initial.contains("내 차례") && initial.contains("초"))
            let ticking = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", initial), object: clock)
            XCTAssertEqual(XCTWaiter.wait(for: [ticking], timeout: 4), .completed, "먹은 패를 보는 동안에도 시계가 흐른다")
            capture(app, "captured-clock", large: large)
            app.buttons["matgo.capturedSheet.close"].tap()
            XCTAssertTrue(app.buttons["matgo.guide"].isHittable)
            app.terminate()
        }
    }

    @MainActor
    func test_빈_더미에는_뒷면이_남지_않는다() {
        for large in [false, true] {
            let app = launch("deck-empty", large: large)
            let deck = item(app, "matgo.deck")
            XCTAssertTrue(deck.waitForExistence(timeout: 8))
            reveal(app, deck)
            XCTAssertEqual(deck.label, "빈 더미, 0장")
            XCTAssertFalse(item(app, "matgo.deck.back.0").exists)
            capture(app, "deck-empty", large: large)
            app.terminate()
        }
    }

    @MainActor
    func test_마지막_더미_패가_뒤집히고_다시_나누면_채워진다() {
        for reduced in [false, true] {
            let app = launch("deck-one", reduced: reduced)
            let deck = item(app, "matgo.deck")
            XCTAssertTrue(deck.waitForExistence(timeout: 8))
            XCTAssertEqual(deck.label, "더미 1장")
            XCTAssertTrue(item(app, "matgo.deck.back.0").exists)
            XCTAssertFalse(item(app, "matgo.deck.back.1").exists)
            app.buttons["matgo.fixture.replay"].tap()
            let flight = item(app, "matgo.flight.06-pi-1")
            if reduced {
                XCTAssertFalse(flight.exists)
            } else {
                XCTAssertTrue(flight.waitForExistence(timeout: 2))
                XCTAssertFalse(item(app, "matgo.deck.back.0").exists)
                capture(app, "last-deck-flip")
                XCTAssertTrue(flight.waitForNonExistence(timeout: 6))
            }
            XCTAssertEqual(deck.label, "빈 더미, 0장")
            XCTAssertFalse(item(app, "matgo.deck.back.0").exists)
            XCTAssertTrue(item(app, "matgo.floor.6").label.contains("6월"))
            capture(app, reduced ? "last-deck-empty-reduced" : "last-deck-empty")
            app.buttons["matgo.fixture.replay"].tap()
            XCTAssertEqual(deck.label, "더미 20장")
            XCTAssertTrue(item(app, "matgo.deck.back.0").exists)
            app.terminate()
        }
    }

    @MainActor
    func test_손패를_미끄러뜨리면_끝의_패를_들고_한번_더_눌러_낸다() {
        for reduced in [false, true] {
            let app = launch("my-turn", narrow: true, reduced: reduced)
            let first = app.buttons["matgo.hand.01-pi-1"]
            let last = app.buttons["matgo.hand.10-yeol"]
            XCTAssertTrue(first.waitForExistence(timeout: 8))
            first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.2, thenDragTo: last.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
                       withVelocity: .slow, thenHoldForDuration: 0.3)
            XCTAssertEqual(last.value as? String, "들어 올림")
            choice(app, "없음")
            capture(app, reduced ? "slide-reduced" : "slide-selected", narrow: true)
            last.tap()
            choice(app, "play:10-yeol:false")
            app.terminate()
        }
    }

    @MainActor
    func test_같은_패_안의_슬라이딩과_상대_차례는_패를_내지_않는다() {
        for scene in ["my-turn", "opponent-turn", "go-stop"] {
            let app = launch(scene, reduced: true)
            XCTAssertTrue(app.buttons["matgo.guide"].waitForExistence(timeout: 8))
            if scene == "go-stop" {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.6))
                    .press(forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.6)))
                XCTAssertTrue(app.buttons["matgo.choice.go"].exists)
            } else {
                let first = app.buttons["matgo.hand.01-pi-1"]
                first.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
                    .press(forDuration: 0.2, thenDragTo: first.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)),
                           withVelocity: .slow, thenHoldForDuration: 0.3)
                XCTAssertEqual(first.value as? String, scene == "my-turn" ? "들어 올림" : "들어 올리지 않음")
            }
            choice(app, "없음")
            app.terminate()
        }
    }

    @MainActor
    func test_내것과_상대의_먹은_패를_묶음별로_펼쳐_본다() {
        for large in [false, true] {
            for owner in ["me", "opponent"] {
                let app = launch("captured-many", large: large, reduced: true)
                let entry = app.buttons["matgo.captured.\(owner).3"]
                XCTAssertTrue(entry.waitForExistence(timeout: 8))
                reveal(app, entry)
                entry.tap()
                let heading = item(app, "matgo.capturedSheet.\(owner)")
                XCTAssertTrue(heading.waitForExistence(timeout: 5))
                let counts = owner == "me" ? ["2장 · 0점", "4장 · 0점", "3장 · 3점", "6장 · 8피 · 0점"]
                    : ["3장 · 2점", "4장 · 5점", "7장 · 9점", "3장 · 4피 · 0점"]
                for (group, expected) in counts.enumerated() {
                    let tab = app.buttons["matgo.capturedSheet.tab.\(group)"]
                    XCTAssertTrue(tab.isHittable)
                    tab.tap()
                    XCTAssertTrue(tab.isSelected)
                    let count = item(app, "matgo.capturedSheet.\(owner).\(group).count")
                    XCTAssertTrue(count.isHittable)
                    XCTAssertEqual(count.label, expected)
                    for other in 0...3 where other != group {
                        XCTAssertFalse(item(app, "matgo.capturedSheet.\(owner).\(other).count").exists)
                    }
                    if group < 3 {
                        XCTAssertFalse(item(app, "matgo.capturedSheet.\(owner).\(group).next").exists,
                                       "두 사람이 먹은 패를 빼면 다음 장수 점수에 닿을 수 없다")
                    }
                    if group == 1 && owner == "opponent" {
                        XCTAssertEqual(item(app, "matgo.capturedSheet.opponent.1.sets").label, "고도리")
                    }
                    if group == 2 {
                        XCTAssertEqual(item(app, "matgo.capturedSheet.\(owner).2.sets").label, owner == "me" ? "홍단" : "청단 · 초단")
                    }
                    let cards = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "matgo.capturedSheet.\(owner).card.")).allElementsBoundByIndex
                    let visible = cards.filter { $0.isHittable && app.windows.firstMatch.frame.contains($0.frame) }
                    XCTAssertGreaterThanOrEqual(visible.count, 2)
                    for card in visible {
                        XCTAssertEqual(card.frame.midY, visible[0].frame.midY, accuracy: 1)
                        XCTAssertGreaterThan(card.frame.minY, heading.frame.maxY)
                        XCTAssertGreaterThan(card.frame.minY, count.frame.maxY)
                        XCTAssertGreaterThan(card.frame.minY, tab.frame.maxY)
                    }
                    XCTAssertTrue(app.buttons["matgo.capturedSheet.close"].isHittable)
                    capture(app, "captured-\(owner)-\(group)", large: large)
                }
                if owner == "me" {
                    XCTAssertEqual(item(app, "matgo.capturedSheet.me.3.next").label, "다음 점수까지 2피 더")
                    XCTAssertTrue(item(app, "matgo.capturedSheet.me.card.09-yeol").label.contains("쌍피로 씀"))
                } else {
                    XCTAssertFalse(item(app, "matgo.capturedSheet.opponent.card.09-yeol").exists)
                }
                app.buttons["matgo.capturedSheet.close"].tap()
                XCTAssertFalse(heading.exists)
                app.terminate()
            }
        }
    }

    @MainActor
    func test_상대_먹은_패의_식별자_순서는_족보를_따른다() {
        let app = launch("captured-many", reduced: true)
        XCTAssertTrue(app.buttons["matgo.captured.opponent.0"].waitForExistence(timeout: 8))
        let expected = [["01-gwang", "03-gwang", "12-gwang"], ["02-yeol", "04-yeol", "08-yeol", "10-yeol"],
                        ["06-cheongdan", "09-cheongdan", "10-cheongdan", "04-chodan", "05-chodan", "07-chodan", "12-tti"],
                        ["11-ssangpi", "01-pi-1", "03-pi-2"]]
        for (group, cards) in expected.enumerated() {
            let prefix = "matgo.capturedCard.opponent.\(group)."
            let elements = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).allElementsBoundByIndex
            XCTAssertEqual(elements.map(\.identifier), cards.map { prefix + $0 })
        }
        capture(app, "captured-opponent-sorted")
    }

    @MainActor
    func test_온라인_내_차례의_두_명패에_좌석별_시계를_보인다() {
        for size in ["default", "375pt", "17e"] {
            let narrow = size == "375pt", phone17e = size == "17e"
            for large in [false, true] {
                let app = launch("online-my-turn", large: large, narrow: narrow, reduced: true, phone17e: phone17e)
                XCTAssertTrue(item(app, "clock.turn.0").waitForExistence(timeout: 8))
                XCTAssertTrue(item(app, "clock.turn.1").exists)
                XCTAssertTrue(item(app, "matgo.me").exists)
                XCTAssertTrue(item(app, "matgo.opponent").exists)
                XCTAssertTrue((item(app, "matgo.opponent").value as? String)?.contains("접속 중") == true)
                XCTAssertFalse(app.staticTexts["18초 남음"].exists, "시계와 남은 초가 중복된다")
                capture(app, "online-my-turn", large: large, narrow: narrow, phone17e: phone17e)
                app.terminate()
            }
        }
    }

    @MainActor
    func test_온라인_상대_자리_비움은_상대_좌석의_배지로_읽는다() {
        for size in ["default", "375pt", "17e"] {
            let narrow = size == "375pt", phone17e = size == "17e"
            for large in [false, true] {
                let app = launch("online-away", large: large, narrow: narrow, reduced: true, phone17e: phone17e)
                let away = item(app, "clock.away.0")
                XCTAssertTrue(away.waitForExistence(timeout: 8))
                XCTAssertTrue(away.label.contains("상대") && away.label.contains("자리 비움"), away.label)
                XCTAssertFalse(item(app, "clock.away.1").exists)
                XCTAssertTrue(item(app, "clock.turn.1").exists)
                XCTAssertTrue((item(app, "matgo.opponent").value as? String)?.contains("자리 비움") == true)
                capture(app, "online-away", large: large, narrow: narrow, phone17e: phone17e)
                app.terminate()
            }
        }
    }

    @MainActor
    func test_온라인_나가기의_잃을_돈과_계속_나가기_동작을_보인다() {
        for size in ["default", "375pt", "17e"] {
            let narrow = size == "375pt", phone17e = size == "17e"
            for large in [false, true] {
                let app = launch("online-leave", large: large, narrow: narrow, reduced: true, phone17e: phone17e)
                let warning = item(app, "matgo.leave.warning")
                XCTAssertTrue(warning.waitForExistence(timeout: 8))
                XCTAssertEqual(warning.label, "잃을 돈 10만 원")
                XCTAssertFalse(app.buttons["matgo.play"].isHittable)
                let confirm = app.buttons["matgo.leave.confirm"]
                reveal(app, confirm)
                XCTAssertTrue(confirm.isHittable)
                capture(app, "online-leave", large: large, narrow: narrow, phone17e: phone17e)
                app.buttons["matgo.leave.stay"].tap()
                XCTAssertFalse(warning.exists)
                app.buttons["matgo.back"].tap()
                confirm.tap()
                choice(app, "leave")
                app.terminate()
            }
        }
    }

    @MainActor
    func test_L에서_손패_열_장과_내기가_스크롤_없이_보인다() {
        for narrow in [false, true] {
            let app = launch("my-turn", narrow: narrow)
            XCTAssertTrue(app.buttons["matgo.play"].waitForExistence(timeout: 8))
            XCTAssertEqual(app.scrollViews.count, 0, "기본 글자 판이 스크롤된다")
            XCTAssertGreaterThanOrEqual(item(app, "matgo.floor.1").frame.width, 58)
            let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'matgo.hand.'")).allElementsBoundByIndex
            XCTAssertEqual(cards.count, 10)
            for card in cards {
                XCTAssertTrue(card.isHittable, card.identifier)
                XCTAssertTrue(app.windows.firstMatch.frame.contains(card.frame), card.identifier)
            }
            XCTAssertTrue(app.buttons["matgo.play"].isHittable)
            capture(app, "my-turn", narrow: narrow)
            app.terminate()
        }
    }

    @MainActor
    func test_한_줄_손패의_열_장을_각각_골라_올린다() {
        let app = launch("my-turn", narrow: true)
        XCTAssertTrue(app.buttons["matgo.play"].waitForExistence(timeout: 8))
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'matgo.hand.'")).allElementsBoundByIndex
        XCTAssertEqual(cards.count, 10)
        XCTAssertLessThan((cards.map { $0.frame.midY }.max() ?? 0) - (cards.map { $0.frame.midY }.min() ?? 0), 20)
        for identifier in cards.map(\.identifier) {
            let card = app.buttons[identifier]
            // 앞서 들린 패에 가리지 않은 아래쪽을 눌러 다음 패를 고른다.
            let frame = card.frame
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.maxY - 2)).tap()
            if card.value as? String != "들어 올림" {
                capture(app, "hand-selection-failure", narrow: true)
                let tree = XCTAttachment(string: "누른 패: \(identifier), 영역: \(frame)\n" + app.debugDescription)
                tree.lifetime = .keepAlways
                add(tree)
            }
            XCTAssertEqual(card.value as? String, "들어 올림", card.identifier)
            choice(app, "없음")
        }
        capture(app, "fan-selected", narrow: true)
    }

    @MainActor
    func test_상대가_한번과_두번_흔든_패는_명패와_족보를_가리지_않는다() {
        for (scene, count) in [("opponent-turn", 3), ("opponent-shake-twice", 6)] {
            for size in ["375pt", "17e", "default"] {
                for large in [false, true] {
                    let narrow = size == "375pt", phone17e = size == "17e"
                    let app = launch(scene, large: large, narrow: narrow, reduced: true, phone17e: phone17e)
                    let hand = item(app, "matgo.opponent.hand")
                    XCTAssertTrue(hand.waitForExistence(timeout: 8))
                    let shown = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'matgo.opponent.shown.'")).allElementsBoundByIndex
                    XCTAssertEqual(shown.count, count)
                    let guide = app.buttons["matgo.guide"]
                    let name = item(app, "matgo.opponent")
                    let window = app.windows.firstMatch.frame
                    let bounds = CGRect(x: window.midX - (narrow ? 375 : phone17e ? 390 : window.width) / 2,
                                        y: window.minY, width: narrow ? 375 : phone17e ? 390 : window.width, height: window.height)
                    capture(app, scene + "-header", large: large, narrow: narrow, phone17e: phone17e)
                    for card in [hand] + shown {
                        XCTAssertTrue(bounds.contains(card.frame), "패가 화면 밖으로 나간다: \(card.identifier)")
                        XCTAssertFalse(card.frame.intersects(guide.frame), "패와 족보가 겹친다: \(card.identifier)")
                        XCTAssertFalse(card.frame.intersects(name.frame), "패와 명패가 겹친다: \(card.identifier)")
                    }
                    XCTAssertFalse(name.frame.intersects(guide.frame), "명패와 족보가 겹친다")
                    for (index, card) in shown.enumerated() {
                        XCTAssertFalse(hand.frame.intersects(card.frame), "뒷면과 보인 패가 겹친다")
                        for other in shown.dropFirst(index + 1) {
                            XCTAssertFalse(card.frame.intersects(other.frame), "보인 패끼리 겹친다")
                        }
                    }
                    app.terminate()
                }
            }
        }
    }

    @MainActor
    func test_상대가_내고_뒤집고_먹는_동안_손패를_막는다() {
        for reduced in [false, true] {
            let app = launch("motion-opponent", reduced: reduced)
            let replay = app.buttons["matgo.fixture.replay"]
            XCTAssertTrue(replay.waitForExistence(timeout: 8))
            replay.tap()
            let card = app.buttons["matgo.hand.01-pi-1"]
            if !reduced {
                XCTAssertTrue(item(app, "matgo.flight.01-hongdan").exists, "상대 손패 앵커에서 낸 패의 움직임이 사라졌다")
                XCTAssertFalse(card.isEnabled, "상대 패가 움직이는 동안 내 패가 열린다")
                XCTAssertFalse(app.buttons["matgo.sort.kind"].isEnabled)
                XCTAssertFalse(app.buttons["matgo.sort.month"].isEnabled)
                capture(app, "opponent-moving")
                XCTAssertTrue(item(app, "matgo.flight.06-pi-1").waitForExistence(timeout: 6))
                capture(app, "opponent-flipped")
            }
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: card)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 12), .completed)
            XCTAssertTrue(item(app, "matgo.captured.opponent.0").label.contains("광 1장"))
            XCTAssertTrue(item(app, "matgo.captured.opponent.3").label.contains("피 1피"))
            capture(app, reduced ? "motion-reduced" : "motion-finished")
            app.terminate()
        }
    }

    @MainActor
    func test_결과_배지마다_고와_나가리의_실제_배수를_읽는다() {
        for large in [false, true] {
            let app = launch("win-factors", large: large, narrow: true)
            XCTAssertTrue(item(app, "matgo.result.points").waitForExistence(timeout: 8))
            XCTAssertEqual(item(app, "matgo.result.points").label, "9점 ×32")
            for (index, text) in ["3고 ×2", "나가리 ×4", "피박 ×2", "광박 ×2"].enumerated() {
                let badge = item(app, "matgo.result.multiplier.\(index)")
                reveal(app, badge)
                XCTAssertEqual(badge.label, text)
            }
            capture(app, "win-factors", large: large, narrow: true)
            app.terminate()
        }
    }

    @MainActor
    func test_두_번_누르기와_내기_단추는_고른_패를_낸다() {
        for large in [false, true] {
            let app = launch("my-turn", large: large)
            let card = app.buttons["matgo.hand.01-pi-1"]
            XCTAssertTrue(card.waitForExistence(timeout: 8))
            reveal(app, card)
            card.tap()
            choice(app, "없음")
            XCTAssertEqual(card.value as? String, "들어 올림")
            card.tap()
            choice(app, "play:01-pi-1:false")
            let other = app.buttons["matgo.hand.02-hongdan"]
            other.tap()
            app.buttons["matgo.play"].tap()
            choice(app, "play:02-hongdan:false")
            app.terminate()
        }
    }

    @MainActor
    func test_상대_차례는_패를_막고_폭탄_뒤에는_뒤집기만_한다() {
        let app = launch("opponent-turn")
        let card = app.buttons["matgo.hand.01-pi-1"]
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        reveal(app, card)
        XCTAssertFalse(card.isEnabled)
        XCTAssertFalse(app.buttons["matgo.play"].isEnabled)
        choice(app, "없음")
        app.terminate()
        let draw = launch("draw-only")
        let button = draw.buttons["matgo.draw"]
        XCTAssertTrue(button.waitForExistence(timeout: 8))
        reveal(draw, button)
        XCTAssertFalse(draw.buttons["matgo.hand.01-pi-1"].exists)
        button.tap()
        choice(draw, "drawOnly")
    }

    @MainActor
    func test_정렬을_바꿔도_선택한_패를_낸다() {
        let app = launch("my-turn")
        let card = app.buttons["matgo.hand.01-pi-1"]
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        reveal(app, card)
        card.tap()
        app.buttons["matgo.sort.kind"].tap()
        XCTAssertEqual(app.buttons["matgo.sort.kind"].value as? String, "선택됨")
        app.buttons["matgo.play"].tap()
        choice(app, "play:01-pi-1:false")
    }

    @MainActor
    func test_흔들기와_폭탄을_묻고_고른_동작만_보낸다() {
        for (scene, action, expected) in [
            ("shake", "plain", "play:01-pi-1:false"), ("shake", "shake", "play:01-pi-1:true"),
            ("bomb", "plain", "play:01-pi-1:false"), ("bomb", "bomb", "bomb:1")
        ] {
            let app = launch(scene)
            let card = app.buttons["matgo.hand.01-pi-1"]
            XCTAssertTrue(card.waitForExistence(timeout: 8))
            reveal(app, card)
            card.tap()
            app.buttons["matgo.play"].tap()
            choice(app, "없음")
            XCTAssertFalse(app.buttons["matgo.play"].isHittable)
            app.buttons["matgo.choice.\(action)"].tap()
            choice(app, expected)
            app.terminate()
        }
    }

    @MainActor
    func test_바닥_국진_총통_고스톱의_각_선택을_보낸다() {
        for large in [false, true] {
            for (scene, action, expected) in [
                ("choose-floor", "floor.03-gwang", "floor:03-gwang"),
                ("choose-floor", "floor.03-pi-1", "floor:03-pi-1"),
                ("gukjin", "yeol", "gukjin:false"), ("gukjin", "pi", "gukjin:true"),
                ("chongtong", "continue", "chongtong:false"), ("chongtong", "win", "chongtong:true"),
                ("go-stop", "go", "go"), ("go-stop", "stop", "stop")
            ] {
                let app = launch(scene, large: large)
                let button = app.buttons["matgo.choice.\(action)"]
                XCTAssertTrue(button.waitForExistence(timeout: 8))
                XCTAssertFalse(app.buttons["matgo.play"].isHittable, "팝업 뒤 판이 눌린다")
                XCTAssertTrue(app.alerts.firstMatch.buttons["matgo.choice.\(action)"].exists)
                capture(app, scene, large: large)
                button.tap()
                choice(app, expected)
                app.terminate()
            }
        }
    }

    @MainActor
    func test_사건을_알리고_동작_줄이기에서도_알림을_걷는다() {
        for reduced in [false, true] {
            let app = launch("events", reduced: reduced)
            let replay = app.buttons["matgo.fixture.replay"]
            XCTAssertTrue(replay.waitForExistence(timeout: 8))
            replay.tap()
            let event = item(app, "matgo.event")
            XCTAssertTrue(event.waitForExistence(timeout: 3))
            XCTAssertTrue(event.label.contains("쪽, 상대 피 한 장"), event.label)
            capture(app, reduced ? "events-reduced" : "events")
            XCTAssertTrue(event.waitForNonExistence(timeout: 6))
            app.terminate()
        }
    }

    @MainActor
    func test_결과의_다시_하기와_나가기를_보낸다() {
        for (scene, button, expected) in [("win", "again", "again"), ("lose", "leave", "leave")] {
            let app = launch(scene, large: true, narrow: true)
            let action = app.buttons["matgo.result.\(button)"]
            XCTAssertTrue(action.waitForExistence(timeout: 8))
            reveal(app, action)
            XCTAssertFalse(app.buttons["matgo.play"].isHittable)
            action.tap()
            choice(app, expected)
            app.terminate()
        }
    }

    /// 창 뒤의 손패가 접근성 적중을 가로채면 작은 화면에서 창 단추를 누를 수 없다.
    @MainActor
    func test_결과와_나가기_창이_뜨면_판은_접근성에서_숨는다() {
        let hand = NSPredicate(format: "identifier BEGINSWITH 'matgo.hand.'")
        let result = launch("win")
        XCTAssertTrue(result.buttons["matgo.result.leave"].waitForExistence(timeout: 8))
        XCTAssertEqual(result.buttons.matching(hand).count, 0, "결과 창 뒤의 손패가 드러난다")
        result.terminate()

        let leave = launch("my-turn")
        XCTAssertTrue(leave.buttons["matgo.back"].waitForExistence(timeout: 8))
        XCTAssertEqual(leave.buttons.matching(hand).count, 10)
        leave.buttons["matgo.back"].tap()
        XCTAssertTrue(leave.buttons["matgo.leave.confirm"].waitForExistence(timeout: 3))
        XCTAssertEqual(leave.buttons.matching(hand).count, 0, "나가기 창 뒤의 손패가 드러난다")
    }

    @MainActor
    func test_뒤로는_확인을_거쳐야_나간다() {
        let app = launch("my-turn", large: true)
        let back = app.buttons["matgo.back"]
        XCTAssertTrue(back.waitForExistence(timeout: 8))
        back.tap()
        XCTAssertTrue(app.buttons["matgo.leave.confirm"].exists)
        XCTAssertEqual(item(app, "matgo.leave.warning").label, "나가도 메뉴에서 이어 할 수 있다")
        choice(app, "없음")
        XCTAssertFalse(app.buttons["matgo.play"].isHittable)
        capture(app, "leave", large: true)
        app.buttons["matgo.leave.stay"].tap()
        XCTAssertTrue(back.exists)
        back.tap()
        app.buttons["matgo.leave.confirm"].tap()
        choice(app, "leave")
    }

    @MainActor
    func test_나가리는_결과_단추_없이_다음_판을_받는다() {
        let app = launch("nagari")
        XCTAssertTrue(app.buttons["matgo.back"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["matgo.result.again"].exists)
        let card = app.buttons["matgo.hand.01-pi-1"]
        reveal(app, card)
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: card)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 6), .completed)
        card.tap()
        app.buttons["matgo.play"].tap()
        choice(app, "play:01-pi-1:false")
    }

    @MainActor
    func test_메뉴의_세_난이도와_그림_출처를_연다() {
        for large in [false, true] {
            let app = launch("menu", large: large)
            XCTAssertTrue(app.buttons["menu.matgo.bot.easy"].waitForExistence(timeout: 8))
            // 어려움이 보통보다 아주 조금만 세서 보상도 서버 표(2만 5천 원)와 맞춘다.
            XCTAssertTrue(app.buttons["menu.matgo.bot.hard"].label.contains("보상 2만 5,000원"), app.buttons["menu.matgo.bot.hard"].label)
            for difficulty in ["easy", "normal", "hard"] {
                let button = app.buttons["menu.matgo.bot.\(difficulty)"]
                reveal(app, button)
                for icon in button.images.allElementsBoundByIndex {
                    XCTAssertTrue(app.windows.firstMatch.frame.contains(icon.frame), "메뉴 아이콘이 화면 밖으로 나간다")
                }
                button.tap()
                choice(app, "bot:\(difficulty)")
            }
            let attribution = app.buttons["menu.matgo.attribution"]
            reveal(app, attribution)
            capture(app, "menu", large: large)
            attribution.tap()
            choice(app, "attribution")
            XCTAssertTrue(app.staticTexts["matgo.fixture.attribution"].exists)
            app.buttons["matgo.fixture.attribution.close"].tap()
            let online = app.buttons["menu.matgo.online"]
            reveal(app, online)
            online.tap()
            choice(app, "online")
            app.terminate()
        }
    }

    @MainActor
    func test_모든_장면을_L과_AX5로_담는다() {
        let scenes = ["my-turn", "opponent-turn", "floor-12", "choose-floor", "shake", "bomb", "draw-only",
                      "gukjin", "chongtong", "go-stop", "win", "win-factors", "lose", "nagari", "motion-opponent"]
        for large in [false, true] {
            for scene in scenes {
                let app = launch(scene, large: large, hold: true)
                XCTAssertTrue(item(app, "matgo.fixture.choice").waitForExistence(timeout: 8))
                capture(app, scene, large: large)
                if ["my-turn", "opponent-turn", "floor-12", "shake", "bomb"].contains(scene) {
                    let card = app.buttons["matgo.hand.01-pi-1"]
                    reveal(app, card)
                    capture(app, scene + "-hand", large: large)
                    for hand in app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'matgo.hand.'")).allElementsBoundByIndex {
                        XCTAssertGreaterThanOrEqual(hand.frame.minX, 0)
                        XCTAssertLessThanOrEqual(hand.frame.maxX, app.windows.firstMatch.frame.maxX)
                    }
                    if scene == "shake" || scene == "bomb" {
                        card.tap()
                        app.buttons["matgo.play"].tap()
                        XCTAssertTrue(app.buttons["matgo.choice.plain"].exists)
                        capture(app, scene + "-choice", large: large)
                    } else if let last = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'matgo.hand.'")).allElementsBoundByIndex.last {
                        reveal(app, last)
                        capture(app, scene + "-hand-bottom", large: large)
                    }
                }
                if scene == "win" || scene == "win-factors" || scene == "lose" {
                    reveal(app, app.buttons["matgo.result.leave"])
                    capture(app, scene + "-actions", large: large)
                }
                app.terminate()
            }
        }
    }

    @MainActor
    func test_375pt의_바닥_열두_자리가_겹치지_않고_결과를_읽는다() {
        for large in [false, true] {
            let app = launch("floor-12", large: large, narrow: true)
            let deck = item(app, "matgo.deck")
            XCTAssertTrue(deck.waitForExistence(timeout: 8))
            reveal(app, item(app, "matgo.floor.7"))
            let slots = (1...12).map { item(app, "matgo.floor.\($0)") }
            for (index, slot) in slots.enumerated() {
                XCTAssertTrue(slot.exists)
                XCTAssertGreaterThanOrEqual(slot.frame.width, 40)
                XCTAssertLessThanOrEqual(slot.frame.width, 50)
                XCTAssertTrue(app.windows.firstMatch.frame.contains(slot.frame), "\(slot.identifier): \(slot.frame)")
                XCTAssertFalse(slot.frame.intersects(deck.frame), "바닥이 더미를 가린다")
                for other in slots.dropFirst(index + 1) {
                    XCTAssertFalse(slot.frame.intersects(other.frame), "\(slot.identifier) \(slot.frame)와 \(other.identifier) \(other.frame)가 겹친다")
                }
            }
            capture(app, "floor-12", large: large, narrow: true)
            app.terminate()
            for scene in ["win", "lose"] {
                let result = launch(scene, large: large, narrow: true)
                XCTAssertTrue(item(result, "matgo.result.points").waitForExistence(timeout: 8))
                capture(result, scene, large: large, narrow: true)
                if scene == "win" {
                    XCTAssertEqual(item(result, "matgo.result.points").label, "7점 ×8")
                    XCTAssertEqual(item(result, "matgo.result.money").label, "받은 돈 4만 원")
                    for index in 0..<3 { XCTAssertTrue(item(result, "matgo.result.multiplier.\(index)").exists) }
                }
                reveal(result, result.buttons["matgo.result.leave"])
                XCTAssertTrue(result.buttons["matgo.result.again"].isHittable)
                capture(result, scene + "-actions", large: large, narrow: true)
                result.terminate()
            }
        }
    }

    @MainActor
    func test_각_사건의_짧은_배지를_담는다() {
        for large in [false, true] {
            for (scene, text) in [("events", "쪽, 상대 피 한 장"), ("event-ppeok", "뻑"), ("event-ttadak", "따닥"), ("event-sseul", "쓸"),
                                  ("event-shake", "흔들기"), ("event-bomb", "폭탄"), ("event-go", "1고"), ("event-pi", "상대 피 한 장")] {
                let app = launch(scene, large: large, hold: true)
                let event = item(app, "matgo.event")
                XCTAssertTrue(event.waitForExistence(timeout: 8))
                XCTAssertEqual(event.label, text)
                capture(app, scene, large: large)
                app.terminate()
            }
        }
    }
}
