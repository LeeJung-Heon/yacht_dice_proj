import SwiftUI

/// 방 만들기 팝업. 제목·판돈·인원 수·비밀번호를 같은 색 칸에 두고, 비밀번호를 켜면 그 칸만 짙어진다.
struct CreateRoomSheet: View {
    let game: GameID
    let available: Int?
    let defaultTitle: String
    let onCancel: () -> Void
    let onCreate: (_ title: String, _ stake: Int, _ password: String?) async -> String?
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var title = ""
    @State private var stake = 100_000
    @State private var locked = false
    @State private var password = ""
    @State private var busy = false
    @State private var message: String?

    private var passwordValid: Bool { !locked || password.range(of: "^[0-9]{4,8}$", options: .regularExpression) != nil }
    private var titleValid: Bool { (1...20).contains(title.trimmingCharacters(in: .whitespaces).count) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("방 만들기").font(.system(.title3, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
            field("방 제목") {
                TextField("방 제목", text: $title)
                    .textFieldStyle(.plain).font(.body.weight(.semibold)).foregroundStyle(theme.ink)
                    .padding(10).background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: 10))
                    .submitLabel(.done)
                    .onChange(of: title) { _, v in if v.count > 20 { title = String(v.prefix(20)) } }
                    .accessibilityIdentifier("create.title")
            }
            field("판돈") {
                StakePicker(available: available, selection: $stake, idPrefix: "create.stake")
            }
            field("인원 수") {
                // 18a는 모든 게임이 2인이다.
                Text("2명").font(.subheadline.weight(.heavy)).foregroundStyle(theme.brassInk)
                    .frame(maxWidth: .infinity, minHeight: 40).background(theme.brass, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityAddTraits([.isButton, .isSelected]).accessibilityIdentifier("create.capacity.2")
            }
            field("비밀번호", deep: locked) {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("비밀번호 걸기", isOn: $locked).font(.subheadline.weight(.semibold)).foregroundStyle(theme.ink)
                        .tint(theme.brass).accessibilityIdentifier("create.password.toggle")
                    if locked {
                        SecureField("숫자 4–8자리", text: $password)
                            .keyboardType(.numberPad).textFieldStyle(.plain).font(.body.weight(.semibold)).foregroundStyle(theme.ink)
                            .padding(10).background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: 10))
                            .onChange(of: password) { _, v in password = String(v.filter(\.isNumber).prefix(8)) }
                            .accessibilityIdentifier("create.password")
                    }
                }
            }
            if let message { Text(message).font(.footnote.weight(.semibold)).foregroundStyle(theme.error) }
            // 큰 글자에서는 두 단추를 위아래로 쌓아 글자가 잘리지 않게 한다.
            (dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))) {
                Button(action: onCancel) { Text("취소").frame(maxWidth: .infinity).brassButton(prominent: false) }
                    .buttonStyle(.plain).accessibilityIdentifier("create.cancel")
                Button {
                    busy = true
                    Task {
                        message = await onCreate(title.trimmingCharacters(in: .whitespaces), stake, locked ? password : nil)
                        busy = false
                    }
                } label: { Text("방 만들기").frame(maxWidth: .infinity).brassButton(prominent: true) }
                    .buttonStyle(.plain)
                    .disabled(busy || !titleValid || !passwordValid || (available.map { stake > $0 } ?? true))
                    .accessibilityIdentifier("create.submit")
            }
        }
        .onAppear {
            title = defaultTitle
            if let available, let fallback = StakePicker.defaultStake(available: available) { stake = fallback }
        }
    }

    private func field(_ label: String, deep: Bool = false, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.caption.weight(.heavy)).foregroundStyle(deep ? theme.ivory : theme.inkSecondary)
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(deep ? LobbyPalette.fieldDeep : LobbyPalette.field, in: RoundedRectangle(cornerRadius: 12))
        .animation(.easeOut(duration: 0.2), value: deep)
    }
}
