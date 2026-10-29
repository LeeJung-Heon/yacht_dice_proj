import SwiftUI

/// 처음 연 온라인 판에서만 명패의 신고·차단 방법을 알린다. 본 기록은 앱을 다시 열어도 남는다.
struct OnlineSafetyHint: ViewModifier {
    let active: Bool
    @AppStorage("hasSeenOnlineSafetyHint") private var hasSeen = false
    @Environment(\.theme) private var theme
    @State private var showing = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if showing {
                    Text("명패를 길게 누르면 신고·차단할 수 있다")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .paperCard(padding: 12).padding(.horizontal, 24).padding(.top, 118)
                        .allowsHitTesting(false).transition(.opacity)
                        .accessibilityIdentifier("safety.hint")
                }
            }
            .task(id: active) {
                showing = false
                guard active, !hasSeen else { return }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                hasSeen = true
                withAnimation(.easeOut(duration: 0.2)) { showing = true }
                do { try await Task.sleep(for: .seconds(4)) } catch { showing = false; return }
                withAnimation(.easeOut(duration: 0.2)) { showing = false }
            }
    }
}

extension View {
    func onlineSafetyHint(active: Bool) -> some View { modifier(OnlineSafetyHint(active: active)) }
}
