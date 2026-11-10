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
    @FocusState private var passwordFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("🔒 \(title)").font(.system(.headline, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
                .accessibilityLabel("\(title), 비밀번호 방").accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("password.heading")
            SecureField("비밀번호", text: $password)
                .focused($passwordFocused)
                .keyboardType(.numberPad).textFieldStyle(.plain).font(.title3.weight(.semibold)).foregroundStyle(theme.ink)
                .padding(10).background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: 10))
                .onChange(of: password) { _, v in password = String(v.filter(\.isNumber).prefix(8)) }
                .accessibilityIdentifier("password.field")
                .accessibilityLabel("비밀번호").accessibilityHint("숫자 4자리에서 8자리를 입력한다")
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
                    .accessibilityHint("비밀번호를 확인하고 대기실로 들어간다")
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("완료") { passwordFocused = false }
                    .accessibilityIdentifier("password.done")
                    .accessibilityLabel("비밀번호 입력 완료")
            }
        }
    }
}
