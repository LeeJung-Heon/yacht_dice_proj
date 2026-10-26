import Testing
import Foundation
import CoreGraphics
@testable import YachtDice

@Suite("표면 질감")
struct SurfaceTexturesTests {
    @Test("세 질감이 만들어지고 정사각이며, 알파가 전부 같지 않다(결이 있다)",
          arguments: [SurfaceTextures.Kind.paper, .leather, .felt])
    func 질감(kind: SurfaceTextures.Kind) throws {
        let image = try #require(SurfaceTextures.makeGrain(kind: kind, size: 64))
        #expect(image.width == 64 && image.height == 64)
        let data = try #require(image.dataProvider?.data as Data?)
        // 가죽은 색이, 종이와 펠트는 알파가 흔들려야 한다. 어느 쪽이든 픽셀이 다양해야 결이다.
        let pixels = Set(stride(from: 0, to: data.count, by: 4).map { data[$0..<$0 + 4].map { $0 } })
        #expect(pixels.count > 16, "\(kind) 결이 평평하다")
    }

    @Test("펠트 질감은 타일 경계에서 이어진다")
    func 펠트_이음새() throws {
        let image = try #require(SurfaceTextures.makeGrain(kind: .felt, size: 64))
        let data = try #require(image.dataProvider?.data as Data?)
        func alpha(_ x: Int, _ y: Int) -> Int { Int(data[(y * 64 + x) * 4 + 3]) }
        // 왼쪽 끝과 오른쪽 끝의 알파 차가 이웃 픽셀 차의 평균 수준이어야 한다.
        let seam = (0..<64).map { abs(alpha(0, $0) - alpha(63, $0)) }.reduce(0, +) / 64
        let inner = (0..<64).map { abs(alpha(31, $0) - alpha(32, $0)) }.reduce(0, +) / 64
        #expect(seam <= inner * 2 + 4)
    }
}
