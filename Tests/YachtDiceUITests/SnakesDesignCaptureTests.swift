import XCTest

/// 같은 카메라와 초기 상태로 모델 교체 전후를 비교한다.
final class SnakesDesignCaptureTests: XCTestCase {
    @MainActor func test_다섯_맵의_기본_위_세배_화면을_남긴다() async throws {
        continueAfterFailure = false
        let maps = ProcessInfo.processInfo.environment["SNAKES_CAPTURE_MAPS"]?.split(separator: ",").map(String.init) ?? ["gym", "ice", "pool", "workshop", "moon"]
        for map in maps {
            let app = XCUIApplication()
            app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-snakesFixture", "intro-\(map)", "-snakesReduceMotion", "-snakesMeasureFrames"]
            app.launch()
            let start = app.buttons["snakes.intro.start"]
            XCTAssertTrue(start.waitForExistence(timeout: 30))
            start.tap()
            let board = app.descendants(matching: .any)["snakes.board"].firstMatch
            XCTAssertTrue(board.waitForExistence(timeout: 10))
            let loaded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "준비됨"), object: board)
            XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 30), .completed)
            func capture(_ angle: String) async throws -> XCUIScreenshot {
                try await Task.sleep(for: .seconds(2))
                let screenshot = XCUIScreen.main.screenshot()
                let shot = XCTAttachment(screenshot: screenshot)
                shot.name = "design-\(map)-\(angle)"
                shot.lifetime = .keepAlways
                add(shot)
                return screenshot
            }
            let measured = app.descendants(matching: .any)["snakes.fixture.metrics"].firstMatch
            XCTAssertTrue(measured.waitForExistence(timeout: 15))
            let timing = XCTAttachment(string: measured.value as? String ?? "없음")
            timing.name = "design-\(map)-metrics"; timing.lifetime = .keepAlways; add(timing)
            let defaultShot = try await capture("default")
            app.buttons["snakes.camera"].tap()
            let topShot = try await capture("top")
            XCTAssertGreaterThan(changedFraction(defaultShot, topShot), 0.08, "카메라가 실제 판의 화면을 바꿔야 한다.")
            app.buttons["snakes.camera"].tap()
            let returned = try await capture("returned")
            XCTAssertLessThan(changedFraction(defaultShot, returned), 0.03, "기본 시점으로 돌아와야 한다.")
            app.pinch(withScale: 3.5, velocity: 2)
            XCTAssertTrue(app.buttons["snakes.board.reset"].waitForExistence(timeout: 5))
            let pinched = try await capture("pinched")
            XCTAssertGreaterThan(changedFraction(returned, pinched), 0.10, "확대가 화면에 반영되어야 한다.")
            // XCTest 핀치는 회전도 합성하므로 비교 사진은 기본 각도·정확히 3배인 같은 초기 상태로 찍는다.
            app.terminate()
            app.launchArguments.append("-snakesCaptureZoom3")
            app.launch()
            XCTAssertTrue(start.waitForExistence(timeout: 30)); start.tap()
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "준비됨"), object: board)], timeout: 30), .completed)
            let zoomed = try await capture("zoom3")
            XCTAssertGreaterThan(changedFraction(defaultShot, zoomed), 0.10)
            app.terminate()
        }
    }

    private func changedFraction(_ before: XCUIScreenshot, _ after: XCUIScreenshot) -> Double {
        func pixels(_ screenshot: XCUIScreenshot) -> [UInt8] {
            let image = screenshot.image.cgImage!
            let region = CGRect(x: CGFloat(image.width) * 0.05, y: CGFloat(image.height) * 0.30,
                                width: CGFloat(image.width) * 0.9, height: CGFloat(image.height) * 0.42)
            let crop = image.cropping(to: region)!
            var bytes = [UInt8](repeating: 0, count: 120 * 120 * 4)
            bytes.withUnsafeMutableBytes { data in
                let context = CGContext(data: data.baseAddress, width: 120, height: 120, bitsPerComponent: 8,
                                        bytesPerRow: 480, space: CGColorSpaceCreateDeviceRGB(),
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                context.draw(crop, in: CGRect(x: 0, y: 0, width: 120, height: 120))
            }
            return bytes
        }
        let a = pixels(before), b = pixels(after)
        let changed = stride(from: 0, to: a.count, by: 4).filter { i in
            (0..<3).map { abs(Int(a[i+$0])-Int(b[i+$0])) }.max()! > 25
        }.count
        return Double(changed) / 14_400
    }

}
