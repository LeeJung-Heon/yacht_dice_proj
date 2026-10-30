import Foundation
import Observation

/// 서버의 토너먼트 상태를 몇 초마다 읽어 이 기기가 보일 단계와 디자이너 화면 모형(`TournamentPresentation`·
/// `TournamentMatchContext`·`TournamentSpectators`)으로 바꾼다. 대진 판 자체는 `OnlineMatch`가 두고, 이 세션은 어느 판을
/// 열지와 추첨·진출 연출·탈락 팝업·관전 반응만 맡는다.
@MainActor
@Observable
final class TournamentSession {
    enum Step: Equatable {
        /// 새 토너먼트의 추첨 연출이다. 이미 열린 대진으로 다시 들어오면 건너뛴다.
        case drawing
        /// 내가 둘 대진 판(준결승·결승·비겨서 다시 두는 판).
        case play(UUID)
        /// 준결승을 이기고 다른 준결승을 기다린다.
        case waiting
        /// 결승 진출 연출. 결승이 열린 뒤 한 번만 보인다.
        case advancing
        /// 준결승에서 졌다. 이긴 사람을 보이고 결승 보기와 대기실 가운데 고른다. 둘 다 자리에 없어 둘 다 떨어졌으면 winner가 nil이다.
        case eliminated(winner: Int?)
        /// 떨어진 사람이 결승을 본다. 결승이 아직 열리지 않았으면 nil이다.
        case watching(UUID?)
        case finished
        case void
    }

    let id: UUID
    let game: GameID
    private(set) var state: TournamentState?
    private(set) var step: Step
    private(set) var presentation: TournamentPresentation? = nil
    private(set) var spectators: TournamentSpectators? = nil
    /// 서버가 종료를 확정한 뒤 화면 모형까지 갱신했을 때 알린다.
    @ObservationIgnored var onCompleted: (@MainActor () -> Void)?

    @ObservationIgnored private let localUid: UUID
    @ObservationIgnored private let backend: any TournamentBackend
    @ObservationIgnored private let pollInterval: Duration
    @ObservationIgnored private let cheerCooldown: Duration
    @ObservationIgnored private let badgeDuration: Duration
    private var showDraw: Bool
    private var advanceShown = false
    private var watchChosen = false
    @ObservationIgnored private var pollTask: Task<Void, Never>? = nil
    @ObservationIgnored private var cheerTask: Task<Void, Never>? = nil
    @ObservationIgnored private var channel: (any TournamentCheerChannel)? = nil
    private var lastCheerSent: ContinuousClock.Instant? = nil

    init(id: UUID, game: GameID, localUid: UUID, backend: any TournamentBackend, initial: TournamentState?, showDraw: Bool,
         pollInterval: Duration = .seconds(2), cheerCooldown: Duration = ReactionBoard.defaultCooldown,
         badgeDuration: Duration = ReactionBoard.defaultBurstDuration) {
        self.id = id; self.game = game; self.localUid = localUid; self.backend = backend
        self.pollInterval = pollInterval; self.cheerCooldown = cheerCooldown; self.badgeDuration = badgeDuration
        self.showDraw = showDraw
        self.state = initial
        self.step = .drawing
        update()
    }

    /// 내 방 좌석. 참가자가 아니거나 아직 읽지 못했으면 nil.
    var mySeat: Int? { state?.seat(of: localUid) }

    /// 아직 대진에 남아 있는가: 내 판이 정해지지 않았거나, 준결승을 이기고 결승을 기다린다. 남아 있는 동안은 다른 방의 초대를
    /// 받지 않는다(받으면 판을 버리게 된다).
    var isStillIn: Bool {
        guard let state, let me = mySeat, state.stage == .semifinals || state.stage == .final else { return false }
        if state.games.contains(where: { $0.players.contains(me) && Self.isOpen($0) }) { return true }
        return state.games.prefix(2).contains { $0.winner == me } && Self.isOpen(state.games[2])
    }

    /// 2초마다 상태를 다시 읽고 응원 채널을 연다. 다시 불러도 한 벌만 돈다.
    func start() {
        if pollTask == nil {
            pollTask = Task { [weak self] in
                while !Task.isCancelled {
                    guard let self else { return }
                    await self.refresh()
                    try? await Task.sleep(for: self.pollInterval)
                }
            }
        }
        if channel == nil {
            let channel = backend.cheerChannel(id)
            self.channel = channel
            cheerTask = Task { [weak self] in
                for await cheer in channel.cheers {
                    if Task.isCancelled { return }
                    self?.receive(cheer)
                }
            }
        }
    }

