import SwiftUI

struct GroupResultRow: Identifiable, Equatable, Sendable {
    let id: Int
    let name: String
    let avatarStyle: Int
    let isBot: Bool
    let isMe: Bool
    let score: Int?
    let rank: Int
    let dropped: Bool
    let money: Int?
}

struct GroupResultPresentation: Equatable, Sendable {
    var rows: [GroupResultRow]
    var settled: Bool
}

/// 서버가 준 순서·순위·금액만 표시한다. 컴퓨터 순위와 사람의 돈 순위를 다시 계산하지 않는다.
struct GroupResultView: View {
    let presentation: GroupResultPresentation
    let onReturn: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 12) {
                    Text(presentation.settled ? "이번 판의 순위다" : "결과를 확인하고 있다")
                        .font(.system(typeSize.isAccessibilitySize ? .caption2 : .headline, design: .rounded, weight: .heavy))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 4)
                    VStack(spacing: 8) {
                        ForEach(presentation.rows) { row in resultRow(row) }
                    }
                    Button(action: onReturn) {
                        Text("대기실로").frame(maxWidth: .infinity).brassButton(prominent: true, compact: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("group.result.return")
                    .padding(ConcentricCards.opening.inset)
                    .background(LobbyPalette.card, in: RoundedRectangle(cornerRadius: ConcentricCards.opening.outerRadius))
                }
                .padding(16)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(theme.ink)
        .background {
            theme.table.ignoresSafeArea().accessibilityIdentifier("group.result")
        }
    }

    private func resultRow(_ row: GroupResultRow) -> some View {
        let winner = row.rank == 1
        let inset: CGFloat = 12
        return VStack(spacing: 10) {
            HStack(spacing: 8) {
                VStack(spacing: 2) {
                    if winner { Image(systemName: "crown.fill").font(.system(size: 12)).accessibilityHidden(true) }
                    Text("\(row.rank)등").font(.system(winner && !typeSize.isAccessibilitySize ? .headline : .caption, design: .rounded, weight: .heavy))
                }
                .foregroundStyle(winner ? theme.brassInk : theme.inkSecondary)
                .padding(6)
                .background(winner ? theme.brass : LobbyPalette.well,
                            in: RoundedRectangle(cornerRadius: Concentric.inner(outer: 26, inset: inset)))
                AvatarView(style: row.avatarStyle, photo: nil, size: 28)
                Text(row.name)
                    .font(.caption2.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    score(row)
                    Spacer(minLength: 0)
                    money(row)
                }
                VStack(alignment: .leading, spacing: 6) {
                    score(row)
                    money(row)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(inset)
        .frame(maxWidth: .infinity, minHeight: typeSize.isAccessibilitySize ? (winner ? 156 : 128) : (winner ? 110 : 86))
        .background(winner ? LobbyPalette.fieldDeep : LobbyPalette.card, in: RoundedRectangle(cornerRadius: 26))
        .opacity(row.dropped ? 0.5 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rowLabel(row))
        .accessibilityIdentifier("group.result.row.\(row.id)")
    }

    @ViewBuilder private func score(_ row: GroupResultRow) -> some View {
        if row.dropped {
            Text("빠짐")
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: 10))
        } else if let score = row.score {
            Text("\(score)점").font(.caption.weight(.heavy)).monospacedDigit()
        }
    }

    private func money(_ row: GroupResultRow) -> some View {
        Text(moneyText(row))
            .font(.caption2.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(!row.isBot && presentation.settled && (row.money ?? 0) > 0 ? theme.brass : theme.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func moneyText(_ row: GroupResultRow) -> String {
        if row.isBot { return "돈 없음" }
        if !presentation.settled { return "금액 확인 중" }
        guard let amount = row.money else { return "돈 없음" }
        return "🪙 \(Won.signed(amount))"
    }

    private func rowLabel(_ row: GroupResultRow) -> String {
        var parts = ["\(row.rank)등", row.name]
        if row.dropped { parts.append("빠짐") }
        else if let score = row.score { parts.append("\(score)점") }
        if row.isBot { parts.append("돈 없음") }
        else if !presentation.settled { parts.append("금액 확인 중") }
        else if let money = row.money {
            parts.append(money == 0 ? "변동 없음" : "\(Won.text(money)) \(money > 0 ? "받음" : "잃음")")
        } else { parts.append("돈 없음") }
        return parts.joined(separator: ", ")
    }
}

/// 화면 확인용 값이다. 판돈을 계산하거나 서버의 결과를 정산하지 않는다.
struct FakeGroupResultScreen: View {
    let presentation: GroupResultPresentation
    @State private var returned = false

    static func presentation(arguments: [String] = ProcessInfo.processInfo.arguments) -> GroupResultPresentation? {
        guard let index = arguments.firstIndex(of: "-fakeGroupResult"), arguments.count > index + 1 else { return nil }
        func row(_ id: Int, _ rank: Int, _ score: Int?, _ money: Int?) -> GroupResultRow {
            let names = ["나#0001", "주사위#0042", "상대#0007", "컴퓨터 (보통)"]
            return GroupResultRow(id: id, name: names[id], avatarStyle: id, isBot: id == 3, isMe: id == 0,
                                  score: score, rank: rank, dropped: score == nil, money: money)
        }
        let rows: [GroupResultRow]
        switch arguments[index + 1] {
        case "4": rows = [row(0, 1, 312, 30_000), row(1, 2, 280, -10_000), row(3, 3, 240, nil), row(2, 4, nil, -10_000)]
        case "3": rows = [row(0, 1, 312, 20_000), row(1, 2, 280, -10_000), row(2, 3, nil, -10_000)]
        case "tie": rows = [row(0, 1, 312, 5_000), row(1, 1, 312, 5_000), row(2, 3, nil, -10_000)]
        case "botfirst": rows = [row(3, 1, 330, nil), row(0, 2, 312, 20_000), row(1, 3, 280, -10_000), row(2, 4, nil, -10_000)]
        default: return nil
        }
        return GroupResultPresentation(rows: rows, settled: !arguments.contains("-fakeGroupResultPending"))
    }

    var body: some View {
        if returned {
            Text("대기실로 돌아왔다")
                .font(.headline).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.felt.table.ignoresSafeArea())
        } else {
            GroupResultView(presentation: presentation) { returned = true }
        }
    }
}
