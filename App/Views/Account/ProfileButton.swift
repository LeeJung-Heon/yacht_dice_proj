import SwiftUI

/// 허브 제목 줄 오른쪽의 프로필 단추. 로그인 전에는 "로그인", 뒤에는 `닉네임#번호`다.
struct ProfileButton: View {
    let account: AccountSession
    var onSignIn: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Group {
            if account.isSignedIn {
                NavigationLink(value: ProfileRoute()) { label }
            } else {
                Button(action: onSignIn) { label }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(account.displayName ?? (account.isSignedIn ? "닉네임 정하기" : "로그인"))
        .accessibilityIdentifier("hub.profile")
    }

    private var label: some View {
        HStack(spacing: 6) {
            Image(systemName: "person.crop.circle.fill").font(.title3.weight(.bold)).foregroundStyle(theme.brass)
                .accessibilityHidden(true)
            if let name = account.displayName {
                AccountNameText(name: name, tagIdentifier: "hub.profile.tag")
            } else {
                Text(account.isSignedIn ? "닉네임 정하기" : "로그인")
            }
        }
        .font(.subheadline.weight(.heavy))
        .foregroundStyle(theme.ink)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(theme.paper, in: Capsule())
    }
}

/// 허브가 미는 프로필 화면. 값 하나뿐이라 빈 구조체다.
struct ProfileRoute: Hashable {}