    func stop() {
        pollTask?.cancel(); pollTask = nil
        cheerTask?.cancel(); cheerTask = nil
        if let channel { Task { await channel.close() } }
        channel = nil
    }

    func refresh() async {
        guard let fresh = try? await backend.tournamentState(id) else { return }
        // 시작 응답 없이 다시 읽어 붙는 세션은 이미 열린 대진의 연출을 반복하지 않는다.
        // 새 시작 응답(initial)이 있는 세션은 첫 추첨이 끝날 때까지 그대로 둔다.
        if state == nil, fresh.stage != .semifinals || fresh.games.prefix(2).contains(where: {
            $0.match != nil || $0.winner != nil || $0.how != nil
        }) {
            showDraw = false
            advanceShown = true
        }
        if fresh != state { state = fresh }
        update()
    }

    func finishDraw() { showDraw = false; update() }
    func finishAdvance() { advanceShown = true; update() }
    /// 탈락 팝업에서 결승 보기를 골랐다. 대기실로 가는 쪽도 팝업을 닫으려 이것을 먼저 부른다.
    func watchFinal() { watchChosen = true; update() }

    /// 그 대진 판의 머리띠. 이 토너먼트의 판이 아니면(비겨서 새 판으로 바뀐 옛 판 포함) nil이다.
    func context(for matchID: UUID) -> TournamentMatchContext? {
        guard let state, let index = state.games.firstIndex(where: { $0.match == matchID }) else { return nil }
        let stage: TournamentMatchContext.Stage = switch index {
        case 0: .semifinalA
        case 1: .semifinalB
        default: .final
        }
        let playing = mySeat.map { state.games[index].players.contains($0) } ?? false
        return TournamentMatchContext(stage: stage, pot: state.pot, spectating: !playing)
    }

    // MARK: 단계와 화면 모형

    /// 판이 정해지지 않았다(승자도 끝난 방식도 없다).
    private static func isOpen(_ game: TournamentGame) -> Bool { game.winner == nil && game.how == nil }

    private func update() {
        guard let state else { return }
        let next = Self.step(for: state, me: mySeat, showDraw: showDraw, advanceShown: advanceShown, watchChosen: watchChosen)
        let completed = next != step && (next == .finished || next == .void)
        if next != step { step = next }
        let model = makePresentation(state)
        if model != presentation { presentation = model }
        updateSpectators(state)
        if completed { onCompleted?() }
    }

    /// 위에서부터 처음 맞는 단계다.
    private static func step(for state: TournamentState, me: Int?, showDraw: Bool, advanceShown: Bool, watchChosen: Bool) -> Step {
        if showDraw { return .drawing }
        if state.stage == .void { return .void }
        if state.stage == .finished { return .finished }
        let final = state.games[2]
        if !watchChosen, let me, let lost = state.games.first(where: { $0.players.contains(me) && $0.winner != nil && $0.winner != me }),
           let winner = lost.winner {
            return .eliminated(winner: winner)
        }
        // 둘 다 자리에 없어 둘 다 떨어진 준결승(결승이면 토너먼트가 무효라 위에서 끝났다).
        if !watchChosen, let me, state.games.prefix(2).contains(where: { $0.players.contains(me) && $0.how == .bothOut }) {
            return .eliminated(winner: nil)
        }
        if final.players.allSatisfy({ $0 != nil }), !advanceShown { return .advancing }
        if let me, let mine = state.games.first(where: { $0.players.contains(me) && isOpen($0) }), let match = mine.match {
            return .play(match)
        }
        if let me, state.games.prefix(2).contains(where: { $0.winner == me }), final.match == nil { return .waiting }
        return .watching(final.match)
    }

    private func makePresentation(_ state: TournamentState) -> TournamentPresentation {
        let players = state.entrants.map {
            TournamentPlayer(id: $0.seat, name: $0.name, avatarStyle: $0.avatarStyle ?? $0.seat, isBot: $0.bot != nil, isMe: $0.uid == localUid)
        }
        let stage: TournamentPresentation.Stage = switch step {
        case .drawing: .draw
        case .advancing: .advance
        case .finished: .champion
        default: state.stage == .final ? .final : .semifinals
        }
        return TournamentPresentation(players: players, bracket: state.bracket, semifinalWinners: [state.games[0].winner, state.games[1].winner],
                                      champion: state.champion, pot: state.pot, stage: stage, money: money(state, players: players),
                                      absentPlayers: state.entrants.map(\.seat).filter { seat in
                                          state.games.contains { $0.how == .bothOut && $0.players.contains(seat) }
                                      })
    }

