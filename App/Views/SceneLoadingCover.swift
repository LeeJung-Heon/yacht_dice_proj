import SwiftUI

/// 장면의 종류를 모르고 제목과 그림, 표시기와 실패 동작을 배치한다.
struct SceneLoadingCover<Indicator: View>: View {
    let identifier: String
    let title: String
    let background: Image
    let accent: Color
    let failed: Bool
    let retry: () -> Void
    let leave: () -> Void
    @ViewBuilder let indicator: () -> Indicator

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                Color(red: 0.98, green: 0.97, blue: 0.93)
                background.resizable().scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height).clipped().accessibilityHidden(true)
                LinearGradient(colors: [.clear, Color(red: 0.98, green: 0.97, blue: 0.93)], startPoint: .center, endPoint: .bottom)
                VStack(spacing: 24) {
                    Text(title).font(.largeTitle.bold()).multilineTextAlignment(.center).accessibilityHidden(true)
                    if failed {
                        Button("다시 시도", action: retry)
                            .buttonStyle(.borderedProminent).tint(accent)
                            .accessibilityIdentifier("\(identifier).retry")
                    } else { indicator() }
                }.padding(32).padding(.bottom, max(geometry.safeAreaInsets.bottom, 36))
                    .frame(maxWidth: .infinity)
            }
            .overlay(alignment: .topLeading) {
                Button(action: leave) {
                    Image(systemName: "chevron.left").font(.title3.bold())
                        .frame(width: 48, height: 48).background(.regularMaterial, in: Circle())
                }.padding(.leading, 16).padding(.top, max(geometry.safeAreaInsets.top, 54) + 8)
                    .accessibilityLabel("나가기").accessibilityIdentifier("\(identifier).leave")
            }
        }.ignoresSafeArea()
    }
}

enum SceneLoadingTiming {
    static func shouldShow(elapsed: Double, ready: Bool) -> Bool { !ready && elapsed >= 0.2 }
    static func remainingVisible(elapsed: Double) -> Double { max(0, 0.6 - elapsed) }
}
