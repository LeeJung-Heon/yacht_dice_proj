import SwiftUI

/// 온라인 카드 아래에 놓이는 공통 미션 묶음이다. 바깥 묶음 대신 제목 링크와 각 줄에 식별자를 둔다.
struct MissionMenuSection: View {
    let game: GameID
    @Environment(AppContainer.self) private var container: AppContainer?
    @Environment(MissionStore.self) private var store: MissionStore?
    private let theme = Theme.felt

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let container {
                NavigationLink { MissionsScreen(container: container) } label: {
                    HStack {
                        Text("오늘의 미션").font(.headline.weight(.heavy))
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption.weight(.heavy))
                    }.foregroundStyle(theme.ink).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("menu.missions")
                .accessibilityLabel("오늘의 미션, 전체 보기")
            }
            if store?.isAvailable != true {
                Text("로그인하면 보상을 받는다").font(.caption).foregroundStyle(theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(store?.missions(for: game) ?? Mission.all.filter { $0.game == game }) { mission in
                MissionRow(mission: mission, done: store?.isDone(mission.id) == true)
            }
        }
        .paperCard(ConcentricCard(innerRadius: 14, inset: 14))
        .environment(\.theme, theme)
    }
}
