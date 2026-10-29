import SwiftUI

/// 고정 데이터로 연출만 확인한다. 경기·정산을 실행하지 않는다.
struct TournamentPreviewScreen: View {
    enum Mode: String {
        case draw, semifinals, advance, final, champion, spectator, waiting, eliminated
        case championBot = "champion-bot", championVoid = "champion-void"
        case championPending = "champion-pending", championFree = "champion-free", championDispute = "champion-dispute"
    }
    let mode: Mode
    var onDone: () -> Void = {}
    @State private var presentation: TournamentPresentation
    @State private var showingEliminated: Bool
    @State private var isWatching = false
    @State private var reactions: [Int: String] = [:]
    @Environment(\.theme) private var theme

    static func mode(from arguments: [String]) -> Mode? {
        guard let index = arguments.firstIndex(of: "-fakeTournament"), arguments.indices.contains(index + 1) else { return nil }
        return Mode(rawValue: arguments[index + 1])
    }

    init(mode: Mode, onDone: @escaping () -> Void = {}) {
        self.mode = mode; self.onDone = onDone
        _showingEliminated = State(initialValue: mode == .eliminated)
        let stage: TournamentPresentation.Stage
        switch mode {
        case .draw: stage = .draw
        case .semifinals, .waiting, .eliminated: stage = .semifinals
        case .advance: stage = .advance
        case .final, .spectator: stage = .final
        case .champion, .championBot, .championVoid, .championPending, .championFree, .championDispute: stage = .champion
        }
        let ownChampion = ProcessInfo.processInfo.arguments.contains("-tournamentChampionMe") && stage == .champion
        let winners: [Int?]
        switch mode {
        case .waiting: winners = [nil, 0]
        case .eliminated: winners = [nil, 1]
        default: winners = stage == .draw || stage == .semifinals ? [nil, nil] : [3, ownChampion ? 0 : 1]
        }
        var players: [TournamentPlayer] = [
            .init(id: 0, name: "나#0001", avatarStyle: 0, isBot: false, isMe: true),
            .init(id: 1, name: "주사위#0042", avatarStyle: 1, isBot: false, isMe: false),
            .init(id: 2, name: "상대#0007", avatarStyle: 2, isBot: false, isMe: false),
            .init(id: 3, name: "컴퓨터 (보통)", avatarStyle: 3, isBot: true, isMe: false)
        ]
        var result = TournamentPresentation(players: players, bracket: [2, 3, 0, 1], semifinalWinners: winners,
                                            champion: stage == .champion ? (ownChampion ? 0 : 1) : nil, pot: 400000, stage: stage)
        switch mode {
        case .championBot:
            result.champion = 3
            result.pot = 300000
            result.money = .paidTo(name: ownChampion ? "나#0001" : "주사위#0042", amount: 300000, isMe: ownChampion)
        case .championVoid, .championDispute:
            result.champion = nil
            result.money = .refunded(reason: mode == .championVoid ? .void : .dispute, amount: 100000)
        case .championPending:
            result.money = .pending
        case .championFree:
            // 사람 하나와 컴퓨터 셋의 토너먼트에는 판돈이 없다.
            for seat in 1...2 {
                players[seat] = .init(id: seat, name: "컴퓨터 \(seat)", avatarStyle: seat, isBot: true, isMe: false)
            }
            result.players = players
            result.semifinalWinners = [3, 0]
            result.champion = 0
            result.pot = 0
            result.money = TournamentPresentation.MoneyState.none
        default: break
        }
        _presentation = State(initialValue: result)
    }

    var body: some View {
        ZStack {
            FeltBackground().accessibilityIdentifier("tournament.screen")
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if mode == .spectator || isWatching {
                        SpectatorBanner { emoji in
                            guard ReactionBoard.isSingleEmoji(emoji) else { return }
                            // 고정 관전 좌석 둘의 수신 예시다. 전송이나 서버 구독은 하지 않는다.
                            reactions[0] = emoji
                            reactions[2] = "👏"
                        }
                        TournamentBracketView(presentation: presentation)
                        Text("함께 보는 사람").font(.caption.weight(.heavy)).foregroundStyle(theme.inkSecondary)
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(presentation.players.filter { [0, 2].contains($0.id) }) { player in
                                ZStack { TournamentPlayerLabel(player: player) }
                                    // ReactionOverlay 파일의 프로필 배지만 재사용한다. 전체 화면 물결은 얹지 않는다.
                                    .reactionBadge(reactions[player.id], seat: player.id)
                                    .accessibilityElement(children: .contain)
                                    .accessibilityIdentifier("spectator.viewer.\(player.id)")
                            }
                        }
                        .padding(.top, 4)
                    } else if mode == .waiting {
                        TournamentWaitingView(presentation: presentation)
                    } else if presentation.stage == .champion {
                        TournamentChampionView(presentation: presentation, onDone: onDone)
                    } else {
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
                }
                .padding(16)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                // 스크롤 뷰에만 숨김을 걸면 안의 대진표가 팝업 뒤에서 그대로 읽히므로 내용에도 건다.
                .accessibilityHidden(showingEliminated)
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityHidden(showingEliminated)
            .allowsHitTesting(!showingEliminated)
            if showingEliminated {
                TournamentEliminatedPopup(winnerName: presentation.player(1)?.name ?? "상대", onWatch: {
                    // 실제 결승 연결은 호출자가 맡는다. 미리보기에서는 기존 관전 화면을 연다.
                    presentation.semifinalWinners = [3, 1]
                    presentation.stage = .final
                    isWatching = true
                    showingEliminated = false
                }, onLeave: onDone)
            }
        }
        .environment(\.tournamentReduceMotionOverride, ProcessInfo.processInfo.arguments.contains("-tournamentReduceMotion"))
    }
}
