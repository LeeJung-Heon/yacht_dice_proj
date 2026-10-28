import SwiftUI

/// 닉네임을 처음 정하거나 바꾼다. 번호는 서버가 정하고 바뀌지 않는다.
struct NicknameSheet: View {
    let account: AccountSession
    private let theme = Theme.felt
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackground()
                VStack(alignment: .leading, spacing: 14) {
                    Text("다른 사람에게 닉네임#번호로 보인다")
                        .font(.body.weight(.medium)).foregroundStyle(theme.inkSecondary)
                    TextField("닉네임", text: $text)
                        .font(.title3.weight(.heavy)).foregroundStyle(theme.ink)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .submitLabel(.done).onSubmit(save)
                        .padding(12).background(theme.table.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityIdentifier("nickname.field")
                    if let message {
                        Text(message).font(.footnote.weight(.medium)).foregroundStyle(theme.error)
                            .accessibilityIdentifier("nickname.message")
                    }
                    Button(action: save) {
                        Text("저장").frame(maxWidth: .infinity).brassButton()
                    }
                    .buttonStyle(.plain)
                    .disabled(busy || text.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("nickname.save")
                }
                .paperCard(ConcentricCards.button(inset: 20))
                .padding(16)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .navigationTitle("닉네임 정하기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }.accessibilityIdentifier("nickname.close")
                }
            }
        }
        .environment(\.theme, theme)
        .tint(theme.brass)
        .preferredColorScheme(.dark)
        .presentationDetents([.medium])
        .onAppear { text = account.currentNickname }
    }

    private func save() {
        let nickname = text.trimmingCharacters(in: .whitespaces)
        guard !nickname.isEmpty, !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await account.setNickname(nickname)
                dismiss()
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
