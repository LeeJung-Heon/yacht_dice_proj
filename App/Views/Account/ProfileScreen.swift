import SwiftUI

/// 내 프로필. 닉네임#번호, 닉네임 바꾸기, 로그아웃.
struct ProfileScreen: View {
    let container: AppContainer
    private let theme = Theme.felt
    @Environment(\.dismiss) private var dismiss
    @State private var renaming = false

    private var account: AccountSession { container.account }

    var body: some View {
        ZStack {
            FeltBackground()
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 10) {
                        Image(systemName: "person.crop.circle.fill").font(.system(size: 72, weight: .bold)).foregroundStyle(theme.brass)
                            .accessibilityHidden(true)
                        if let name = account.displayName {
                            Text(name).font(.system(.title2, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
                                .lineLimit(1).minimumScaleFactor(0.6)
                                .accessibilityIdentifier("profile.name")
                        }
                        Button { renaming = true } label: {
                            Label("닉네임 바꾸기", systemImage: "pencil").brassButton(prominent: false, compact: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("profile.rename")
                    }
                    .frame(maxWidth: .infinity)
                    .paperCard(padding: 20)

                    Button {
                        Task { await account.signOut(); dismiss() }
                    } label: {
                        Label("로그아웃", systemImage: "rectangle.portrait.and.arrow.right").frame(maxWidth: .infinity)
                            .brassButton(prominent: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("profile.signOut")
                }
                .padding(16)
            }
        }
        .environment(\.theme, theme)
        .tint(theme.brass)
        .preferredColorScheme(.dark)
        .navigationTitle("프로필")
        .toolbarBackground(.hidden, for: .navigationBar)
        .sheet(isPresented: $renaming) { NicknameSheet(account: account) }
    }
}
