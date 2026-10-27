import PhotosUI
import SwiftUI

/// 내 프로필. 닉네임#번호, 닉네임 바꾸기, 로그아웃.
struct ProfileScreen: View {
    let container: AppContainer
    private let theme = Theme.felt
    @Environment(\.dismiss) private var dismiss
    @State private var renaming = false
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var photoMessage: String?

    private var account: AccountSession { container.account }
    private var profiles: ProfileStore { container.profiles }
    private var me: UUID? { profiles.myUid() }
    private var held: Bool { me.flatMap { profiles.rows[$0]?.moderationHold } ?? false }

    var body: some View {
        ZStack {
            FeltBackground()
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 10) {
                        let mine = me.flatMap { profiles.profile(for: $0) }
                        AvatarView(style: mine?.avatarStyle ?? 0, photo: mine?.photo, size: 88)
                        HStack(spacing: 10) {
                            // 고르기 단추의 라벨 클로저는 주 액터 밖이라 꾸밈은 바깥에서 준다.
                            PhotosPicker(selection: $pickedPhoto, matching: .images) {
                                Label("사진 바꾸기", systemImage: "photo")
                            }
                            .buttonStyle(.plain)
                            .brassButton(prominent: false, compact: true)
                            .accessibilityIdentifier("profile.photo")
                            if mine?.photo != nil {
                                Button { Task { await upload(nil) } } label: {
                                    Label("지우기", systemImage: "trash").brassButton(prominent: false, compact: true)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("profile.photo.remove")
                            }
                        }
                        .disabled(held)
                        if held || photoMessage != nil {
                            Text(held ? "확인 중이라 지금은 바꿀 수 없다" : photoMessage ?? "")
                                .font(.footnote.weight(.medium)).foregroundStyle(theme.inkSecondary)
                                .accessibilityIdentifier("profile.photo.message")
                        }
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
        .task { if let me { await profiles.load([me]) } }
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task {
                pickedPhoto = nil
                guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
                    photoMessage = "사진을 읽지 못했다"; return
                }
                await upload(image)
            }
        }
    }

    private func upload(_ image: UIImage?) async {
        do { try await profiles.setPhoto(image); photoMessage = nil }
        catch { photoMessage = error.localizedDescription }
    }
}
