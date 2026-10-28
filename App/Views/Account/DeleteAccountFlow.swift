import AuthenticationServices
import SwiftUI

/// 계정 삭제의 마지막 확인. Apple 로그인을 한 번 더 받아 그 인증 코드로 서버가 Apple 토큰을 철회한다.
struct DeleteAccountFlow: View {
    let account: AccountSession
    var onDeleted: () -> Void
    private let theme = Theme.felt
    @Environment(\.dismiss) private var dismiss
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackground()
                VStack(spacing: 16) {
                    Text("Apple로 한 번 더 확인하면 계정을 지운다")
                        .font(.body.weight(.medium)).foregroundStyle(theme.ink).multilineTextAlignment(.center)
                    SignInWithAppleButton(.continue) { request in
                        request.requestedScopes = []
                    } onCompletion: { result in
                        guard case .success(let authorization) = result,
                              let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                              let data = credential.authorizationCode, let code = String(data: data, encoding: .utf8) else {
                            if case .failure(let error) = result, (error as? ASAuthorizationError)?.code != .canceled {
                                message = error.localizedDescription
                            }
                            return
                        }
                        delete(code)
                    }
                    .signInWithAppleButtonStyle(.white)
                    .frame(height: 50)
                    .disabled(busy)
                    .accessibilityIdentifier("delete.reauth")
                    if account.isFixture {
                        Button("시험 확인") { delete("fixture") }.accessibilityIdentifier("delete.fakeConfirm")
                    }
                    if busy { ProgressView().tint(theme.ivory) }
                    if let message {
                        Text(message).font(.footnote.weight(.medium)).foregroundStyle(theme.error)
                            .accessibilityIdentifier("delete.message")
                    }
                }
                .paperCard(ConcentricCards.apple)
                .padding(16)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .navigationTitle("계정 삭제")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() }.accessibilityIdentifier("delete.cancel") }
            }
        }
        .environment(\.theme, theme)
        .tint(theme.brass)
        .preferredColorScheme(.dark)
        .presentationDetents([.medium])
    }

    private func delete(_ code: String) {
        busy = true
        Task {
            defer { busy = false }
            do {
                try await account.deleteAccount(authorizationCode: code)
                dismiss()
                onDeleted()
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
