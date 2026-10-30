import GameCore
import Testing
import UIKit
@testable import YachtDice

@Suite("화투 그림 자산")
@MainActor
struct HwatuAssetTests {
    @Test("앞면 48장과 뒷면을 앱 번들에서 읽는다")
    func 모든_그림() {
        #expect(HwatuCard.allCases.count == 48)
        for name in HwatuCard.allCases.map({ "hwatu-\($0.rawValue)" }) + ["hwatu-back"] {
            let image = UIImage(named: name)
            #expect(image != nil, "그림이 없다: \(name)")
            if let image {
                #expect(abs(image.size.width / image.size.height - 92.0 / 144.0) < 0.001)
            }
        }
    }

    @Test("그림 출처 원문을 앱 번들에 둔다")
    func 라이선스_리소스() throws {
        let url = try #require(Bundle.main.url(forResource: "Hwatu-LICENSE", withExtension: "txt"))
        let notice = try String(contentsOf: url, encoding: .utf8)
        #expect(notice.contains("Marcus Richert"))
        #expect(notice.contains("Louie Mantia, Jr."))
        #expect(notice.contains("CC BY-SA 4.0"))
        #expect(notice.contains("Modified by Yacht Dice project"))
    }
}
