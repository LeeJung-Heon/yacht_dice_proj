import SwiftUI

/// 계정 아바타. 사진이 없으면 `avatar_style` 0–7의 기본 아바타(게임 강조색 넷 × 주사위 눈·별)를 그린다.
struct AvatarView: View {
    let style: Int
    let photo: UIImage?
    let size: CGFloat

    private static let accents: [GameID] = [.yacht, .omok, .cuppong, .alkkagi]

    var body: some View {
        ZStack {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill()
            } else {
                let index = ((style % 8) + 8) % 8
                let accent = GameAccent.of(Self.accents[index % 4])
                Circle().fill(accent.fill.color)
                Image(systemName: index < 4 ? "die.face.5.fill" : "star.fill")
                    .resizable().scaledToFit().padding(size * 0.24)
                    .foregroundStyle(accent.ink.color)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.black.opacity(0.25), lineWidth: max(1, size / 24)))
        .accessibilityHidden(true)
    }
}

/// 온라인 판 명패의 아바타. 원격 좌석은 그 사람의 uid, 내 좌석은 내 uid로 프로필을 읽는다.
struct SeatAvatar: View {
    let participant: Participant
    let online: Bool
    var size: CGFloat = 20
    @Environment(ProfileStore.self) private var store: ProfileStore?

    nonisolated static func uid(for participant: Participant, online: Bool, myUid: UUID?) -> UUID? {
        guard online else { return nil }
        switch participant {
        case .remote(let playerID, _): return UUID(uuidString: playerID)
        case .human: return myUid
        case .bot: return nil
        }
    }

    var body: some View {
        if let store, let uid = Self.uid(for: participant, online: online, myUid: store.myUid()) {
            let profile = store.profile(for: uid)
            AvatarView(style: profile?.avatarStyle ?? Int(uid.uuid.0 % 8), photo: profile?.photo, size: size)
                .task(id: uid) { await store.load([uid]) }
        }
    }
}
