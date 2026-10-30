import SwiftUI

struct SettingsSheet: View {
    private let theme = Theme.felt
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showingHwatuCredits = false
    @AppStorage(FeedbackSettings.soundKey) private var soundEnabled = true
    @AppStorage(FeedbackSettings.hapticsKey) private var hapticsEnabled = true

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackground()
                ScrollView {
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
                        Button { showingHwatuCredits = true } label: {
                            Label("화투 그림 출처", systemImage: "rectangle.stack")
                                .font(.body.weight(.medium))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        .accessibilityIdentifier("settings.hwatuCredits")
                    }
                    .tint(theme.brass)
                    .foregroundStyle(theme.ink)
                    .paperCard()
                    .padding(16)
                }
            }
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $showingHwatuCredits) { HwatuCreditsView() }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") { dismiss() }
                }
            }
        }
        .environment(\.theme, theme)
        .tint(theme.brass)
        .preferredColorScheme(.dark)
        .presentationDetents(typeSize.isAccessibilitySize || showingHwatuCredits ? [.large] : [.medium])
    }
}

/// 앱 안에 적을 문의 주소(App Store 1.2).
enum SupportContact {
    static let email: String? = "rarecandys@icloud.com"
}
