import AuthenticationServices
import SwiftUI

/// 온라인·프로필 앞에서 여는 로그인 시트. Apple 로그인 단추 하나와 짧은 설명이다.
struct LoginSheet: View {
    let account: AccountSession
    private let theme = Theme.felt
    @Environment(\.dismiss) private var dismiss
    @State private var nonce = AppleNonce.make()
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackground()
                VStack(spacing: 18) {
                    Image(systemName: "person.crop.circle.fill").font(.system(size: 56, weight: .bold)).foregroundStyle(theme.brass)
                        .accessibilityHidden(true)
                    Text("온라인 대전과 프로필은 로그인해야 쓸 수 있다")
                        .font(.body.weight(.medium)).foregroundStyle(theme.ink).multilineTextAlignment(.center)
                    SignInWithAppleButton(.signIn) { request in
                        request.requestedScopes = [.fullName]
                        request.nonce = nonce.hashed
                    } onCompletion: { result in
                        handle(result)
                    }
                    .signInWithAppleButtonStyle(.white)
                    .frame(height: 50)
                    .disabled(busy)
                    .accessibilityIdentifier("login.apple")
                    if busy { ProgressView().tint(theme.ivory) }
                    if let message {
                        Text(message).font(.footnote.weight(.medium)).foregroundStyle(theme.error)
                            .accessibilityIdentifier("login.message")
                    }
                }
                .paperCard(ConcentricCards.apple)
                .padding(16)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .navigationTitle("로그인")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }.accessibilityIdentifier("login.close")
                }
            }
        }
        .environment(\.theme, theme)
        .tint(theme.brass)
        .preferredColorScheme(.dark)
        .presentationDetents([.medium])
    }

    private func handle(_ result: Result<ASAuthorization, any Error>) {
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code != .canceled { message = "로그인하지 못했다: \(error.localizedDescription)" }
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else { return }
            busy = true
            Task {
                defer { busy = false }
                do {
                    try await account.complete(credential, rawNonce: nonce.raw)
                    dismiss()
                } catch {
                    message = error.localizedDescription
                    nonce = AppleNonce.make()
                }
            }
        }
    }
}
