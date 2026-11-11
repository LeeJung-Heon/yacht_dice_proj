import SwiftUI
import YachtBot

/// 지갑 화면. 쓸 수 있는 돈과 판에 묶인 돈, 그 아래 날짜별 증감 내역.
struct WalletScreen: View {
    let wallet: WalletStore
    private let theme = Theme.felt
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var entries: [WalletEntry] = []
    @State private var exhausted = false
    private static let page = 50

    var body: some View {
        ZStack {
            FeltBackground()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    summary
                    ForEach(Array(days.enumerated()), id: \.element.day) { index, group in
                        Text(Self.dayTitle(group.day))
                            .font(.footnote.weight(.heavy)).foregroundStyle(theme.inkSecondary)
                            .padding(.top, 6)
                            .accessibilityIdentifier("wallet.day.\(index)")
                            .accessibilityAddTraits(.isHeader)
                        VStack(spacing: 0) {
                            ForEach(group.entries) { entry in
                                WalletEntryRow(entry: entry)
                                    .onAppear { if entry.id == entries.last?.id { Task { await loadMore() } } }
                                if entry.id != group.entries.last?.id { Divider().overlay(theme.paperLine.opacity(0.4)) }
                            }
                        }
                        .paperCard(padding: 14)
                    }
                }
                .padding(16)
            }
        }
        .environment(\.theme, theme)
        .preferredColorScheme(.dark)
        .navigationTitle("지갑")
        .toolbarBackground(.hidden, for: .navigationBar)
        .accessibilityIdentifier("wallet.screen")
        .task {
            await wallet.refresh()
            entries = await wallet.entries(limit: Self.page)
            exhausted = entries.count < Self.page
        }
    }

    private var summary: some View {
        // 큰 글자에서는 두 금액을 위아래로 쌓아 글자가 줄마다 끊기지 않게 한다.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        return layout {
            VStack(alignment: .leading, spacing: 4) {
                Text("쓸 수 있는 돈").font(.caption.weight(.medium)).foregroundStyle(theme.inkSecondary)
                Text(Won.text(wallet.status?.balance ?? 0)).font(.system(.title2, design: .rounded, weight: .heavy)).monospacedDigit()
                    .foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.6)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("wallet.available")
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 12) }
            VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: 4) {
                Text("판에 묶인 돈").font(.caption.weight(.medium)).foregroundStyle(theme.inkSecondary)
                Text(Won.text(wallet.status?.held ?? 0)).font(.headline.weight(.heavy)).monospacedDigit()
                    .foregroundStyle(theme.inkSecondary).lineLimit(1).minimumScaleFactor(0.6)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("wallet.held")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .walletMissionSummary()
        .paperCard(padding: 16)
    }

    private struct Day { let day: Date; let entries: [WalletEntry] }

    private var days: [Day] {
        let calendar = Calendar.current
        var groups: [Day] = []
        for entry in entries {
            let day = calendar.startOfDay(for: entry.createdAt)
            if groups.last?.day == day { groups[groups.count - 1] = Day(day: day, entries: groups[groups.count - 1].entries + [entry]) }
            else { groups.append(Day(day: day, entries: [entry])) }
        }
        return groups
    }

    private func loadMore() async {
        guard !exhausted, let last = entries.last else { return }
        let more = await wallet.entries(before: last.id, limit: Self.page)
        exhausted = more.count < Self.page
        entries += more
    }

    static func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "오늘" }
        if calendar.isDateInYesterday(day) { return "어제" }
        return day.formatted(.dateTime.month(.wide).day().locale(Locale(identifier: "ko_KR")))
    }
}

