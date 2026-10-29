import SwiftUI

/// 온라인 판과 대기실의 상대에게 같은 신고·차단 동작을 제공한다. 내 좌석과 컴퓨터에는 붙지 않는다.
struct SafetyMenu: ViewModifier {
    let target: UUID?
    var includeCupPhotos = false
    var isPresented: Binding<Bool> = .constant(false)
    @Environment(ProfileStore.self) private var store: ProfileStore?
    @State private var confirmingBlock = false
    @State private var done: String?

    func body(content: Content) -> some View {
        if let target, let store, target != store.myUid() {
            content
                .contextMenu { actions(target: target, store: store) }
                .confirmationDialog("신고·차단", isPresented: isPresented, titleVisibility: .visible) {
                    actions(target: target, store: store)
                }
                .confirmationDialog("이 사람을 차단할까?", isPresented: $confirmingBlock, titleVisibility: .visible) {
                    Button("차단", role: .destructive) { act { try await store.setBlocked(target, true); done = "차단했다" } }
                        .accessibilityIdentifier("block.confirm")
                    Button("취소", role: .cancel) {}
                } message: {
                    Text("차단하면 이 사람의 사진이 보이지 않고 서로의 방에 들어갈 수 없다. 프로필에서 풀 수 있다.")
                }
                .alert(done ?? "", isPresented: Binding(get: { done != nil }, set: { if !$0 { done = nil } })) {
                    Button("확인", role: .cancel) {}
                } message: {
                    Text(done == "신고했다" ? "확인한 뒤 처리한다." : "프로필의 차단 목록에서 풀 수 있다.")
                }
        } else {
            content
        }
    }

    @ViewBuilder
    private func actions(target: UUID, store: ProfileStore) -> some View {
        Button { act { try await store.report(target, kind: "photo"); done = "신고했다" } } label: { Label("사진 신고", systemImage: "photo") }
            .accessibilityIdentifier("report.photo")
        Button { act { try await store.report(target, kind: "nickname"); done = "신고했다" } } label: { Label("닉네임 신고", systemImage: "textformat") }
            .accessibilityIdentifier("report.nickname")
        if includeCupPhotos {
            Button { act { try await store.report(target, kind: "cuppong"); done = "신고했다" } } label: { Label("컵 사진 신고", systemImage: "cup.and.saucer") }
                .accessibilityIdentifier("report.cuppong")
        }
        Button { act { try await store.report(target, kind: "other"); done = "신고했다" } } label: { Label("기타 신고", systemImage: "exclamationmark.bubble") }
            .accessibilityIdentifier("report.other")
        Button(role: .destructive) { confirmingBlock = true } label: { Label("차단", systemImage: "hand.raised") }
            .accessibilityIdentifier("block.ask")
    }

    private func act(_ work: @escaping @MainActor () async throws -> Void) {
        Task { do { try await work() } catch { done = error.localizedDescription } }
    }
}

extension View {
    func safetyMenu(_ participant: Participant, online: Bool, includeCupPhotos: Bool = false) -> some View {
        let target: UUID? = if case .remote = participant { SeatAvatar.uid(for: participant, online: online, myUid: nil) } else { nil }
        return modifier(SafetyMenu(target: target, includeCupPhotos: includeCupPhotos))
    }

    func safetyMenu(uid: UUID?, isPresented: Binding<Bool>) -> some View {
        modifier(SafetyMenu(target: uid, isPresented: isPresented))
    }
}
