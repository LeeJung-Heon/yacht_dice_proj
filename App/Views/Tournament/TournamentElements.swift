import SwiftUI

/// 모서리를 차지하는 선수 칸은 바깥 카드에서 12pt 안쪽, 반지름 18이다.
enum TournamentStyle {
    static let card = ConcentricCard(innerRadius: 18, inset: 12)
    static var slotRadius: CGFloat { Concentric.inner(outer: card.outerRadius, inset: card.inset) }
    static func groupColor(_ index: Int) -> Color { index == 0 ? LobbyPalette.count : LobbyPalette.lockedFill }
}

struct TournamentPlayerLabel: View {
    let player: TournamentPlayer
    var tint: Color = LobbyPalette.well
    var isWinner = false
    @ScaledMetric(relativeTo: .subheadline) private var nameSize: CGFloat = 16
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 7) {
            AvatarView(style: player.avatarStyle, photo: nil, size: 26)
            VStack(alignment: .leading, spacing: 4) {
                Text(player.name.replacingOccurrences(of: "#", with: "\n#").replacingOccurrences(of: " (", with: "\n("))
                    // 대진 도식은 한 화면에서 비교한다. 이름을 두 줄로 나눠 AX5에서도 생략하지 않는다.
                    .font(.system(size: min(nameSize, 26), weight: .heavy, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                if isWinner {
                    Label("이김", systemImage: "checkmark.circle.fill")
                        .font(.system(size: min(nameSize, 20), weight: .bold, design: .rounded))
                        .foregroundStyle(theme.brass)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(theme.ink)
        .padding(.horizontal, 9).padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
        .background(isWinner ? LobbyPalette.fieldDeep : tint, in: RoundedRectangle(cornerRadius: TournamentStyle.slotRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(player.name)
    }
}

struct TournamentSlotAnchors: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] { [:] }
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct TournamentReduceMotionKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var tournamentReduceMotionOverride: Bool {
        get { self[TournamentReduceMotionKey.self] }
        set { self[TournamentReduceMotionKey.self] = newValue }
    }
}
