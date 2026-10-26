import SwiftUI
import YachtBot

/// 오목·컵퐁·알까기 메뉴의 "컴퓨터 대전" 카드. 누르면 쉬움·보통·어려움 단추가 펼쳐진다 — 요트 메뉴와 같은 모양이다.
struct ComputerModeCard: View {
    let game: GameID
    let start: (BotDifficulty) -> Void
    @State private var expanded = false

    var body: some View {
        ModeCard(icon: "cpu", title: "컴퓨터 대전", subtitle: "난이도 셋 중 하나를 고른다",
                 identifier: "menu.\(game.rawValue).bot", expanded: expanded) {
            withAnimation(.easeOut(duration: 0.2)) { expanded.toggle() }
        } accessory: {
            if expanded {
                HStack(spacing: 8) {
                    ForEach(BotDifficulty.allCases, id: \.self) { difficulty in
                        Button { start(difficulty) } label: {
                            Label(difficulty.displayName, systemImage: Self.icon(difficulty))
                                .frame(maxWidth: .infinity)
                                .brassButton(prominent: difficulty == .normal, compact: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("menu.\(game.rawValue).bot.\(difficulty.rawValue)")
                        .accessibilityLabel("컴퓨터 대전, \(difficulty.displayName)")
                    }
                }
                .padding(.top, 12)
            }
        }
    }

    private static func icon(_ difficulty: BotDifficulty) -> String {
        switch difficulty {
        case .easy: "tortoise.fill"
        case .normal: "hare.fill"
        case .hard: "brain"
        }
    }
}
