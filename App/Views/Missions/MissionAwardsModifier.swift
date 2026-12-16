import SwiftUI

/// 앱 전체에 미션 환경과 알림을 한 번만 연결한다.
struct MissionAwardsModifier: ViewModifier {
    let container: AppContainer
    @State private var awards: [MissionAward] = []
    @State private var bannerBottom: CGFloat = 0
    @State private var currentMatch: ObjectIdentifier?
    @State private var matchBeganAt = Date()

    private var store: MissionStore { container.missions }
    private var scope: (id: ObjectIdentifier, game: GameID)? {
        switch container.status {
        case .playing(let match): (ObjectIdentifier(match), .yacht)
        case .playingOmok(let match): (ObjectIdentifier(match), .omok)
        case .playingCupPong(let match): (ObjectIdentifier(match), .cuppong)
        case .playingAlkkagi(let match): (ObjectIdentifier(match), .alkkagi)
        case .playingArchery(let match): (ObjectIdentifier(match), .archery)
        case .playingMatgo(let match): (ObjectIdentifier(match), .matgo)
        case .playingMatgoOnline(let match): (ObjectIdentifier(match), .matgo)
        case .playingSeotda(let match): (ObjectIdentifier(match), .seotda)
        case .playingSeotdaOnline(let match): (ObjectIdentifier(match), .seotda)
        case .playingSnakes(let match): (ObjectIdentifier(match), .snakes)
        case .playingSnakesOnline(let match): (ObjectIdentifier(match), .snakes)
        case .playingApple(let match): (ObjectIdentifier(match), .apple)
        case .playingAppleOnline(let match): (ObjectIdentifier(match), .apple)
        default: nil
        }
    }

    func body(content: Content) -> some View {
        content
            .environment(container)
            .environment(store)
            .environment(\.missionResultAwards, awards)
            .environment(\.missionBannerBottom, store.recent.isEmpty ? 0 : bannerBottom)
            // 위치를 움직이지 않아 동작 줄이기에서도 판 조작을 방해하지 않는다.
            .overlay(alignment: .top) {
                if let award = store.recent.first {
                    MissionAwardBanner(award: award) { store.dismissRecent(award.id) }
                        .dynamicTypeSize(...(scope?.game == .apple ? DynamicTypeSize.accessibility2 : .accessibility5))
                        .padding(.horizontal, 16).padding(.top, 6)
                        // 안전 영역 위부터 카드 아랫면(4pt)까지의 높이를 결과 화면에 알린다.
                        .onGeometryChange(for: CGFloat.self) { $0.size.height + 4 } action: { bannerBottom = $0 }
                        .id(award.id)
                        .task(id: award) {
                            AccessibilityNotification.Announcement("미션 달성, \(award.mission?.title ?? ""), \(Won.text(award.reward))").post()
                            do { try await Task.sleep(for: .seconds(3)) } catch { return }
                            store.dismissRecent(award.id)
                        }
                }
            }
            .onChange(of: scope?.id, initial: true) { _, id in
                currentMatch = id
                matchBeganAt = Date()
                awards = []
                rememberAwards()
            }
            .onChange(of: store.recent, initial: true) { _, _ in rememberAwards() }
            .onChange(of: store.isAvailable) { _, available in if !available { awards = [] } }
    }

    /// 알림을 닫아도 결과 줄은 남긴다. 다른 게임과 앞 판에서 받은 것은 가져오지 않는다.
    private func rememberAwards() {
        guard store.isAvailable, let scope, currentMatch == scope.id else { return }
        for award in store.recent where award.mission?.game == scope.game && award.at >= matchBeganAt {
            if !awards.contains(where: { $0 == award }) { awards.append(award) }
        }
    }
}

private struct MissionAwardBanner: View {
    let award: MissionAward
    let dismiss: () -> Void
    private let theme = Theme.felt

    var body: some View {
        Button(action: dismiss) {
            VStack(alignment: .leading, spacing: 3) {
                Label("미션 달성", systemImage: "checkmark.seal.fill")
                    .font(.caption.weight(.heavy)).foregroundStyle(theme.success)
                Text(award.mission?.title ?? "미션")
                    .font(.subheadline.weight(.heavy)).foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("+🪙 \(Won.text(award.reward))")
                    .font(.caption.weight(.heavy).monospacedDigit()).foregroundStyle(theme.brass)
            }
            .frame(maxWidth: 380, alignment: .leading)
            .paperCard(ConcentricCard(innerRadius: 12, inset: 12), fill: theme.raised)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("미션 달성, \(award.mission?.title ?? ""), \(Won.text(award.reward))")
            .accessibilityIdentifier("mission.award.\(award.id)")
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("미션 달성, \(award.mission?.title ?? ""), \(Won.text(award.reward))")
        .accessibilityHint("누르면 닫는다")
        .accessibilityIdentifier("mission.award")
        .environment(\.theme, theme)
    }
}

private struct MissionResultAwardsKey: EnvironmentKey {
    static let defaultValue: [MissionAward] = []
}

extension EnvironmentValues {
    @Entry var missionBannerBottom: CGFloat = 0

    var missionResultAwards: [MissionAward] {
        get { self[MissionResultAwardsKey.self] }
        set { self[MissionResultAwardsKey.self] = newValue }
    }
}

extension View {
    func missionAwards(_ container: AppContainer) -> some View {
        modifier(MissionAwardsModifier(container: container))
    }
}
