import XCTest

final class AlkkagiUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func test_로컬_2인_돌을_당겨_놓으면_차례가_바뀐다() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter"]
        app.launchArguments += ["-openingNoTimeout", "-openingComputerHand", "scissors"]
        app.launch()
        app.buttons["hub.alkkagi"].tap()
        app.buttons["menu.alkkagi.local"].tap()
        XCTAssertTrue(app.buttons["menu.alkkagi.local.start"].waitForExistence(timeout: 5))
        app.buttons["menu.alkkagi.local.start"].tap()
        app.finishOpening(local: true)
        let board = app.descendants(matching: .any)["alkkagi.board"]
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(board.frame.width, app.frame.width * 0.96, "17줄 판이 화면 폭을 충분히 써야 한다")
        XCTAssertEqual(app.staticTexts["header.status"].label, "1R · 클래식")
        XCTAssertTrue(app.descendants(matching: .any)["players.seat.0"].label.contains("0승"))
        let turn = app.staticTexts["header.turn"]
        // 배치 단계: 기본 배치 그대로 흑이 놓고, 이어서 백이 놓으면 흑부터 튕긴다
        let done = app.buttons["alkkagi.placeDone"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        XCTAssertEqual(wait(until: { turn.label == "백 배치" }), .completed, "흑이 놓은 뒤 백 배치가 오지 않았다: \(turn.label)")
        // 좌석이 넘어간 직후에는 단추가 잠겨 있다 — 풀린 다음에 백이 누른다
        XCTAssertEqual(wait(until: { done.isEnabled }), .completed, "배치 완료가 다시 열리지 않았다")
        done.tap()
        XCTAssertEqual(wait(until: { turn.label == "흑 차례" }), .completed, "둘 다 놓았는데 흑 차례가 오지 않았다: \(turn.label)")
        XCTAssertEqual(wait(until: { !app.descendants(matching: .any)["turn.banner"].exists }), .completed)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Alkkagi-17-lines-round-1"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        // 흑 돌 2(8000, 3000). 16칸 + 양쪽 여백 0.4칸, 아래로 2칸 당긴다.
        let stone = board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1 - 3.4 / 16.8))
        let pullTo = board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1 - 1.4 / 16.8))
        stone.press(forDuration: 0.1, thenDragTo: pullTo)
        XCTAssertEqual(wait(until: { turn.label == "백 차례" }, timeout: 8), .completed, "튕긴 뒤 차례가 바뀌지 않았다: \(turn.label)")
        app.buttons["header.menu"].tap()
        XCTAssertTrue(app.buttons["menu.alkkagi.local"].waitForExistence(timeout: 5))
    }

    @MainActor
    func test_배치_중_판을_돌린_뒤_옮긴_돌을_튕길_수_있다() {
        let app = launchLocalMatch()
        let board = app.descendants(matching: .any)["alkkagi.board"]
        let turn = app.staticTexts["header.turn"]
        XCTAssertEqual(board.value as? String, "회전 0°")
        XCTAssertEqual(turn.label, "흑 배치")
        let stonesBeforeRotation = board.label

        board.rotate(.pi / 2, withVelocity: .pi / 2)
        XCTAssertEqual(wait(until: {
            ["회전 90°", "회전 270°"].contains(board.value as? String ?? "")
        }), .completed, "두 손가락으로 돌린 배치 판이 90° 방향에 맞춰지지 않았다: \(String(describing: board.value))")
        let rotation = board.value as? String
        XCTAssertEqual(turn.label, "흑 배치", "판을 돌리는 동작이 배치를 확정하면 안 된다")
        XCTAssertEqual(board.label, stonesBeforeRotation, "판을 돌리는 동작이 돌의 수를 바꾸면 안 된다")

        // 흑 돌 (8000, 3000)을 빈 자리 (8000, 6000)로 옮긴다.
        // 90°면 흑 진영이 오른쪽, 270°면 왼쪽이다. 좌표는 16칸과 양쪽 0.4칸 여백으로 직접 구했다.
        let stoneX: CGFloat = rotation == "회전 90°" ? 13.4 / 16.8 : 3.4 / 16.8
        let placedX: CGFloat = rotation == "회전 90°" ? 10.4 / 16.8 : 6.4 / 16.8
        let stone = board.coordinate(withNormalizedOffset: CGVector(dx: stoneX, dy: 0.5))
        let placed = board.coordinate(withNormalizedOffset: CGVector(dx: placedX, dy: 0.5))
        stone.press(forDuration: 0.1, thenDragTo: placed)
        finishPlacement(in: app)
        XCTAssertEqual(board.value as? String, rotation, "배치를 마쳐도 보고 있던 방향이 유지되어야 한다")

        // 배치 입력의 역회전이 빠지면 이 자리는 비어 있어 이후 튕기기가 차례를 넘기지 못한다.
        let pullX: CGFloat = rotation == "회전 90°" ? 12.4 / 16.8 : 4.4 / 16.8
        let pullTo = board.coordinate(withNormalizedOffset: CGVector(dx: pullX, dy: 0.5))
        placed.press(forDuration: 0.1, thenDragTo: pullTo)
        XCTAssertEqual(wait(until: { turn.label == "백 차례" }, timeout: 8), .completed,
                       "회전한 판에서 옮긴 돌을 튕겨도 차례가 바뀌지 않았다: \(turn.label)")
        XCTAssertEqual(board.value as? String, rotation)
    }

    @MainActor
    func test_플레이_중_두_손가락_회전은_가까운_90도로_맞춰지고_돌을_튕길_수_있다() {
        let app = launchLocalMatch()
        finishPlacement(in: app)
        let board = app.descendants(matching: .any)["alkkagi.board"]
        let turn = app.staticTexts["header.turn"]
        XCTAssertEqual(board.value as? String, "회전 0°")
        let stonesBeforeRotation = board.label

        // 정확히 90°를 보내지 않아야 손을 뗀 뒤 가까운 사분 방향으로 맞추는 동작도 검증한다.
        board.rotate(.pi * 70 / 180, withVelocity: .pi / 2)
        XCTAssertEqual(wait(until: {
            ["회전 90°", "회전 270°"].contains(board.value as? String ?? "")
        }), .completed, "70° 회전을 가까운 90° 방향으로 맞추지 않았다: \(String(describing: board.value))")
        let rotation = board.value as? String
        XCTAssertEqual(turn.label, "흑 차례", "두 손가락 회전만으로 돌이 튕겨지면 안 된다")
        XCTAssertEqual(board.label, stonesBeforeRotation, "두 손가락 회전만으로 돌이 사라지면 안 된다")

        // 회전한 기본 흑 돌 (8000, 3000)을 잡아 (8000, 1000) 쪽으로 당긴다.
        // 그리기만 돌리고 입력 좌표를 그대로 읽으면 이 자리에 있는 돌을 잡을 수 없다.
        let stoneX: CGFloat = rotation == "회전 90°" ? 13.4 / 16.8 : 3.4 / 16.8
        let pullX: CGFloat = rotation == "회전 90°" ? 15.4 / 16.8 : 1.4 / 16.8
        let stone = board.coordinate(withNormalizedOffset: CGVector(dx: stoneX, dy: 0.5))
        let pullTo = board.coordinate(withNormalizedOffset: CGVector(dx: pullX, dy: 0.5))
        stone.press(forDuration: 0.1, thenDragTo: pullTo)
        XCTAssertEqual(wait(until: { turn.label == "백 차례" }, timeout: 8), .completed,
                       "회전한 위치의 돌을 튕겨도 차례가 바뀌지 않았다: \(turn.label)")
        XCTAssertEqual(board.value as? String, rotation, "한 번 튕긴 뒤에도 판 방향이 유지되어야 한다")
    }

    @MainActor
    private func launchLocalMatch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter"]
        app.launchArguments += ["-openingNoTimeout", "-openingComputerHand", "scissors"]
        app.launch()
        app.buttons["hub.alkkagi"].tap()
        app.buttons["menu.alkkagi.local"].tap()
        XCTAssertTrue(app.buttons["menu.alkkagi.local.start"].waitForExistence(timeout: 5))
        app.buttons["menu.alkkagi.local.start"].tap()
        app.finishOpening(local: true)
        XCTAssertTrue(app.descendants(matching: .any)["alkkagi.board"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["alkkagi.placeDone"].waitForExistence(timeout: 5))
        XCTAssertEqual(wait(until: { !app.descendants(matching: .any)["turn.banner"].exists }), .completed)
        return app
    }

    @MainActor
    private func finishPlacement(in app: XCUIApplication) {
        let done = app.buttons["alkkagi.placeDone"]
        let turn = app.staticTexts["header.turn"]
        XCTAssertEqual(wait(until: { done.isEnabled }), .completed)
        done.tap()
        XCTAssertEqual(wait(until: { turn.label == "백 배치" }), .completed,
                       "흑이 놓은 뒤 백 배치가 오지 않았다: \(turn.label)")
        XCTAssertEqual(wait(until: { done.isEnabled }), .completed)
        done.tap()
        XCTAssertEqual(wait(until: { turn.label == "흑 차례" }), .completed,
                       "둘 다 놓았는데 흑 차례가 오지 않았다: \(turn.label)")
        XCTAssertEqual(wait(until: { !app.descendants(matching: .any)["turn.banner"].exists }), .completed)
    }

    /// 조건이 참이 될 때까지 기다린다. 차례 표시는 재생이 끝나야 바뀌어 존재 여부로는 볼 수 없다.
    @MainActor
    private func wait(until condition: @escaping () -> Bool, timeout: TimeInterval = 5) -> XCTWaiter.Result {
        let predicate = NSPredicate { _, _ in condition() }
        return XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: timeout)
    }
}
