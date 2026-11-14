import SwiftUI

/// 장면의 종류를 모르고 제목과 그림, 표시기와 실패 동작을 배치한다.
struct SceneLoadingCover<Indicator: View>: View {
    let identifier: String
    let title: String
    let background: Image
    let surface: Color
    let foreground: Color
    let retryForeground: Color
    let failed: Bool
    let retry: () -> Void
    let leave: () -> Void
    @ViewBuilder let indicator: () -> Indicator

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                surface
                background.resizable().scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height).clipped().accessibilityHidden(true)
                LinearGradient(stops: [
                    .init(color: .clear, location: failed ? 0.25 : 0.5),
                    .init(color: surface, location: failed ? 0.58 : 1)
                ], startPoint: .top, endPoint: .bottom)
                VStack(spacing: 24) {
                    Text(title).font(.largeTitle.bold()).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true).accessibilityHidden(true)
                    if failed {
                        Text("판을 불러오지 못했다").font(.body.weight(.semibold))
                            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        Button(action: retry) {
                            Text("다시 시도").font(.headline).multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .padding(.horizontal, 24).padding(.vertical, 10)
                        }
                            .buttonStyle(.plain).foregroundStyle(retryForeground)
                            .background(foreground, in: RoundedRectangle(cornerRadius: 20))
                            .accessibilityIdentifier("\(identifier).retry")
                    } else { indicator() }
                }.padding(32).padding(.bottom, max(geometry.safeAreaInsets.bottom, 36))
                    .frame(maxWidth: .infinity).foregroundStyle(foreground)
            }
            .overlay(alignment: .topLeading) {
                Button(action: leave) {
                    Image(systemName: "chevron.left").font(.system(size: 20, weight: .bold))
                        .frame(width: 48, height: 48).background(surface.opacity(0.94), in: Circle()).foregroundStyle(foreground)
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
