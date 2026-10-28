import SwiftUI

struct SettingsSheet: View {
    private let theme = Theme.felt
    @Environment(\.dismiss) private var dismiss
    @AppStorage(FeedbackSettings.soundKey) private var soundEnabled = true
    @AppStorage(FeedbackSettings.hapticsKey) private var hapticsEnabled = true

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackground()
                VStack(spacing: 12) {
                    Toggle(isOn: $soundEnabled) {
                        Label("사운드", systemImage: "speaker.wave.2.fill").font(.body.weight(.medium))
                    }
                    .accessibilityIdentifier("settings.sound")
                    Toggle(isOn: $hapticsEnabled) {
                        Label("햅틱", systemImage: "hand.tap.fill").font(.body.weight(.medium))
                    }
                    .accessibilityIdentifier("settings.haptics")
                    if let email = SupportContact.email, let url = URL(string: "mailto:\(email)") {
                        Link(destination: url) {
                            Label("문의: \(email)", systemImage: "envelope.fill").font(.body.weight(.medium))
                        }
                        .accessibilityIdentifier("settings.contact")
                    }
                }
                .tint(theme.brass)
                .foregroundStyle(theme.ink)
                .paperCard()
                .padding(16)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") { dismiss() }
                }
            }
        }
        .environment(\.theme, theme)
        .tint(theme.brass)
        .preferredColorScheme(.dark)
        .presentationDetents([.medium])
    }
}

/// 앱 안에 적을 문의 주소(App Store 1.2). 주소는 사용자가 정한 뒤 넣고, 그 전에는 줄을 숨긴다.
enum SupportContact {
    static let email: String? = nil
}
