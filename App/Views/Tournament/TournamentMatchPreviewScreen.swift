import SwiftUI
import GameCore
import GameBots

/// 고정 씨앗의 컴퓨터 둘이 둔다. 저장·전송·정산은 연결하지 않는다.
struct TournamentMatchPreviewScreen: View {
    struct Configuration {
        enum Game: String { case archery, omok, alkkagi }
        let game: Game
        let context: TournamentMatchContext
    }
    let configuration: Configuration
    var onDone: () -> Void = {}
    @State private var spectators = TournamentSpectators(players: [
        .init(id: 2, name: "나#0001", avatarStyle: 0, isBot: false, isMe: true),
        .init(id: 3, name: "상대#0007", avatarStyle: 2, isBot: false, isMe: false)
    ], localID: 2)

    static func configuration(from arguments: [String]) -> Configuration? {
        guard let index = arguments.firstIndex(of: "-fakeTournamentMatch"),
              arguments.indices.contains(index + 2),
              let game = Configuration.Game(rawValue: arguments[index + 1]) else { return nil }
        let stage: TournamentMatchContext.Stage
        let value = arguments[index + 2]
        switch value {
        case "semiA": stage = .semifinalA
        case "semiB": stage = .semifinalB
        case "final", "spectate": stage = .final
        default: return nil
        }
        return Configuration(game: game, context: .init(stage: stage, pot: 400000, spectating: value == "spectate"))
    }

    var body: some View {
        Group {
            switch configuration.game {
            case .archery:
                TournamentBotMatch(log: MoveLog<Archery>(opening: .init(firstSeat: 0, seed: 0x18c)), choose: { state, seed in
                    var random = SplitMix(seed: seed)
                    return ArcheryBot.move(for: state, level: Archery.currentSeat(state) == 1 ? .hard : .normal, using: &random)
                }) { match in
                    ArcheryScreen(match: match, onReturn: onDone, onAgain: onDone, tournament: configuration.context,
                                  tournamentMatchInProgress: !configuration.context.spectating && match.outcome == nil)
                }
            case .omok:
                TournamentBotMatch(log: Self.omokLog, choose: { state, seed in
                    var random = SplitMix(seed: seed)
                    return OmokBot.move(for: state, level: Omok.currentSeat(state) == 1 ? .hard : .normal, using: &random)
                }) { match in
                    OmokScreen(match: match, onReturn: onDone, tournament: configuration.context,
                                  tournamentMatchInProgress: !configuration.context.spectating && match.outcome == nil)
                }
            case .alkkagi:
                TournamentBotMatch(log: Self.alkkagiLog, choose: { state, seed in
                    var random = SplitMix(seed: seed)
                    return AlkkagiBot.move(for: state, level: Alkkagi.currentSeat(state) == 1 ? .hard : .normal, using: &random)
                }) { match in
                    AlkkagiScreen(match: match, onReturn: onDone, tournament: configuration.context,
                                  tournamentMatchInProgress: !configuration.context.spectating && match.outcome == nil)
                }
            }
        }
        .environment(\.tournamentSpectators, spectators)
        .environment(\.tournamentReduceMotionOverride, ProcessInfo.processInfo.arguments.contains("-tournamentReduceMotion"))
        .onAppear {
            // 두 번째 관전자가 함께 반응한 수신 예시다. 실제 전송을 만들지 않는다.
            let spectators = spectators
            spectators.badges[3] = "👍"
            spectators.onSend = { [weak spectators] _ in spectators?.badges[3] = "👍"; return true }
        }
    }

    private static var omokLog: MoveLog<Omok> {
        var log = MoveLog<Omok>(opening: .init(firstSeat: 0, seed: 0x18c))
        for move in [Omok.Move(x: 9, y: 9), .init(x: 10, y: 9), .init(x: 9, y: 10), .init(x: 10, y: 10)] {
            log.append(move)
        }
        return log
    }

    private static var alkkagiLog: MoveLog<Alkkagi> {
        var log = MoveLog<Alkkagi>(opening: .init(firstSeat: 0, seed: 0x18c))
        log.append(.setup(Alkkagi.defaultPlacement(seat: 0)))
        log.append(.setup(Alkkagi.defaultPlacement(seat: 1)))
        return log
    }
}

private struct TournamentBotMatch<G: Game, Content: View>: View {
    @State private var match: OnlineMatch<G>
    let choose: @Sendable (G.State, UInt64) -> G.Move
    let content: (OnlineMatch<G>) -> Content

    init(log: MoveLog<G>, choose: @escaping @Sendable (G.State, UInt64) -> G.Move,
         @ViewBuilder content: @escaping (OnlineMatch<G>) -> Content) {
        let paused = ProcessInfo.processInfo.arguments.contains("-tournamentMatchPaused")
        let id = UUID()
        let (transport, _) = InMemoryTurnTransport.pair()
        _match = State(initialValue: OnlineMatch(game: G.self,
                                               mode: paused ? .online(matchID: id.uuidString) : .passAndPlay(names: []),
                                               participants: paused ? [.human(name: "나"), .remote(playerID: "rival", name: "상대")]
                                                   : [.bot(.normal), .bot(.hard)],
                                               log: log, transport: paused ? transport : nil,
                                               balances: paused ? SeatMoney(matchID: id, backend: FixtureSeatMoneyBackend()) : nil))
        self.choose = choose; self.content = content
    }

    var body: some View {
        content(match)
            .overlay(alignment: .bottomTrailing) {
                Text("미리보기 · \(match.log.moves.count)수")
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.felt.inkSecondary)
                    .padding(.trailing, 12).padding(.bottom, 2)
                    .accessibilityIdentifier("tournament.preview.moves")
                    .accessibilityValue("\(match.log.moves.count)")
                    .allowsHitTesting(false)
            }
            .task {
                match.startListening()
                guard !ProcessInfo.processInfo.arguments.contains("-tournamentMatchPaused") else { return }
                while !Task.isCancelled, match.outcome == nil {
                    // 각 판이 재생 훅을 설치한 다음 시작한다. 고르는 동안 메인 액터를 막지 않는다.
                    do { try await Task.sleep(for: .seconds(2)) } catch { return }
                    guard match.onRemoteMove != nil else { continue }
                    let state = match.state
                    let seed = UInt64(match.log.moves.count) + 0x18c
                    let choose = choose
                    let move = await Task.detached { choose(state, seed) }.value
                    guard !Task.isCancelled, G.canApply(move, to: match.state) else { return }
                    await match.onRemoteMove?(move, nil)
                    guard !Task.isCancelled else { return }
                    guard await match.play(move) else { return }
                    match.didFinishPresenting()
                }
            }
    }
}
