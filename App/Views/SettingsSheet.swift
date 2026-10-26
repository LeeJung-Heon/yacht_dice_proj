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
