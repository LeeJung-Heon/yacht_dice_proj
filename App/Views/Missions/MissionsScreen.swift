import SwiftUI

struct MissionsScreen: View {
    let container: AppContainer
    @State private var showingLogin = false
    @State private var showingNickname = false
    private let theme = Theme.felt
    private var store: MissionStore { container.missions }
    private var earned: Int { store.missions.filter { store.isDone($0.id) }.reduce(0) { $0 + $1.reward } }

    var body: some View {
        ZStack {
            FeltBackground().accessibilityHidden(true)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    summary
                    if !store.isAvailable { login }
                    ForEach(GameID.allCases, id: \.self) { game in section(game) }
                }.padding(16)
            }
        }
        .navigationTitle("오늘의 미션")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .environment(\.theme, theme).tint(theme.brass).preferredColorScheme(.dark)
        .accessibilityIdentifier("missions.screen")
        .task { await store.refresh() }
        .sheet(isPresented: $showingLogin, onDismiss: {
            if container.account.needsNickname { showingNickname = true }
        }) { LoginSheet(account: container.account) }
        .sheet(isPresented: $showingNickname) { NicknameSheet(account: container.account) }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(store.doneCount)/\(store.totalCount)")
                .font(.system(.largeTitle, design: .rounded, weight: .heavy).monospacedDigit()).foregroundStyle(theme.ink)
            ProgressView(value: Double(store.doneCount), total: Double(max(store.totalCount, 1)))
                .tint(theme.brass).accessibilityHidden(true)
            Text("오늘 받은 돈 🪙 \(Won.text(earned))")
                .font(.subheadline.weight(.semibold)).foregroundStyle(theme.brass)
            Text("매일 0시에 다시 열린다").font(.caption).foregroundStyle(theme.inkSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperCard(ConcentricCard(innerRadius: 14, inset: 14))
    }

    private var login: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("로그인하면 보상을 받는다").font(.subheadline.weight(.semibold)).foregroundStyle(theme.ink)
            Button { showingLogin = true } label: {
                Text("로그인").frame(maxWidth: .infinity).brassButton()
            }
            .buttonStyle(.plain).accessibilityIdentifier("missions.login")
        }.paperCard(ConcentricCards.button(inset: 14))
    }

    private func section(_ game: GameID) -> some View {
        let missions = store.missions(for: game)
        let done = missions.filter { store.isDone($0.id) }.count
        return VStack(alignment: .leading, spacing: 10) {
            Button { container.showMenu(game) } label: {
                HStack(spacing: 10) {
                    Text(game.title).font(.headline.weight(.heavy)).foregroundStyle(theme.ink)
                    Spacer(minLength: 0)
                    Text("\(done)/3").font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(theme.inkSecondary)
                    Image(systemName: "chevron.right").font(.caption.weight(.heavy)).foregroundStyle(theme.brass)
                }.frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(game.title), 3개 중 \(done)개 받음, 게임 메뉴")
            .accessibilityIdentifier("missions.game.\(game.rawValue)")
            ForEach(missions) { mission in MissionRow(mission: mission, done: store.isDone(mission.id)) }
        }.paperCard(ConcentricCard(innerRadius: 14, inset: 14))
    }
}
