import XCTest

/// 허브에서 사과 게임을 열어 혼자 하기와 컴퓨터 대전을 끝까지 두고, 다시 하기와 나가기를 누른다. 한 판이 90초라 오래 걸린다.
final class AppleUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor func test_혼자_하기를_끝까지_둔다() throws { try play(computers: nil) }

    @MainActor func test_컴퓨터_둘과_끝까지_둔다() throws { try play(computers: 2) }

    /// 고정 지갑으로 쉬움 컴퓨터 하나를 이기면 결과 화면에 컴퓨터 보상 줄이 보이고, 60점을 넘기면 미션 달성 알림과 결과 줄이 보인다.
    @MainActor func test_쉬움_컴퓨터를_이기면_보상을_보인다() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeWallet"]
        app.launch()
        XCTAssertTrue(app.buttons["hub.yacht"].waitForExistence(timeout: 10))
        let tile = app.buttons["hub.apple"]
        for _ in 0..<8 where !(tile.exists && tile.isHittable) { app.swipeUp() }
        tile.tap()
        XCTAssertTrue(app.buttons["menu.apple.bot"].waitForExistence(timeout: 5))
        app.buttons["menu.apple.bot"].tap()
        app.buttons["apple.menu.computers.1"].tap()
        app.buttons["apple.menu.level.easy"].tap()
        XCTAssertTrue(app.staticTexts["apple.timer"].waitForExistence(timeout: 5))

        // 판이 끝날 때까지 합이 10인 가장 작은 사각형을 찾아 끌어 지운다.
        let title = app.staticTexts["apple.result.title"]
        while !title.exists, let (from, to) = try smallestRect(in: app) {
            app.descendants(matching: .any)[from].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: app.descendants(matching: .any)[to].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        }
        XCTAssertTrue(title.waitForExistence(timeout: 100))
        let mine = app.descendants(matching: .any)["apple.result.row.0"].label
        let theirs = app.descendants(matching: .any)["apple.result.row.1"].label
        XCTAssertTrue(mine.hasPrefix("1등"), "\(mine) / \(theirs)")
        let score = try XCTUnwrap(mine.split(separator: " ").last.flatMap { Int($0.dropLast()) }, mine)
        let banner = app.descendants(matching: .any)["mission.award.apple.medium"]
        if score >= 60 { XCTAssertTrue(banner.waitForExistence(timeout: 5), "60점 넘기기 알림이 뜨지 않았다") }
        let reward = app.descendants(matching: .any)["result.reward"]
        XCTAssertTrue(reward.waitForExistence(timeout: 5))
        XCTAssertTrue(reward.label.contains("5,000"), reward.label)
        capture(app, "apple-easy-win-result")
        if score >= 60 {
            XCTAssertTrue(banner.waitForNonExistence(timeout: 6))
            let row = app.descendants(matching: .any)["result.mission.apple.medium"]
            XCTAssertTrue(row.exists)
            XCTAssertTrue(row.label.contains("60점 넘기기"), row.label)
            capture(app, "apple-easy-win-result-mission")
        }
    }

    @MainActor private func play(computers: Int?) throws {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter"]
        app.launch()
        XCTAssertTrue(app.buttons["hub.yacht"].waitForExistence(timeout: 10))
        let tile = app.buttons["hub.apple"]
        for _ in 0..<8 where !(tile.exists && tile.isHittable) { app.swipeUp() }
        tile.tap()
        let name = computers.map { "apple-computers-\($0)" } ?? "apple-solo"
        if let computers {
            XCTAssertTrue(app.buttons["menu.apple.bot"].waitForExistence(timeout: 5))
            app.buttons["menu.apple.bot"].tap()
            app.buttons["apple.menu.computers.\(computers)"].tap()
            capture(app, "\(name)-menu")
            app.buttons["apple.menu.level.normal"].tap()
        } else {
            XCTAssertTrue(app.buttons["apple.menu.solo"].waitForExistence(timeout: 5))
            for id in ["apple.menu.solo", "menu.apple.bot", "menu.apple.online"] {
                // 화면 좌표로 바꾸면 44pt가 43.999999999999986pt로 읽히기도 한다.
                XCTAssertGreaterThanOrEqual(app.buttons[id].frame.height + 0.000001, 44, id)
            }
            capture(app, "\(name)-menu")
            app.buttons["apple.menu.solo"].tap()
        }
        XCTAssertTrue(app.staticTexts["apple.timer"].waitForExistence(timeout: 5))
        for seat in 1..<((computers ?? 0) + 1) {
            XCTAssertTrue(app.descendants(matching: .any)["apple.score.\(seat)"].exists, "좌석 \(seat)")
        }

        // 칸은 VoiceOver가 활성화할 수 있는 버튼이고 "행 열, 숫자"로 읽는다.
        let corner = app.buttons["apple.cell.0.0"]
        XCTAssertTrue(corner.exists)
        XCTAssertTrue(corner.label.hasPrefix("1행 1열, "), corner.label)
        XCTAssertFalse(corner.isSelected)

        // 이웃한 두 칸의 합이 10이면 끌어서 지운다. 놓으면 내 점수가 2 오른다.
        let score = app.staticTexts["apple.score.0"]
        for cleared in 1...4 {
            let (from, to) = try XCTUnwrap(neighborPair(in: app), "이웃한 합 10이 없다")
            app.descendants(matching: .any)[from].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: app.descendants(matching: .any)[to].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
            XCTAssertTrue(score.wait(for: \.label, toEqual: "내 점수 \(cleared * 2)", timeout: 3), score.label)
        }
        capture(app, "\(name)-playing")

        let title = app.staticTexts["apple.result.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 100))
        capture(app, "\(name)-result")
        XCTAssertTrue(app.descendants(matching: .any)["apple.result.row.0"].exists)
        // 혼자 하기는 끝난 판의 최고 기록(새 기록이면 그 사실)을 보이고 읽는다. 컴퓨터 대전은 기록하지 않는다.
        let best = app.descendants(matching: .any)["apple.result.best"]
        if computers == nil {
            XCTAssertTrue(best.exists)
            XCTAssertTrue(best.label.hasPrefix("새 기록, 최고 기록 ") || best.label.hasPrefix("최고 기록 "), best.label)
        } else {
            XCTAssertFalse(best.exists)
        }

        app.buttons["apple.again"].tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        XCTAssertEqual(score.label, "내 점수 0")
        app.buttons["apple.exit"].tap()
        XCTAssertTrue(app.buttons["apple.menu.solo"].waitForExistence(timeout: 5))
        if computers == nil {
            // 다시 하기로 연 판은 도중에 나가 기록하지 않았고, 메뉴는 앞 판까지의 최고 기록을 한 줄로 보인다.
            let line = app.staticTexts["apple.menu.best"]
            XCTAssertTrue(line.exists)
            XCTAssertTrue(line.label.hasPrefix("최고 기록 "), line.label)
            capture(app, "\(name)-menu-best")
        }
    }

    /// 접근성 트리를 한 번 읽어 가로나 세로로 이웃한 두 사과의 합이 10인 칸 식별자 쌍을 찾는다.
    @MainActor private func neighborPair(in app: XCUIApplication) throws -> (String, String)? {
        var values: [String: Int] = [:]
        func walk(_ node: XCUIElementSnapshot) {
            // 레이블은 "3행 2열, 7"이고 빈 칸은 숫자가 없다.
            if node.identifier.hasPrefix("apple.cell."), let value = node.label.split(separator: ", ").last.flatMap({ Int($0) }) {
                values[node.identifier] = value
            }
            node.children.forEach(walk)
        }
        walk(try app.snapshot())
        for (id, value) in values {
            let parts = id.split(separator: ".").compactMap { Int($0) }
            guard parts.count == 2 else { continue }
            for next in ["apple.cell.\(parts[0] + 1).\(parts[1])", "apple.cell.\(parts[0]).\(parts[1] + 1)"]
            where values[next].map({ $0 + value == 10 }) == true {
                return (id, next)
            }
        }
        return nil
    }

    /// 접근성 트리를 한 번 읽어 합이 10인 가장 작은 사각형의 두 모서리 칸 식별자를 찾는다. 칸이 보이지 않으면(판이 끝났으면) nil이다.
    @MainActor private func smallestRect(in app: XCUIApplication) throws -> (String, String)? {
        var values: [[Int]: Int] = [:]
        func walk(_ node: XCUIElementSnapshot) {
            if node.identifier.hasPrefix("apple.cell.") {
                let parts = node.identifier.split(separator: ".").compactMap { Int($0) }
                let value = node.label.split(separator: ", ").last.flatMap { Int($0) } ?? 0
                if parts.count == 2 { values[parts] = value }
            }
            node.children.forEach(walk)
        }
        walk(try app.snapshot())
        guard let columns = values.keys.map({ $0[0] }).max().map({ $0 + 1 }),
              let rows = values.keys.map({ $0[1] }).max().map({ $0 + 1 }) else { return nil }
        var best: (area: Int, from: [Int], to: [Int])?
        for top in 0..<rows {
            for left in 0..<columns {
                for bottom in top..<rows {
                    for right in left..<columns {
                        let area = (bottom - top + 1) * (right - left + 1)
                        if let best, area >= best.area { break }
                        var sum = 0
                        for row in top...bottom { for column in left...right { sum += values[[column, row]] ?? 0 } }
                        if sum > 10 { break }
                        if sum == 10 { best = (area, [left, top], [right, bottom]) }
                    }
                }
            }
        }
        return best.map { ("apple.cell.\($0.from[0]).\($0.from[1])", "apple.cell.\($0.to[0]).\($0.to[1])") }
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
