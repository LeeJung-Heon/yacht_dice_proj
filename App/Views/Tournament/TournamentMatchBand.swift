import SwiftUI

struct TournamentMatchContext: Equatable {
    enum Stage: Equatable { case semifinalA, semifinalB, final }
    var stage: Stage
    var pot: Int
    var spectating: Bool
}

/// 대진표의 세 색을 그대로 잇는 판 머리띠다.
struct TournamentMatchBand: View {
    let stage: TournamentMatchContext.Stage
    let pot: Int
    @ScaledMetric(relativeTo: .caption) private var textSize: CGFloat = 13
    @Environment(\.theme) private var theme

    private var title: String {
        switch stage {
        case .semifinalA: "준결승 A · 🪙 \(Won.text(pot))"
        case .semifinalB: "준결승 B · 🪙 \(Won.text(pot))"
        case .final: "결승 · 🪙 \(Won.text(pot))"
        }
    }
    private var color: Color {
        switch stage {
        case .semifinalA: TournamentStyle.groupColor(0).opacity(0.65)
        case .semifinalB: TournamentStyle.groupColor(1).opacity(0.65)
        case .final: LobbyPalette.fieldDeep
        }
    }
    var body: some View {
        Text(title)
            .font(.system(size: min(textSize, 24), weight: .heavy, design: .rounded))
            .foregroundStyle(stage == .final ? theme.brass : theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(color, in: RoundedRectangle(cornerRadius: 14))
            .accessibilityIdentifier("tournament.band")
            .accessibilityLabel(title.replacingOccurrences(of: " · 🪙 ", with: ", 상금 "))
    }
}

/// 관전 전송을 붙일 자리는 화면 밖에 둔다. 수신은 badges, 송신은 onSend로 연결한다.
@MainActor @Observable
final class TournamentSpectators {
    let players: [TournamentPlayer]
    let localID: Int
    var badges: [Int: String] = [:]
    var availability: () -> (canSend: Bool, secondsRemaining: Int) = { (true, 0) }
    var onSend: (String) -> Bool = { _ in true }

    init(players: [TournamentPlayer], localID: Int) {
        self.players = players; self.localID = localID
    }

    func send(_ emoji: String) {
        guard ReactionBoard.isSingleEmoji(emoji), availability().canSend, onSend(emoji) else { return }
        badges[localID] = emoji
    }
}

private struct TournamentSpectatorsKey: EnvironmentKey {
    static let defaultValue: TournamentSpectators? = nil
}

extension EnvironmentValues {
    var tournamentSpectators: TournamentSpectators? {
        get { self[TournamentSpectatorsKey.self] }
        set { self[TournamentSpectatorsKey.self] = newValue }
    }
}

/// 판의 입력·재생과 독립된 머리 부분. 관전자는 작은 프로필 배지만 쓴다.
struct TournamentMatchHeader: View {
    let context: TournamentMatchContext
    var onReact: (String) -> Void
    @Environment(\.tournamentSpectators) private var spectators
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.tournamentReduceMotionOverride) private var previewReduceMotion
    @ScaledMetric(relativeTo: .caption2) private var viewerSize: CGFloat = 11

    var body: some View {
        VStack(spacing: 6) {
            TournamentMatchBand(stage: context.stage, pot: context.pot)
            if context.spectating {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    let availability = spectators?.availability() ?? (canSend: true, secondsRemaining: 0)
                    SpectatorBanner(canSend: availability.canSend, secondsRemaining: availability.secondsRemaining) { emoji in
                        if let spectators { spectators.send(emoji) }
                        else { onReact(emoji) }
                    }
                }
            }
            if context.stage == .final, let spectators {
                HStack(spacing: 16) {
                    ForEach(spectators.players) { player in
                        HStack(spacing: 5) {
                            AvatarView(style: player.avatarStyle, photo: nil, size: 22)
                            Text(player.name)
                                .font(.system(size: min(viewerSize, 18), weight: .bold, design: .rounded))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.trailing, 28)
                        .reactionBadge(spectators.badges[player.id], seat: player.id)
                    }
                    Spacer(minLength: 0)
                }
                .transaction { if systemReduceMotion || previewReduceMotion { $0.disablesAnimations = true } }
                .foregroundStyle(Theme.felt.inkSecondary)
                .padding(.horizontal, 8).padding(.top, 5)
            }
        }
        .padding(.horizontal, 12).padding(.top, 4)
        .environment(\.theme, Theme.felt)
    }
}

/// 대진·관전자 띠가 더해진 판에서도 판과 명패를 함께 읽도록 글자는 AX1까지 키운다.
/// 일반 판은 전달받은 Dynamic Type을 그대로 쓴다.
private struct TournamentMatchTypeSize: ViewModifier {
    let context: TournamentMatchContext?
    @Environment(\.dynamicTypeSize) private var size
    func body(content: Content) -> some View {
        content.dynamicTypeSize(context == nil ? size : min(size, .accessibility1))
    }
}

extension View {
    func tournamentMatchTypeSize(_ context: TournamentMatchContext?) -> some View {
        modifier(TournamentMatchTypeSize(context: context))
    }
}