    /// 서버 정산 상태를 우승 화면의 돈 줄로 옮긴다. 돈은 사람만 센 순위로 가므로, 컴퓨터가 우승하면 결승의 다른 쪽(사람)이 받는다.
    private func money(_ state: TournamentState, players: [TournamentPlayer]) -> TournamentPresentation.MoneyState? {
        guard state.stage == .finished || state.stage == .void else { return nil }
        let stake = state.stake ?? 0
        switch state.money.state {
        case .noStake: return TournamentPresentation.MoneyState.none
        case .held, .pending: return .pending
        // 끝까지 갔는데 돌려받았으면 사람이 모두 같은 순위였다(무효 토너먼트와 까닭이 다르다).
        case .refunded: return .refunded(reason: state.stage == .void ? .void : .tie, amount: stake)
        case .disputed: return .refunded(reason: .dispute, amount: stake)
        case .settled:
            guard let champion = state.champion, let winner = players.first(where: { $0.id == champion }) else { return .won(state.pot) }
            guard winner.isBot else { return .won(state.pot) }
            let payee = state.games[2].players.compactMap { $0 }.first { $0 != champion }.flatMap { seat in players.first { $0.id == seat } }
            guard let payee, !payee.isBot else { return .won(state.pot) }
            return .paidTo(name: payee.name, amount: state.pot, isMe: payee.isMe)
        }
    }

    // MARK: 관전 반응

    /// 남은 시간을 올림해 간격이 끝나기 전에는 0초로 보이지 않는다.
    var cheerSecondsRemaining: Int {
        guard let lastCheerSent else { return 0 }
        let left = (lastCheerSent + cheerCooldown) - ContinuousClock.now
        guard left > .zero else { return 0 }
        return Int(left.components.seconds) + (left.components.attoseconds > 0 ? 1 : 0)
    }

    var canSendCheer: Bool {
        guard channel != nil, let mySeat, spectators?.players.contains(where: { $0.id == mySeat }) == true,
              state?.stage == .semifinals || state?.stage == .final else { return false }
        return cheerSecondsRemaining == 0
    }

    /// 준결승에서 진 사람(둘 다 떨어진 사람 포함)이 관전자다. 관전자가 바뀌면 배지를 옮겨 새로 만든다.
    private func updateSpectators(_ state: TournamentState) {
        let losers = Set(state.games.prefix(2).filter { !Self.isOpen($0) }.flatMap { game in
            game.players.compactMap { $0 }.filter { $0 != game.winner }
        })
        let players = (presentation?.players ?? []).filter { losers.contains($0.id) && !$0.isBot }
        let localID = mySeat ?? -1
        if let spectators, spectators.players == players, spectators.localID == localID { return }
        let fresh = TournamentSpectators(players: players, localID: localID)
        fresh.badges = spectators?.badges ?? [:]
        fresh.availability = { [weak self] in
            (self?.canSendCheer ?? false, self?.cheerSecondsRemaining ?? 0)
        }
        fresh.onSend = { [weak self] emoji in self?.sendCheer(emoji) ?? false }
        spectators = fresh
    }

    private func sendCheer(_ emoji: String) -> Bool {
        guard canSendCheer, let seat = mySeat, ReactionBoard.isSingleEmoji(emoji), let channel else { return false }
        lastCheerSent = .now
        let cheer = TournamentCheer(emoji: emoji, seat: seat)
        Task { await channel.send(cheer) }
        expireBadge(seat: seat, emoji: emoji)
        return true
    }

    private func receive(_ cheer: TournamentCheer) {
        guard ReactionBoard.isSingleEmoji(cheer.emoji), cheer.seat != mySeat, let spectators else { return }
        spectators.badges[cheer.seat] = cheer.emoji
        expireBadge(seat: cheer.seat, emoji: cheer.emoji)
    }

    /// 배지를 유지 시간 뒤에 지운다. 그 사이 같은 좌석이 새 반응을 보냈으면 그대로 둔다.
    private func expireBadge(seat: Int, emoji: String) {
        let duration = badgeDuration
        Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard let self, let spectators = self.spectators, spectators.badges[seat] == emoji else { return }
            spectators.badges[seat] = nil
        }
    }
}
