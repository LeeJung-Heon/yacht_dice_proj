import SwiftUI

/// 비밀번호 방에 들어가기 전의 입력 팝업.
struct PasswordPrompt: View {
    let title: String
    let onCancel: () -> Void
    let onSubmit: (String) async -> String?
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var password = ""
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("🔒 \(title)").font(.system(.headline, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
            SecureField("비밀번호", text: $password)
                .keyboardType(.numberPad).textFieldStyle(.plain).font(.title3.weight(.semibold)).foregroundStyle(theme.ink)
                .padding(10).background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: 10))
                .onChange(of: password) { _, v in password = String(v.filter(\.isNumber).prefix(8)) }
                .accessibilityIdentifier("password.field")
            if let message { Text(message).font(.footnote.weight(.semibold)).foregroundStyle(theme.error) }
            // 큰 글자에서는 두 단추를 위아래로 쌓아 글자가 잘리지 않게 한다.
            (dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))) {
                Button(action: onCancel) { Text("취소").frame(maxWidth: .infinity).brassButton(prominent: false) }
                    .buttonStyle(.plain).accessibilityIdentifier("password.cancel")
                Button {
                    busy = true
                    Task { message = await onSubmit(password); busy = false }
                } label: { Text("들어가기").frame(maxWidth: .infinity).brassButton(prominent: true) }
                    .buttonStyle(.plain).disabled(busy || password.count < 4).accessibilityIdentifier("password.submit")
            }
        }
    }
}
