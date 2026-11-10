import XCTest

final class MultiOpeningUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch(_ count: Int, _ phase: String, large: Bool = false, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeAccount", "주사위#0042", "-fakeWallet",
                               "-fakeMultiOpening", String(count), phase,
                               "-UIPreferredContentSizeCategoryName",
                               large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"] + extra
        app.launch()
        XCTAssertTrue(element(app, "multi.opening").waitForExistence(timeout: 8))
        return app
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor
    private func assertSeats(_ app: XCUIApplication, count: Int, me: Int = 0) {
        let frames = (0..<count).map { element(app, "multi.seat.\($0)").frame }
        let screen = app.windows.firstMatch.frame.insetBy(dx: -1, dy: -1)
        for id in 0..<count {
            XCTAssertFalse(frames[id].isEmpty)
            XCTAssertTrue(screen.contains(frames[id]), "좌석 \(id)가 화면 밖이다: \(frames[id])")
            for other in (id + 1)..<count {
                XCTAssertFalse(frames[id].intersects(frames[other]), "좌석 \(id)와 \(other)가 겹친다")
            }
            if id != me { XCTAssertLessThan(frames[id].maxY, frames[me].minY, "내 자리가 맨 아래가 아니다") }
        }
        if count == 3 {
            XCTAssertEqual(frames[(me + 1) % 3].midY, frames[(me + 2) % 3].midY, accuracy: 2)
        } else {
            XCTAssertLessThan(frames[(me + 2) % 4].maxY, frames[(me + 1) % 4].minY)
            XCTAssertEqual(frames[(me + 1) % 4].midY, frames[(me + 3) % 4].midY, accuracy: 2)
        }
        XCTAssertLessThan(frames[(me + 1) % count].midX, frames[(me + count - 1) % count].midX)
    }

    @MainActor
    private func assertControls(_ app: XCUIApplication, _ ids: [String], count: Int) {
        for id in ids {
            let button = app.buttons[id]
            XCTAssertTrue(button.exists && button.isHittable, id)
            XCTAssertTrue(app.windows.firstMatch.frame.contains(button.frame), "단추가 잘린다: \(id), \(button.frame)")
            if app.windows.firstMatch.frame.width < 400 {
                XCTAssertLessThanOrEqual(button.frame.maxY, app.windows.firstMatch.frame.maxY - 34,
                                         "선택 단추가 홈 표시 영역을 침범하지 않는다")
            }
            for seat in 0..<count {
                XCTAssertFalse(button.frame.intersects(element(app, "multi.seat.\(seat)").frame))
            }
        }
    }

    @MainActor
    private func checkPhases(count: Int, large: Bool) {
        for phase in ["throwing", "reveal", "redo", "narrowed", "direction", "decided"] {
            let app = launch(count, phase, large: large)
            assertSeats(app, count: count)
            let message = element(app, "multi.message")
            XCTAssertTrue(message.exists)
            if large {
                for id in ["multi.title", "multi.message"] {
                    let heading = element(app, id)
                    XCTAssertTrue(app.windows.firstMatch.frame.contains(heading.frame),
                                  "제목과 안내가 화면 안에서 모두 보인다: \(phase), \(id), \(heading.frame)")
                }
            }
            if large, app.windows.firstMatch.frame.width < 400 {
                XCTAssertTrue(app.windows.firstMatch.frame.contains(message.frame),
                              "안내가 화면 안에서 모두 보인다: \(phase), \(message.frame), \(app.windows.firstMatch.frame)")
                for seat in 0..<count {
                    // 번호의 마지막 한 글자가 셋째 줄로 넘어가면 좌석이 이 높이를 넘는다.
                    XCTAssertLessThanOrEqual(element(app, "multi.seat.\(seat)").frame.height, 120,
                                             "작은 화면에서도 이름과 번호가 두 줄 안에 들어간다")
                }
            }
            switch phase {
            case "throwing":
                for seat in 1..<count {
                    XCTAssertTrue(element(app, "multi.seat.\(seat)").label.contains("냈다"))
                    for hand in ["바위", "보", "가위"] {
                        XCTAssertFalse(element(app, "multi.seat.\(seat)").label.components(separatedBy: ", ").contains(hand))
                    }
                }
                assertControls(app, ["multi.hand.rock", "multi.hand.scissors", "multi.hand.paper"], count: count)
            case "reveal":
                for seat in 0..<count {
                    XCTAssertTrue(element(app, "multi.seat.\(seat)").label.contains(seat < 2 ? "바위" : "가위"))
                }
                XCTAssertFalse(app.buttons["multi.hand.rock"].exists)
            case "redo":
                XCTAssertEqual(message.label, count == 3 ? "모두 같은 손이라 다시 낸다" : "세 손이 다 나와 다시 낸다")
            case "narrowed":
                XCTAssertEqual(message.label, "이긴 사람끼리 다시 낸다")
                for seat in 0..<count {
                    XCTAssertTrue(element(app, "multi.seat.\(seat)").label.contains(seat < 2 ? "이겼다" : "빠졌다"))
                }
            case "direction":
                assertControls(app, ["multi.direction.clockwise", "multi.direction.counterclockwise"], count: count)
                let forward = "첫 번째 나#0001, 두 번째 주사위#0042, 세 번째 상대#0007" + (count == 4 ? ", 네 번째 컴퓨터 (보통)" : "")
                let backward = count == 3 ? "첫 번째 나#0001, 두 번째 상대#0007, 세 번째 주사위#0042" : "첫 번째 나#0001, 두 번째 컴퓨터 (보통), 세 번째 상대#0007, 네 번째 주사위#0042"
                XCTAssertEqual(app.buttons["multi.direction.clockwise"].label, "시계 방향, \(forward)")
                XCTAssertEqual(app.buttons["multi.direction.counterclockwise"].label, "반시계 방향, \(backward)")
            default:
                XCTAssertTrue(element(app, "multi.order").exists)
                for (seat, ordinal) in ["첫 번째", "두 번째", "세 번째", "네 번째"].prefix(count).enumerated() {
                    XCTAssertTrue(element(app, "multi.seat.\(seat)").label.contains(ordinal))
                }
            }
            capture(app, "multi-\(count)-\(phase)\(large ? "-ax5" : "")")
            if phase == "throwing" {
                app.buttons["multi.hand.rock"].tap()
                XCTAssertTrue(app.buttons["multi.hand.rock"].waitForNonExistence(timeout: 3))
                for seat in 0..<count {
                    XCTAssertTrue(element(app, "multi.seat.\(seat)").label.contains(seat < 2 ? "바위" : "가위"))
                }
            }
            if phase == "direction" {
                app.buttons["multi.direction.counterclockwise"].tap()
                XCTAssertTrue(element(app, "multi.order").waitForExistence(timeout: 3))
                XCTAssertTrue(element(app, "multi.seat.\(count - 1)").label.contains("두 번째"))
            }
            app.terminate()
        }
    }

    @MainActor func test_threeSeatsAllPhases() { checkPhases(count: 3, large: false) }
    @MainActor func test_fourSeatsAllPhases() { checkPhases(count: 4, large: false) }
    @MainActor func test_threeSeatsAllPhasesAX5() { checkPhases(count: 3, large: true) }
    @MainActor func test_fourSeatsAllPhasesAX5() { checkPhases(count: 4, large: true) }

    @MainActor
    func test_AX5_짧은_영역에서도_손과_방향_단추가_보인다() {
        for count in [3, 4] {
            for phase in ["throwing", "direction"] {
                let app = launch(count, phase, large: true, extra: ["-fakeMultiOpeningHeight", "700"])
                let controls = phase == "throwing" ? ["multi.hand.rock", "multi.hand.scissors", "multi.hand.paper"]
                    : ["multi.direction.clockwise", "multi.direction.counterclockwise"]
                capture(app, "multi-\(count)-\(phase)-short-ax5")
                assertSeats(app, count: count)
                assertControls(app, controls, count: count)
                let viewport = app.scrollViews.firstMatch.frame
                for id in controls { XCTAssertLessThanOrEqual(app.buttons[id].frame.maxY, viewport.maxY) }
                if phase == "direction" {
                    // 좌석은 짧은 이름 한 줄로 보이지만 접근성 이름은 번호와 난이도까지 읽는다.
                    XCTAssertTrue(element(app, "multi.seat.2").label.hasPrefix("상대#0007"))
                    if count == 4 { XCTAssertTrue(element(app, "multi.seat.3").label.hasPrefix("컴퓨터 (보통)")) }
                }
                app.buttons[controls[0]].tap()
                XCTAssertTrue(app.buttons[controls[0]].waitForNonExistence(timeout: 3))
                app.terminate()
            }
        }
    }

    @MainActor
    func test_otherChooserWaitsAndLocalSeatRotatesToBottom() {
        let app = launch(4, "direction", large: true, extra: ["-fakeMultiOpeningMe", "2", "-fakeMultiOpeningChooser", "1"])
        assertSeats(app, count: 4, me: 2)
        XCTAssertEqual(element(app, "multi.message").label, "주사위#0042가 차례 방향을 고른다")
        XCTAssertFalse(app.buttons["multi.direction.clockwise"].exists)
        XCTAssertFalse(app.buttons["multi.hand.rock"].exists)
        capture(app, "multi-4-direction-waiting-ax5")
    }

    @MainActor
    func test_throwingShowsTimerRing() {
        let app = launch(3, "throwing")
        let clock = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "남은 시간")).firstMatch
        XCTAssertTrue(clock.waitForExistence(timeout: 2), "손을 낼 때 TimerRing이 보여야 한다")
        XCTAssertTrue(app.windows.firstMatch.frame.contains(clock.frame))
        app.buttons["multi.hand.scissors"].tap()
        XCTAssertTrue(clock.waitForNonExistence(timeout: 2))
    }

    @MainActor
    func test_submittedOrEliminatedLocalSeatCannotThrowAgain() {
        for state in ["thrown", "out"] {
            let app = launch(4, "throwing", extra: ["-fakeMultiOpeningLocalState", state])
            XCTAssertFalse(app.buttons["multi.hand.rock"].exists)
            XCTAssertTrue(element(app, "multi.seat.0").label.contains(state == "thrown" ? "냈다" : "빠졌다"))
            XCTAssertFalse(element(app, "multi.seat.0").label.components(separatedBy: ", ").contains("바위"))
            app.terminate()
        }
    }

    @MainActor
    func test_reducedMotionRevealsAllHandsAndClockwiseChoiceWorks() {
        let app = launch(4, "throwing", extra: ["-fakeMultiOpeningReduceMotion"])
        app.buttons["multi.hand.paper"].tap()
        XCTAssertTrue(element(app, "multi.seat.0").label.contains("보"))
        for seat in 1..<4 { XCTAssertTrue(element(app, "multi.seat.\(seat)").label.contains(seat == 1 ? "바위" : "가위")) }
        capture(app, "multi-4-reveal-reduce-motion")
        app.terminate()
        let direction = launch(3, "direction")
        direction.buttons["multi.direction.clockwise"].tap()
        XCTAssertTrue(element(direction, "multi.order").waitForExistence(timeout: 3))
        XCTAssertTrue(element(direction, "multi.seat.1").label.contains("두 번째"))
    }
}
