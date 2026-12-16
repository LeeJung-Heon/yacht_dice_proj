import SwiftUI

/// 아래쪽에 남겨 둔 한 줄 안에서 인원과 이름 길이에 따라 명패를 나눈다.
struct AppleRivalBar: View {
    let rivals: [AppleRival]
    let uids: [UUID?]
    let reactions: TableReactions
    let connecting: Bool
    let compact: Bool

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var safetySeat: Int?
    private var large: Bool { typeSize.isAccessibilitySize }
    private var duel: Bool { rivals.count == 1 }
    private var longNames: [AppleRival] { rivals.filter { $0.name.count > 5 } }
    private var split: Bool { rivals.count == 3 && longNames.count > 1 }

    var body: some View {
        GeometryReader { proxy in
            let available = proxy.size.width - 44 - 8 * CGFloat(rivals.count)
            HStack(spacing: 8) {
                ForEach(rivals) { rival in
                    let uid = uids.indices.contains(rival.seat) ? uids[rival.seat] : nil
                    let badge = reactions.board.badge(for: rival.seat)?.emoji
                    Button { safetySeat = rival.seat } label: {
                        nameplate(rival, uid: uid, badge: badge, width: width(for: rival, in: available))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label(rival, badge: badge))
                    .accessibilityIdentifier("apple.rival.\(rival.seat)")
                    .safetyMenu(uid: uid, isPresented: Binding(get: { safetySeat == rival.seat },
                                                              set: { if !$0 { safetySeat = nil } }))
                }
                ReactionButton(canSend: reactions.board.canSend && !connecting, hitSize: 44) { _ = reactions.send($0) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// 네 명 중 이름이 긴 상대가 한 명이면 그 칸에 절반을 준다. 여럿이면 세 칸을 같은 폭으로 쓴다.
    private func width(for rival: AppleRival, in available: CGFloat) -> CGFloat? {
        if duel { return nil }
        if rivals.count == 3, longNames.count == 1 {
            return available * (rival.name.count > 5 ? 0.5 : 0.25)
        }
        return available / CGFloat(rivals.count)
    }

    private func nameplate(_ rival: AppleRival, uid: UUID?, badge: String?, width: CGFloat?) -> some View {
        let height: CGFloat = split ? (large ? 59 : 47) : (large ? 56 : compact ? 44 : 48)
        // 긴 이름 옆의 좁은 칸에도 반응과 세 자리 점수가 함께 들어가야 한다.
        let narrowBadge = badge != nil && (width ?? .infinity) < 90
        let avatarSize: CGFloat = duel ? 28 : narrowBadge ? 16 : split ? 18 : 22
        let avatar = AppleSeatAvatar(seat: rival.seat, name: rival.name, uid: uid, size: avatarSize)
            .overlay {
                if !rival.left && !rival.present { AppleStyle.disconnected }
            }
        let score = Text(rival.left ? "나감" : "\(rival.score)")
            .font(.system(size: scoreSize(left: rival.left, narrow: narrowBadge), weight: .heavy, design: .rounded))
            .monospacedDigit()
        return Group {
            if duel {
                HStack(spacing: large ? 7 : 10) {
                    avatar
                    nickname(rival.name)
                    score.layoutPriority(1)
                }
                .padding(.leading, 12).padding(.trailing, 24)
            } else {
                VStack(spacing: split ? -1 : 0) {
                    // 배지가 명패 안쪽으로 22pt 들어온다. 보통 칸은 점수 줄을 왼쪽으로 7pt 옮긴다.
                    HStack(spacing: narrowBadge ? 2 : split || large ? 3 : 5) {
                        avatar
                        score
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.leading, badge == nil ? 4 : narrowBadge ? 3 : 8)
                    .padding(.trailing, badge == nil ? 4 : 22)
                    nickname(rival.name).padding(.horizontal, split ? 6 : 8)
                }
            }
        }
        .frame(width: width, height: height)
        .background((rival.left ? AppleStyle.secondary : AppleStyle.panel).color,
                    in: RoundedRectangle(cornerRadius: split ? 18 : duel ? height / 2 : 21))
        .contentShape(Rectangle())
        .reactionBadge(badge, seat: rival.seat, lift: compact ? 6 : 10)
    }

    private func scoreSize(left: Bool, narrow: Bool) -> CGFloat {
        if left { return large ? 21 : 16 }
        if duel { return large ? 32 : 24 }
        if split || narrow { return large ? 22 : 18 }
        return large ? 27 : 21
    }

    private func nickname(_ name: String) -> some View {
        let size: CGFloat = split ? (large ? 15 : 12) : duel ? (large ? 21 : 16) : (large ? 18 : 13)
        return VStack(spacing: -1) {
            if split && name.count > 5 {
                Text(String(name.prefix(5)))
                Text(String(name.dropFirst(5)))
            } else {
                Text(name)
            }
        }
        .font(.system(size: size, weight: .heavy, design: .rounded))
        .foregroundStyle(AppleStyle.number.color)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }

    private func label(_ rival: AppleRival, badge: String?) -> String {
        var parts = [rival.name, rival.left ? "나감" : "\(rival.score)점"]
        if !rival.left, !rival.present { parts.append("연결 끊김") }
        if let badge { parts.append("반응 \(badge)") }
        parts.append("신고·차단")
        return parts.joined(separator: ", ")
    }
}

/// 계정 정보가 없는 가짜 판에서도 자리마다 기본 아바타를 보인다.
struct AppleSeatAvatar: View {
    let seat: Int
    let name: String
    let uid: UUID?
    let size: CGFloat

    var body: some View {
        if let uid {
            SeatAvatar(participant: .remote(playerID: uid.uuidString, name: name), online: true, size: size)
        } else {
            AvatarView(style: seat, photo: nil, size: size)
        }
    }
}
