import SwiftUI

/// 모든 화면에 같은 위치로 깔리는 정지 펠트 바탕이다.
struct FeltBackground: View {
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            let lightRadiusX = width * 0.82
            let lightRadiusY = height * 0.46

            ZStack {
                theme.table

                Circle()
                    .fill(RadialGradient(stops: [
                        .init(color: theme.feltLight, location: 0),
                        .init(color: .clear, location: 0.8)
                    ], center: .center, startRadius: 0, endRadius: lightRadiusX))
                    .frame(width: lightRadiusX * 2, height: lightRadiusX * 2)
                    .scaleEffect(x: 1, y: lightRadiusY / max(lightRadiusX, 1))
                    .position(x: width * 0.5, y: height * -0.13)

                LinearGradient(stops: [
                    .init(color: theme.feltShade, location: 0),
                    .init(color: .clear, location: 0.54)
                ], startPoint: .bottom, endPoint: .top)

                LinearGradient(stops: [
                    .init(color: theme.feltShade, location: 0),
                    .init(color: .clear, location: 0.15),
                    .init(color: .clear, location: 0.85),
                    .init(color: theme.feltShade, location: 1)
                ], startPoint: .leading, endPoint: .trailing)

                SurfaceTextures.felt.resizable(resizingMode: .tile)
                    .opacity(0.06)
                    .blendMode(.softLight)
            }
            .frame(width: width, height: height)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
