import SwiftUI

/// 확인창 동안 뒤 판의 터치와 VoiceOver 탐색을 함께 막는다.
private struct TournamentLeaveConfirmation: ViewModifier {
    @Binding var isPresented: Bool
    let onLeave: () -> Void

    func body(content: Content) -> some View {
        ZStack {
            content
                .allowsHitTesting(!isPresented)
                .accessibilityElement(children: isPresented ? .ignore : .contain)
                .accessibilityHidden(isPresented)
            if isPresented {
                LeaveTournamentMatchPopup(onStay: { isPresented = false }, onLeave: {
                    isPresented = false
                    onLeave()
                })
            }
        }
    }
}

private struct LeaveTournamentMatchPopup: View {
    let onStay: () -> Void
    let onLeave: () -> Void
    private let theme = Theme.felt

    var body: some View {
        DimmedPopup(onDismiss: onStay) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("판에서 나갈까?")
                        .font(.system(.title3, design: .rounded, weight: .heavy))
                        .foregroundStyle(theme.ink)
                    Text("나가면 이 판을 기권하고 토너먼트에서 떨어진다")
                        .font(.body.weight(.medium))
                        .foregroundStyle(theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("tournament.leave.popup")
                VStack(spacing: 10) {
                    Button(action: onStay) {
                        Text("계속 두기").frame(maxWidth: .infinity).brassButton(prominent: true)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("tournament.leave.stay")
                    Button(role: .destructive, action: onLeave) {
                        Text("기권하고 나가기")
                            .font(.system(.body, design: .rounded, weight: .bold))
                            .foregroundStyle(theme.error)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(theme.error.opacity(0.12), in: RoundedRectangle(cornerRadius: 20))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("tournament.leave.confirm")
                }
            }
        }
        .environment(\.theme, theme)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onStay)
    }
}

extension View {
    func tournamentLeaveConfirmation(isPresented: Binding<Bool>, onLeave: @escaping () -> Void) -> some View {
        modifier(TournamentLeaveConfirmation(isPresented: isPresented, onLeave: onLeave))
    }
}
