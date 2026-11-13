import XCTest

/// 녹화용 실행 인자가 고른 맵의 실제 경로와 겹침 사건을 재생하는지 확인한다.
final class SnakesMotionFixtureUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private let titles = ["gym": "구름 정글짐", "ice": "얼음 골짜기", "pool": "햇살 물놀이장", "workshop": "황동 공방", "moon": "달빛 분화구"]

    @MainActor private func open(_ map: String, scene: String, from: Int? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-snakesFixture", scene,
                               "-snakesFixtureMap", map, "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        if let from { app.launchArguments += ["-snakesFixtureFrom", String(from)] }
        app.launch()
        let title = app.descendants(matching: .any)["snakes.table"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 30))
        XCTAssertEqual(title.label, titles[map])
        XCTAssertTrue(app.descendants(matching: .any)["snakes.fixture.ready"].firstMatch.waitForExistence(timeout: 25))
        return app
    }

    @MainActor func test_녹화용_맵과_경로가_엔진의_도착_칸을_재생한다() {
        let cases: [(String, String, Int, Int)] = [
            ("ice", "climb", 7, 25), ("ice", "descend", 62, 45),
            ("gym", "climb", 42, 65), ("gym", "descend", 39, 18),
            ("pool", "climb", 8, 26), ("pool", "descend", 28, 5),
            ("workshop", "climb", 9, 31), ("workshop", "descend", 26, 4),
            ("moon", "climb", 13, 33), ("moon", "descend", 27, 7)
        ]
        for (map, scene, from, to) in cases {
            let app = open(map, scene: scene, from: from)
            XCTAssertEqual(app.descendants(matching: .any)["snakes.seat.0.cell"].firstMatch.label, "\(to)칸")
            app.terminate()
        }
    }

    @MainActor func test_다섯_맵의_녹화에서_네_말이_같은_칸에_모인다() {
        for map in ["gym", "ice", "pool", "workshop", "moon"] {
            let app = open(map, scene: "stack-four")
            for seat in 0..<4 {
                XCTAssertEqual(app.descendants(matching: .any)["snakes.seat.\(seat).cell"].firstMatch.label, "5칸")
            }
            app.terminate()
        }
    }
}
