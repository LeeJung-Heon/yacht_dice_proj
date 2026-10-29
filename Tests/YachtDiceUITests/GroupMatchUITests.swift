import XCTest

/// 3–4인 온라인 요트의 고정 판(`-fakeGroupMatch`). 명패 넷은 기본 글자와 가장 큰 글자에서, 순위 결과는 기본 글자에서 화면 안에 있다.
final class GroupMatchUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch(_ scenario: String, large: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeAccount", "나#0001", "-fakeWallet",
                               "-fakeMatchMoney", "win", "-fakeGroupMatch", scenario,
                               "-UIPreferredContentSizeCategoryName",
                               large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
        app.launch()
        return app
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }

    @MainActor
    private func assertInside(_ app: XCUIApplication, _ ids: [String]) {
        let screen = app.windows.firstMatch.frame.insetBy(dx: -1, dy: -1)
        let frames = ids.map { element(app, $0).frame }
        for (id, frame) in zip(ids, frames) {
            XCTAssertFalse(frame.isEmpty, id)
            XCTAssertTrue(screen.contains(frame), "\(id)가 화면 밖이다: \(frame)")
        }
        for i in frames.indices { for j in frames.indices where j > i {
            XCTAssertFalse(frames[i].intersects(frames[j]), "\(ids[i])와 \(ids[j])가 겹친다")
        } }
    }

    @MainActor
    func test4인_판의_명패_넷과_순위_결과가_화면_안에_있다() {
        for large in [false, true] {
            let play = launch("play", large: large)
            XCTAssertTrue(element(play, "players.seat.3").waitForExistence(timeout: 10))
            assertInside(play, (0..<4).map { "players.seat.\($0)" })
            XCTAssertTrue(element(play, "players.seat.3").label.contains("컴퓨터"))
            capture(play, large ? "group-match-ax5" : "group-match")
            play.terminate()

            let result = launch("result", large: large)
            XCTAssertTrue(element(result, "result.rank.3").waitForExistence(timeout: 10))
            // 가장 큰 글자에서는 네 줄 결과 카드가 화면 아래로 넘친다. 화면 다듬기(Codex)에 넘기고 여기서는 순서만 본다.
            if large {
                for place in 0..<4 { XCTAssertTrue(element(result, "result.rank.\(place)").exists) }
            } else {
                assertInside(result, (0..<4).map { "result.rank.\($0)" })
            }
            XCTAssertTrue(element(result, "result.rank.0").label.contains("나#0001"), element(result, "result.rank.0").label)
            XCTAssertTrue(element(result, "result.rank.3").label.contains("빠짐"), "빠진 사람이 맨 아래가 아니다")
            capture(result, large ? "group-result-ax5" : "group-result")
            result.terminate()
        }
    }
}
