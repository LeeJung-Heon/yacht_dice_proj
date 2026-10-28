import SwiftUI

/// 고정 데이터로 연출만 확인한다. 경기·정산을 실행하지 않는다.
struct TournamentPreviewScreen: View {
    enum Mode: String { case draw, semifinals, advance, final, champion, spectator }
    let mode: Mode
    var onDone: () -> Void = {}
    @State private var presentation: TournamentPresentation
    @Environment(\.theme) private var theme

    static func mode(from arguments: [String]) -> Mode? {
        guard let index = arguments.firstIndex(of: "-fakeTournament"), arguments.indices.contains(index + 1) else { return nil }
        return Mode(rawValue: arguments[index + 1])
    }

    init(mode: Mode, onDone: @escaping () -> Void = {}) {
        self.mode = mode; self.onDone = onDone
        let stage: TournamentPresentation.Stage
        switch mode {
        case .draw: stage = .draw
        case .semifinals: stage = .semifinals
        case .advance: stage = .advance
        case .final, .spectator: stage = .final
        case .champion: stage = .champion
        }
        _presentation = State(initialValue: TournamentPresentation(players: [
            .init(id: 0, name: "나#0001", avatarStyle: 0, isBot: false, isMe: true),
            .init(id: 1, name: "주사위#0042", avatarStyle: 1, isBot: false, isMe: false),
            .init(id: 2, name: "상대#0007", avatarStyle: 2, isBot: false, isMe: false),
            .init(id: 3, name: "컴퓨터 (보통)", avatarStyle: 3, isBot: true, isMe: false)
        ], bracket: [2, 3, 0, 1], semifinalWinners: stage == .draw || stage == .semifinals ? [nil, nil] : [3, 1],
           champion: stage == .champion ? 1 : nil, pot: 400000, stage: stage))
    }

    var body: some View {
        ZStack {
            FeltBackground().accessibilityIdentifier("tournament.screen")
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(presentation.stage == .draw ? "대진을 뽑는다" : presentation.stage == .advance ? "결승으로 올라간다" : "네 명, 한 명의 우승자")
                        .font(.system(.title2, design: .rounded, weight: .heavy)).foregroundStyle(theme.ivory)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("🪙 \(Won.text(presentation.pot))")
                        .font(.system(.subheadline, design: .rounded, weight: .bold)).foregroundStyle(theme.brass)
                    if presentation.stage == .draw {
                        TournamentDrawView(presentation: presentation) { presentation.stage = .semifinals }
                    } else {
                        TournamentBracketView(presentation: presentation)
                    }
                }
                .padding(16)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .environment(\.tournamentReduceMotionOverride, ProcessInfo.processInfo.arguments.contains("-tournamentReduceMotion"))
    }
}
