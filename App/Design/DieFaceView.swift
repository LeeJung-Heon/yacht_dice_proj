import SwiftUI

/// 상아색 주사위 면. 3D 주사위와 같은 눈 배치(`DiePipTexture.pipLayout`)를 쓴다.
/// value 0이면 굴리기 전의 빈 면.
struct DieFaceView: View {
    @Environment(\.theme) private var theme
    let value: Int
    var isHeld: Bool = false
    var size: CGFloat = 48
    /// 주사위 모서리. 칸 안에 놓일 때는 칸과 동심이 되도록 바깥에서 정해 준다.
    var cornerRadius: CGFloat? = nil
    /// 고정 받침이 주사위 밖으로 나온 폭.
    var platePadding: CGFloat? = nil

    private var radius: CGFloat { cornerRadius ?? size * 0.2 }
    private var plate: CGFloat { platePadding ?? size * 0.09 }

    static func pipPoints(for value: Int) -> [CGPoint] {
        (1...6).contains(value) ? DiePipTexture.pipLayout(for: value) : []
    }

    var body: some View {
        ZStack {
            // 고정된 주사위는 황동 받침 위에 놓인다 — 테두리만으로는 눈이 빽빽한 4·5·6에서 구분이 안 됐다
            // 받침은 주사위와 같은 중심의 곡선이고, 빛이 칸 밖으로 번지지 않게 작게 둔다.
            if isHeld {
                RoundedRectangle(cornerRadius: radius + plate)
                    .fill(theme.brass)
                    .padding(-plate)
                    .shadow(color: theme.brass.opacity(0.5), radius: 2)
            }
            RoundedRectangle(cornerRadius: radius)
                .fill(LinearGradient(colors: [theme.ivory, theme.ivory.opacity(0.85)],
                                     startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.25), radius: isHeld ? 5 : 2, y: isHeld ? 4 : 1)
            RoundedRectangle(cornerRadius: radius)
                .strokeBorder(isHeld ? theme.brassInk.opacity(0.6) : Color.black.opacity(0.12), lineWidth: 2)
            GeometryReader { geo in
                ForEach(Array(Self.pipPoints(for: value).enumerated()), id: \.offset) { _, point in
                    Circle()
                        .fill(theme.pip)
                        .frame(width: size * 0.17, height: size * 0.17)
                        .position(x: point.x * geo.size.width, y: point.y * geo.size.height)
                }
            }
        }
        .frame(width: size, height: size)
        .opacity(value == 0 ? 0.55 : 1)
    }
}
