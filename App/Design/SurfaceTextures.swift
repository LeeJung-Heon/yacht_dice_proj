import SwiftUI
import CoreGraphics

/// 종이·가죽·펠트 질감. 가죽은 3D 트레이와 같은 생성기(`SceneMaterials`)를 쓴다.
///
/// 가죽은 색이 있는 텍스처를 그대로 깐다. 종이와 펠트는 회색 결을 알파에 담아 바탕 위에 얹는다.
/// `scale: 2`로 만들어 512px가 256pt가 되게 한다 — 1x로 깔면 화면에서 픽셀이 세 배로 뭉개져 얼룩처럼 보인다.
@MainActor
enum SurfaceTextures {
    enum Kind: CaseIterable, Sendable { case paper, leather, felt }

    private static var cache: [Kind: Image] = [:]

    static var paper: Image { image(.paper) }
    static var leather: Image { image(.leather) }
    static var felt: Image { image(.felt) }

    private static func image(_ kind: Kind) -> Image {
        if let hit = cache[kind] { return hit }
        let made = makeGrain(kind: kind, size: 512).map { Image(decorative: $0, scale: 2) } ?? Image(systemName: "square")
        cache[kind] = made
        return made
    }

    nonisolated static func makeGrain(kind: Kind, size: Int) -> CGImage? {
        switch kind {
        case .leather:
            return SceneMaterials.leatherAlbedo(vignette: false, size: size).makeImage()
        case .felt:
            // 주기 경계가 맞는 고운 3옥타브 결을 타일 하나로 만들어 재사용한다.
            let period = max(1, Int((Float(size) * 0.81).rounded()))
            var canvas = PixelCanvas(width: size, height: size)
            canvas.fill { u, v in
                let grain = Noise.fbm(u * Float(period), v * Float(period),
                                      period: period, octaves: 3, seed: 47)
                let alpha = 0.25 + abs(grain - 0.5) * 1.5
                let gray = grain * alpha
                return SIMD4(gray, gray, gray, alpha)
            }
            return canvas.makeImage()
        case .paper:
            // 잔 섬유 결. 알파는 작게 — 종이는 거의 평평해야 한다.
            var canvas = PixelCanvas(width: size, height: size)
            canvas.fill { u, v in
                let fiber = Noise.fbm(u * 128, v * 128, period: 128, octaves: 2, seed: 101)
                let speck = Noise.value(u * 300, v * 300, period: 300, seed: 103)
                let n = fiber * 0.6 + speck * 0.4 - 0.5
                let bright: Float = n > 0 ? 1 : 0
                return SIMD4(bright, bright, bright, min(1, abs(n) * 1.6))
            }
            return canvas.makeImage()
        }
    }
}
