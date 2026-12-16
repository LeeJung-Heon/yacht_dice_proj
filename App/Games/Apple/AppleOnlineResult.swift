import SwiftUI

/// 순위와 돈은 공통 결과 표에서 읽고, 사과 판의 나가기와 무효 표기만 바꾼다.
struct AppleOnlineResult: View {
    let result: AppleResult
    let uids: [UUID?]
    let compact: Bool
    let onReturn: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    private var large: Bool { typeSize.isAccessibilitySize }

    static func table(_ result: AppleResult) -> GroupResultPresentation {
        var table = result.presentation
        if result.reason == .iLeft {
            table.rows.removeAll { !$0.isMe }
        }
        if result.reason == .void || result.reason == .iLeft { table.showsRanks = false }
        table.rows = table.rows.map { row in
            // 2인 판은 나가도 서버가 나감 표시를 남기지 않는다. 반대로 무효는 나갔어도 모두 0점이다.
            let dropped = switch result.reason {
            case .void: false
            case .iLeft: true
            case .opponentLeft: !row.isMe
            default: row.dropped
            }
            return GroupResultRow(id: row.id, name: row.isMe ? "나" : row.name, avatarStyle: row.avatarStyle,
                                  isBot: row.isBot, isMe: row.isMe, score: result.reason == .void ? 0 : dropped ? nil : row.score,
                                  rank: row.rank, dropped: dropped, money: row.money)
        }
        return table
    }

    var body: some View {
        let table = Self.table(result)
        VStack(spacing: compact ? 10 : large ? 12 : 14) {
            heading(table)
            AppleResultScroll {
                VStack(spacing: 7) {
                    ForEach(table.rows) { row in resultRow(row, table: table) }
                }
            }
            Button(action: onReturn) {
                AppleStyle.action("대기실로", primary: true, height: large ? (compact ? 68 : 78) : 56)
            }
            .buttonStyle(.plain)
            .font(font(19, upTo: 42))
            .accessibilityIdentifier("group.result.return")
            .accessibilityHint("결과를 닫고 판에서 나온다")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("group.result")
    }

    private func font(_ size: CGFloat, upTo limit: CGFloat) -> Font {
        .system(size: min(size * scale, limit), weight: .heavy, design: .rounded)
    }

    private func heading(_ table: GroupResultPresentation) -> some View {
        let title = AppleScreen.title(result)
        return VStack(spacing: 5) {
            if !large || !compact {
                AppleStyle.basket.scaledToFit().frame(height: large ? 57 : compact ? 62 : 84)
                    .accessibilityHidden(true)
            }
            Text(AppleScreen.headline(result.reason))
                .font(font(23, upTo: 36))
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("apple.result.title")
            if let subtitle = subtitle(table) {
                Text(subtitle)
                    .font(font(15, upTo: 24))
                    .foregroundStyle(AppleStyle.number.color)
                    .accessibilityHidden(title.contains(subtitle))
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("group.result.title")
    }

    private func subtitle(_ table: GroupResultPresentation) -> String? {
        if result.reason == .void { return "모두 판돈을 돌려받았다" }
        if !table.settled { return "결과를 확인하고 있다" }
        if result.reason == .iLeft { return "판돈을 잃었다" }
        if result.money?.state == .refunded { return AppleScreen.title(result) }
        if table.rows.filter({ $0.rank == 1 && !$0.dropped }).count > 1 { return "공동 1등" }
        return nil
    }

    private func resultRow(_ row: GroupResultRow, table: GroupResultPresentation) -> some View {
        let ranked = table.showsRanks && !row.dropped
        let winner = ranked && row.rank == 1
        let name = HStack(spacing: 6) {
            AppleSeatAvatar(seat: row.id, name: row.name, uid: uids.indices.contains(row.id) ? uids[row.id] : nil,
                            size: large ? 28 : 22)
            Text(row.name).font(font(15, upTo: compact ? 24 : 26))
                .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
        }
        let detail = amounts(row, table: table, winner: winner)
        return Group {
            if large {
                VStack(alignment: .leading, spacing: compact ? 2 : 4) {
                    HStack(spacing: 8) {
                        if ranked { rank(row.rank) }
                        name
                    }
                    detail
                }
            } else {
                HStack(spacing: 10) {
                    if ranked { rank(row.rank) }
                    VStack(alignment: .leading, spacing: 3) {
                        name
                        detail
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, large ? (compact ? 8 : 10) : 11)
        .foregroundStyle((winner ? AppleStyle.panel : AppleStyle.ink).color)
        .background((winner ? AppleStyle.yellow : AppleStyle.secondary).color, in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(table.rowLabel(row, includeRank: ranked))
        .accessibilityIdentifier("group.result.row.\(row.id)")
    }

    private func rank(_ place: Int) -> some View {
        VStack(spacing: 1) {
            if place == 1 { AppleStyle.crown.font(.system(size: 17)) }
            Text("\(place)등").font(font(15, upTo: 24))
        }
        .padding(.vertical, place == 1 ? 5 : 0)
        .frame(minWidth: large ? 48 : 36, minHeight: large && !compact ? 44 : 36)
        .foregroundStyle((place == 1 ? AppleStyle.crownInk : AppleStyle.ink).color)
        .background((place == 1 ? AppleStyle.gold : AppleStyle.panel).color, in: RoundedRectangle(cornerRadius: 12))
    }

    private func amounts(_ row: GroupResultRow, table: GroupResultPresentation, winner: Bool) -> some View {
        let score = Text(row.score.map { "\($0)점" } ?? "빠짐")
            .font(font(row.score == nil ? 16 : 21, upTo: 26))
        let amount = Text(table.moneyText(row))
            .font(font(winner ? 17 : 15, upTo: 26))
            .foregroundStyle((winner ? AppleStyle.panel : AppleStyle.number).color)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                score
                Spacer(minLength: 0)
                amount
            }
            VStack(alignment: .leading, spacing: 3) {
                score
                amount
            }
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 짧은 결과는 내용만큼만 높이를 쓰고 긴 결과는 버튼 위에서 스크롤한다.
struct AppleResultScroll<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.missionResultAwards) private var awards
    @State private var height: CGFloat?

    var body: some View {
        ScrollView {
            VStack(spacing: 7) {
                content()
                if !awards.isEmpty {
                    MissionResultAwards()
                        .lineLimit(nil)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                        .padding(.bottom, 4) // 카드 아랫면도 스크롤 영역에 들어가게 한다.
                }
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: height)
    }
}