/// 내역 한 줄. 색만으로 구분하지 않도록 부호와 "받음"·"잃음"을 함께 읽힌다.
struct WalletEntryRow: View {
    let entry: WalletEntry
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.isNarrowScreen) private var narrowScreen

    var body: some View {
        let large = dynamicTypeSize.isAccessibilitySize
        let group = Self.groupOpponent(for: entry) != nil
        // 큰 글자에서는 설명을 한 줄 전체에 두고 금액을 그 아래에 둔다.
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HStack(spacing: 12) {
                Image(systemName: icon).font((narrowScreen || group) && large ? .system(size: 20, weight: .bold) : .body.weight(.bold))
                    .foregroundStyle(theme.brass).frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(Self.title(for: entry)).font(.subheadline.weight(.semibold)).foregroundStyle(theme.ink)
                    if let subtitle = Self.subtitle(for: entry) {
                        Text(subtitle).font(.caption).foregroundStyle(theme.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: large ? .leading : .trailing, spacing: 2) {
                Text((group ? "🪙 " : "") + Won.signed(entry.amount)).font(.subheadline.weight(.heavy)).monospacedDigit()
                    .foregroundStyle(entry.amount >= 0 ? theme.success : theme.error)
                Text(Won.text(entry.balanceAfter)).font(.caption2.weight(.medium)).monospacedDigit().foregroundStyle(theme.inkSecondary)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Self.title(for: entry))\(Self.subtitle(for: entry).map { ", " + $0 } ?? ""), \(Won.signed(entry.amount)) \(entry.amount >= 0 ? "받음" : "잃음"), 잔액 \(Won.text(entry.balanceAfter))")
        .accessibilityIdentifier("wallet.entry.\(entry.id)")
    }

    static func subtitle(for entry: WalletEntry) -> String? {
        guard entry.kind == .mission else { return nil }
        let game = entry.game.flatMap(GameID.init(rawValue:))?.title
        let level = entry.level.flatMap { ["easy": "쉬움", "medium": "보통", "hard": "어려움"][$0] }
        let parts = [game, level].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var icon: String { Self.icon(for: entry) }

    static func icon(for entry: WalletEntry) -> String {
        if groupOpponent(for: entry) != nil { return "person.3.fill" }
        return switch entry.kind {
        case .start: "gift.fill"
        case .attendance: "calendar.badge.checkmark"
        case .bot: "cpu"
        case .win: "trophy.fill"
        case .loss: "arrow.down.circle.fill"
        case .mission: "checkmark.seal.fill"
        case .grant: "sparkles"
        case .other: "ellipsis.circle.fill"
        }
    }

    static func title(for entry: WalletEntry) -> String {
        if let opponents = groupOpponent(for: entry) {
            let result = entry.amount > 0 ? "이김" : entry.amount < 0 ? "짐" : "변동 없음"
            return "\(opponents) · \(result)"
        }
        let game = entry.game.flatMap(GameID.init(rawValue:))?.title ?? ""
        switch entry.kind {
        case .start: return "시작 금액"
        case .attendance: return "출석"
        case .bot where entry.game == GameID.snakes.rawValue:
            return "\(game) 컴퓨터 \(entry.level ?? "")명 승리"
        case .bot:
            let level = entry.level.flatMap(BotDifficulty.init(rawValue:))?.displayName ?? ""
            return "\(game) 컴퓨터(\(level)) 승리"
        case .win: return "\(game) 승리" + (entry.opponent.map { " · \($0)" } ?? "")
        case .loss: return "\(game) 패배" + (entry.opponent.map { " · \($0)" } ?? "")
        case .mission: return "미션 보상"
        case .grant: return "관리자 지급"
        case .other: return "기타"
        }
    }

    /// 서버는 전체 좌석 수가 아니라 나를 뺀 상대 수를 적는다. 순위·빠짐은 내역만으로 알 수 없다.
    private static func groupOpponent(for entry: WalletEntry) -> String? {
        guard entry.game == "yacht", entry.kind == .win || entry.kind == .loss,
              let opponent = entry.opponent, ["2명과의 판", "3명과의 판"].contains(opponent) else { return nil }
        return opponent
    }
}
