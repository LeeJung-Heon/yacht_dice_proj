import SwiftUI

/// 온라인 판의 상대 명패를 길게 누르면 나오는 신고·차단 메뉴. 내 좌석과 컴퓨터에는 붙지 않는다.
struct SafetyMenu: ViewModifier {
    let participant: Participant
    let online: Bool
    var includeCupPhotos = false
    @Environment(ProfileStore.self) private var store: ProfileStore?
    @State private var confirmingBlock = false
    @State private var done: String?

    private var target: UUID? {
        guard case .remote = participant else { return nil }
        return SeatAvatar.uid(for: participant, online: online, myUid: nil)
    }

    func body(content: Content) -> some View {
        if let target, let store {
            content
                .contextMenu {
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

    private func act(_ work: @escaping @MainActor () async throws -> Void) {
        Task { do { try await work() } catch { done = error.localizedDescription } }
    }
}

extension View {
    func safetyMenu(_ participant: Participant, online: Bool, includeCupPhotos: Bool = false) -> some View {
        modifier(SafetyMenu(participant: participant, online: online, includeCupPhotos: includeCupPhotos))
    }
}
