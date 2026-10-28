import PhotosUI
import SwiftUI

/// 내 프로필. 닉네임#번호, 닉네임 바꾸기, 로그아웃.
struct ProfileScreen: View {
    let container: AppContainer
    private let theme = Theme.felt
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var renaming = false
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var photoMessage: String?
    @State private var confirmingDelete = false
    @State private var deleting = false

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
                            Label("닉네임 바꾸기", systemImage: "pencil")
                                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil)
                                .brassButton(prominent: false, compact: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("profile.rename")
                    }
                    .frame(maxWidth: .infinity)
                    // 큰 글자에서는 닉네임 바꾸기 단추가 카드 너비를 채워 아래 두 모서리를 차지하므로 그때만 단추와 동심인 반지름을 쓴다.
                    // 보통 글자에서는 단추가 가운데에 떠 있어 기존 반지름 20을 둔다.
                    .paperCard(padding: 20, cornerRadius: typeSize.isAccessibilitySize ? ConcentricCards.button(inset: 20).outerRadius : 20)

                    if !profiles.blocked.isEmpty { blockedCard }

                    NavigationLink(value: WalletRoute.wallet) {
                        Label("지갑 내역", systemImage: "wonsign.circle").frame(maxWidth: .infinity).brassButton(prominent: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("profile.wallet")

                    if profiles.isAdmin {
                        NavigationLink(value: AdminRoute()) {
                            Label("신고 관리", systemImage: "shield.lefthalf.filled").frame(maxWidth: .infinity).brassButton(prominent: false)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("profile.admin")
                    }

                    Button {
                        Task { await account.signOut(); dismiss() }
                    } label: {
                        Label("로그아웃", systemImage: "rectangle.portrait.and.arrow.right").frame(maxWidth: .infinity)
                            .brassButton(prominent: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("profile.signOut")

                    Button(role: .destructive) { confirmingDelete = true } label: {
                        Text("계정 삭제").font(.footnote.weight(.heavy)).foregroundStyle(theme.error).frame(maxWidth: .infinity).padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("profile.delete")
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
        .task {
            if let me { await profiles.load([me]) }
            await profiles.refreshSafety()
            await profiles.load(Array(profiles.blocked))
            await profiles.refreshAdmin()
        }
        .alert("계정 삭제", isPresented: $confirmingDelete) {
            Button("계속", role: .destructive) { deleting = true }.accessibilityIdentifier("delete.continue")
            Button("취소", role: .cancel) {}
        } message: {
            Text("계정을 지우면 프로필과 사진이 사라지고 되돌릴 수 없다. 끝난 경기는 상대의 기록에 남는다.")
        }
        .sheet(isPresented: $deleting) { DeleteAccountFlow(account: account) { dismiss() } }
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

    private var blockedCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("차단한 사람").font(.headline.weight(.heavy)).foregroundStyle(theme.ink)
            ForEach(Array(profiles.blocked.sorted { $0.uuidString < $1.uuidString }.enumerated()), id: \.element) { index, uid in
                HStack {
                    Text(profiles.profile(for: uid)?.displayName ?? "알 수 없는 사용자").font(.body.weight(.medium)).foregroundStyle(theme.ink)
                    Spacer()
                    Button("풀기") { Task { try? await profiles.setBlocked(uid, false) } }
                        .font(.caption.weight(.heavy))
                        .accessibilityIdentifier("profile.unblock.\(index)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperCard(padding: 16)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile.blocked")
    }

    private func upload(_ image: UIImage?) async {
        do { try await profiles.setPhoto(image); photoMessage = nil }
        catch { photoMessage = error.localizedDescription }
    }
}
