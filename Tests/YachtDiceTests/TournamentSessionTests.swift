import Foundation
import Testing
import Observation
@testable import YachtDice

/// 응원을 기록하고, 시험이 받은 응원을 흘려 넣는 채널.
final class FakeCheerChannel: TournamentCheerChannel, @unchecked Sendable {
    private let lock = NSLock()
    private var _sent: [TournamentCheer] = []
    private var _closed = false
    let cheers: AsyncStream<TournamentCheer>
    private let continuation: AsyncStream<TournamentCheer>.Continuation
    init() {
        var c: AsyncStream<TournamentCheer>.Continuation!
        cheers = AsyncStream(bufferingPolicy: .unbounded) { c = $0 }
        continuation = c
    }
    var sent: [TournamentCheer] { lock.withLock { _sent } }
    var closed: Bool { lock.withLock { _closed } }
    func send(_ cheer: TournamentCheer) async { lock.withLock { _sent.append(cheer) } }
    func close() async { lock.withLock { _closed = true }; continuation.finish() }
    func receive(_ cheer: TournamentCheer) { continuation.yield(cheer) }
}

/// 상태를 차례로 준다. 마지막 상태는 그 뒤로도 그대로 준다.
@MainActor
final class FakeTournamentBackend: TournamentBackend {
    var states: [TournamentState]
    var rows: [UUID: MatchRow] = [:]
    let channel = FakeCheerChannel()
    private(set) var stateCalls = 0
    private(set) var openedChannels = 0
    init(_ states: [TournamentState]) { self.states = states }
    func tournamentState(_ id: UUID) async throws -> TournamentState {
        stateCalls += 1
        return states.count > 1 ? states.removeFirst() : states[0]
    }
    func match(_ id: UUID) async throws -> MatchRow {
        guard let row = rows[id] else { throw SupabaseService.ServiceError.roomNotFound }
        return row
    }
    func cheerChannel(_ id: UUID) -> any TournamentCheerChannel { openedChannels += 1; return channel }
}

/// 사람 넷·판돈 1만(상금 4만), 나는 좌석 0, 대진 [2,3,0,1]: 준결승 A = 2 대 3, B = 0 대 1.
enum TournamentFixtures {
    static let me = UUID(uuidString: "00000000-0000-4000-8000-0000000000e0")!
    static let uids = [me] + (1...3).map { UUID(uuidString: String(format: "00000000-0000-4000-8000-0000000000e%d", $0))! }
    static let id = UUID(uuidString: "70000000-0000-4000-8000-000000000001")!
    static let room = UUID(uuidString: "10000000-0000-4000-8000-0000000000f1")!
    static let semiA = UUID(uuidString: "70000000-0000-4000-8000-00000000000a")!
    static let semiB = UUID(uuidString: "70000000-0000-4000-8000-00000000000b")!
    static let final = UUID(uuidString: "70000000-0000-4000-8000-0000000000ff")!

    static func entrants(bots: Set<Int> = []) -> [TournamentEntrant] {
        (0..<4).map { seat in
            bots.contains(seat)
                ? TournamentEntrant(seat: seat, uid: nil, name: "컴퓨터 (보통)", avatarStyle: nil, bot: "normal")
                : TournamentEntrant(seat: seat, uid: uids[seat], name: "사람\(seat)#000\(seat)", avatarStyle: seat + 4, bot: nil)
        }
    }

    static func game(_ players: [Int?], _ match: UUID?, winner: Int? = nil, how: TournamentGame.How? = nil) -> TournamentGame {
        TournamentGame(players: players, match: match, winner: winner, how: how)
    }

    /// 준결승 승자 둘(없으면 진행 중)과 결승 승자로 상태를 만든다.
    static func state(a: Int? = nil, b: Int? = nil, final finalWinner: Int? = nil, stage: TournamentState.Stage? = nil,
                      money: TournamentMoney = .init(state: .held, amount: nil, balanceAfter: nil), bots: Set<Int> = [],
                      stake: Int? = 10000) -> TournamentState {
        let games = [
            game([2, 3], semiA, winner: a, how: a == nil ? nil : .played),
            game([0, 1], semiB, winner: b, how: b == nil ? nil : .played),
            (a != nil && b != nil) ? game([a, b], final, winner: finalWinner, how: finalWinner == nil ? nil : .played)
                                   : game([nil, nil], nil),
        ]
        let resolved = stage ?? (finalWinner != nil ? .finished : (a != nil && b != nil ? .final : .semifinals))
        let humans = 4 - bots.count
        return TournamentState(id: id, roomId: room, game: "archery", stake: stake, pot: (stake ?? 0) * humans, stage: resolved,
                               bracket: [2, 3, 0, 1], entrants: entrants(bots: bots), games: games,
                               champion: resolved == .finished ? finalWinner : nil, money: money)
    }
}

@Suite("토너먼트 세션", .serialized) @MainActor
struct TournamentSessionTests {
    typealias F = TournamentFixtures

    private func session(_ states: [TournamentState], showDraw: Bool = true, initial: Bool = true,
                         cooldown: Duration = .seconds(3), badge: Duration = .milliseconds(150)) -> (TournamentSession, FakeTournamentBackend) {
        // 처음 상태로 연 세션은 그 다음 상태부터 읽는다. 상태가 하나면 그것을 그대로 읽는다.
        let backend = FakeTournamentBackend(initial && states.count > 1 ? Array(states.dropFirst()) : states)
        let session = TournamentSession(id: F.id, game: .archery, localUid: F.me, backend: backend, initial: initial ? states.first : nil,
                                        showDraw: showDraw, pollInterval: .seconds(60), cheerCooldown: cooldown, badgeDuration: badge)
        return (session, backend)
    }

    private func wait(_ timeout: Duration = .seconds(2), _ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + timeout
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(condition())
    }

    @Test func 처음에는_추첨부터_보이고_추첨이_끝나면_내_준결승을_연다() {
        let (session, _) = session([F.state()])
        #expect(session.step == .drawing && session.presentation?.stage == .draw)
        #expect(session.mySeat == 0 && session.isStillIn)
        let p = session.presentation
        #expect(p?.bracket == [2, 3, 0, 1] && p?.pot == 40000 && p?.semifinalWinners == [nil, nil] && p?.champion == nil)
        #expect(p?.players.map(\.id) == [0, 1, 2, 3] && p?.players.filter(\.isMe).map(\.id) == [0])
        #expect(p?.players[1] == TournamentPlayer(id: 1, name: "사람1#0001", avatarStyle: 5, isBot: false, isMe: false))
        session.finishDraw()
        #expect(session.step == .play(F.semiB) && session.presentation?.stage == .semifinals)
    }

    @Test func 준결승을_이기고_다른_준결승이_남았으면_기다린다() async {
        let (session, _) = session([F.state(), F.state(b: 0)], showDraw: false)
        #expect(session.step == .play(F.semiB))
        await session.refresh()
        #expect(session.step == .waiting && session.isStillIn)
        #expect(session.presentation?.semifinalWinners == [nil, 0] && session.presentation?.stage == .semifinals)
    }

    @Test func 준결승에서_지면_이긴_사람을_보이고_결승_보기를_고르면_결승을_관전한다() async {
        let (session, _) = session([F.state(), F.state(b: 1), F.state(a: 2, b: 1)], showDraw: false)
        await session.refresh()
        #expect(session.step == .eliminated(winner: 1) && !session.isStillIn)
        await session.refresh()
        #expect(session.step == .eliminated(winner: 1), "결승 보기를 고르기 전에는 팝업이 남는다")
        session.watchFinal()
        #expect(session.step == .advancing && session.presentation?.stage == .advance)
        session.finishAdvance()
        #expect(session.step == .watching(F.final) && session.presentation?.stage == .final && !session.isStillIn)
    }

    @Test func 결승이_열리기_전에_결승_보기를_고르면_빈_관전으로_기다린다() async {
        let (session, _) = session([F.state(), F.state(b: 1), F.state(a: 2, b: 1)], showDraw: false)
        await session.refresh()
        session.watchFinal()
        #expect(session.step == .watching(nil))
        await session.refresh()
        #expect(session.step == .advancing)
    }

    @Test func 결승이_열리면_진출_연출을_한_번_보인_뒤_결승을_연다() async {
        let (session, _) = session([F.state(b: 0), F.state(a: 3, b: 0)], showDraw: false)
        #expect(session.step == .waiting)
        await session.refresh()
        #expect(session.step == .advancing && session.presentation?.stage == .advance && session.isStillIn)
        session.finishAdvance()
        #expect(session.step == .play(F.final) && session.presentation?.stage == .final)
        await session.refresh()
        #expect(session.step == .play(F.final), "진출 연출이 다시 돌아왔다")
    }

    @Test func 끝나면_우승_단계와_상금을_보인다() {
        let (session, _) = session([F.state(a: 3, b: 0, final: 0, money: .init(state: .settled, amount: 30000, balanceAfter: 1030000))],
                                   showDraw: false)
        #expect(session.step == .finished && !session.isStillIn)
        #expect(session.presentation?.stage == .champion && session.presentation?.champion == 0 && session.presentation?.pot == 40000)
        #expect(session.presentation?.moneyState == .won(40000))
    }

    @Test func 컴퓨터가_우승하면_가장_높이_오른_사람이_돈을_받는다고_보인다() {
        // 사람 0·1·2, 컴퓨터 3: 결승에서 컴퓨터 3이 나(0)를 이기면 상금 3만은 준우승한 내가 받는다.
        let mine = F.state(a: 3, b: 0, final: 3, money: .init(state: .settled, amount: 20000, balanceAfter: 1020000), bots: [3])
        #expect(session([mine], showDraw: false).0.presentation?.moneyState == .paidTo(name: "사람0#0000", amount: 30000, isMe: true))
        // 같은 판을 준결승에서 진 사람이 보면 받은 사람은 남이다.
        let other = TournamentSession(id: F.id, game: .archery, localUid: F.uids[1], backend: FakeTournamentBackend([mine]), initial: mine,
                                      showDraw: false)
        #expect(other.presentation?.moneyState == .paidTo(name: "사람0#0000", amount: 30000, isMe: false))
    }

    @Test func 돈_상태를_화면_모형으로_옮긴다() {
        let done = { (money: TournamentMoney.State, stake: Int?) in
            F.state(a: 3, b: 0, final: 0, money: .init(state: money, amount: nil, balanceAfter: nil), stake: stake)
        }
        #expect(session([done(.noStake, nil)], showDraw: false).0.presentation?.moneyState == TournamentPresentation.MoneyState.none)
        #expect(session([done(.pending, 10000)], showDraw: false).0.presentation?.moneyState == .pending)
        #expect(session([done(.disputed, 10000)], showDraw: false).0.presentation?.moneyState == .refunded(reason: .dispute, amount: 10000))
        // 끝까지 갔는데 돌려받았으면 사람이 모두 같은 순위였다. 무효 토너먼트의 돌려받음과 까닭을 가른다.
        #expect(session([done(.refunded, 10000)], showDraw: false).0.presentation?.moneyState == .refunded(reason: .tie, amount: 10000))
        let void = F.state(stage: .void, money: .init(state: .refunded, amount: nil, balanceAfter: nil))
        #expect(session([void], showDraw: false).0.presentation?.moneyState == .refunded(reason: .void, amount: 10000))
    }

    /// 상태의 대진 판 칸 하나를 바꾼다.
    private func replacing(_ state: TournamentState, game index: Int, with game: TournamentGame,
                           stage: TournamentState.Stage? = nil) -> TournamentState {
        var games = state.games
        games[index] = game
        return TournamentState(id: state.id, roomId: state.roomId, game: state.game, stake: state.stake, pot: state.pot,
                               stage: stage ?? state.stage, bracket: state.bracket, entrants: state.entrants, games: games,
                               champion: state.champion, money: state.money)
    }

    @Test func 둘_다_없어_떨어지면_탈락_안내를_보이고_대진표로_간다() async {
        // 내 준결승 B(0 대 1)가 둘 다 자리에 없어 둘 다 떨어졌다. 준결승 A는 아직 두는 중이다.
        let out = replacing(F.state(), game: 1, with: F.game([0, 1], F.semiB, how: .bothOut))
        let (session, _) = session([F.state(), out], showDraw: false)
        #expect(session.step == .play(F.semiB))
        await session.refresh()
        #expect(session.step == .eliminated(winner: nil) && !session.isStillIn)
        await session.refresh()
        #expect(session.step == .eliminated(winner: nil), "고르기 전에는 안내가 남는다")
        session.watchFinal()
        #expect(session.step == .watching(nil))
        #expect(session.spectators?.players.map(\.id) == [0, 1])
    }

    @Test func 대진_판의_머리띠_문맥을_준다() async {
        let (session, _) = session([F.state(), F.state(b: 1), F.state(a: 2, b: 1)], showDraw: false)
        #expect(session.context(for: F.semiB) == .init(stage: .semifinalB, pot: 40000, spectating: false))
        #expect(session.context(for: F.semiA) == .init(stage: .semifinalA, pot: 40000, spectating: true))
        #expect(session.context(for: UUID()) == nil)
        await session.refresh(); await session.refresh()
        #expect(session.context(for: F.final)?.spectating == true && session.context(for: F.final)?.stage == .final)
    }

    @Test func 관전_반응은_채널로_보내고_받은_반응은_보낸_좌석의_배지로_보인다() async throws {
        let (session, backend) = session([F.state(b: 1)], showDraw: false, badge: .milliseconds(600))
        session.start()
        defer { session.stop() }
        let spectators = try #require(session.spectators)
        #expect(spectators.localID == 0 && spectators.players.map(\.id) == [0])
        spectators.send("👏")
        await wait { backend.channel.sent == [TournamentCheer(emoji: "👏", seat: 0)] }
        // 준결승 A가 끝나 패자가 늘면 배지를 옮겨 새로 만든다.
        backend.states = [F.state(a: 2, b: 1)]
        await session.refresh()
        let moved = try #require(session.spectators)
        #expect(moved.players.map(\.id) == [0, 3] && moved.badges[0] == "👏")
        backend.channel.receive(TournamentCheer(emoji: "🔥", seat: 3))
        await wait { session.spectators?.badges[3] == "🔥" }
        await wait { session.spectators?.badges[3] == nil }
        #expect(backend.openedChannels == 1)
    }

    @Test func 반응은_간격_안에_한_번만_보낸다() async throws {
        let (session, backend) = session([F.state(b: 1)], showDraw: false, cooldown: .milliseconds(400), badge: .seconds(5))
        session.start()
        defer { session.stop() }
        let spectators = try #require(session.spectators)
        #expect(session.canSendCheer && session.cheerSecondsRemaining == 0)
        spectators.send("👏")
        #expect(!session.canSendCheer && session.cheerSecondsRemaining == 1)
        #expect(!spectators.availability().canSend && spectators.availability().secondsRemaining == 1)
        spectators.send("🔥")
        try await Task.sleep(for: .milliseconds(100))
        #expect(backend.channel.sent.map(\.emoji) == ["👏"])
        #expect(spectators.badges[0] == "👏", "보내지 않은 반응이 내 배지로 남았다")
        try await Task.sleep(for: .milliseconds(400))
        #expect(session.canSendCheer && session.cheerSecondsRemaining == 0)
        spectators.send("🔥")
        await wait { backend.channel.sent.map(\.emoji) == ["👏", "🔥"] }
    }

    @Test func 간격에_걸린_응원은_배지를_잠깐도_바꾸지_않는다() async throws {
        let (session, backend) = session([F.state(b: 1)], showDraw: false, badge: .seconds(5))
        session.start()
        defer { session.stop() }
        let spectators = try #require(session.spectators)
        spectators.send("👏")
        await wait { backend.channel.sent.count == 1 }
        let changes = BadgeChangeCount()
        withObservationTracking { _ = spectators.badges[0] } onChange: { changes.record() }
        spectators.send("🔥")
        #expect(changes.count == 0, "거절할 응원을 내 배지에 먼저 썼다")
        #expect(spectators.badges[0] == "👏")
    }

    @Test func 무효_토너먼트는_무효_단계다() {
        var void = F.state(stage: .void, money: .init(state: .refunded, amount: nil, balanceAfter: nil))
        void = TournamentState(id: void.id, roomId: void.roomId, game: void.game, stake: void.stake, pot: void.pot, stage: .void,
                               bracket: void.bracket, entrants: void.entrants,
                               games: [F.game([2, 3], F.semiA, how: .bothOut), F.game([0, 1], F.semiB, how: .bothOut), F.game([nil, nil], nil)],
                               champion: nil, money: void.money)
        let (session, _) = session([void])
        #expect(session.step == .drawing, "추첨은 무효여도 먼저 보인다")
        session.finishDraw()
        #expect(session.step == .void && !session.isStillIn)
    }

    @Test func 이어_열면_추첨을_건너뛴다() {
        let (session, _) = session([F.state()], showDraw: false)
        #expect(session.step == .play(F.semiB))
    }

    @Test func 처음_상태가_없으면_읽어_온_진행_단계를_바로_연다() async {
        let (session, backend) = session([F.state()], initial: false)
        #expect(session.state == nil && session.presentation == nil)
        await session.refresh()
        #expect(backend.stateCalls == 1 && session.step == .play(F.semiB) && session.state == F.state())
    }

    @Test func 다시_읽어_연_토너먼트는_추첨과_진출_연출을_건너뛴다() async {
        for (state, expected) in [
            (F.state(), TournamentSession.Step.play(F.semiB)),
            (F.state(b: 0), .waiting),
            (F.state(a: 3, b: 0), .play(F.final)),
            (F.state(a: 3, b: 0, final: 0), .finished),
            (F.state(stage: .void), .void)
        ] {
            let (session, _) = session([state], initial: false)
            await session.refresh()
            #expect(session.step == expected, "다시 연 현재 단계를 가렸다")
            await session.refresh()
            #expect(session.step == expected)
        }
    }

    @Test func 아직_열린_준결승이_없으면_첫_추첨을_보인다() async {
        var unopened = replacing(F.state(), game: 0, with: F.game([2, 3], nil))
        unopened = replacing(unopened, game: 1, with: F.game([0, 1], nil))
        let (session, _) = session([unopened], initial: false)
        await session.refresh()
        #expect(session.step == .drawing && session.presentation?.stage == .draw)
    }

    @Test func 멈추면_응원_채널을_닫는다() async {
        let (session, backend) = session([F.state(b: 1)], showDraw: false)
        session.start()
        await wait { backend.openedChannels == 1 }
        session.stop()
        await wait { backend.channel.closed }
    }
}

/// 관찰 알림이 몇 번 왔는지 안전하게 기록한다.
private final class BadgeChangeCount: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    var count: Int { lock.withLock { value } }
    func record() { lock.withLock { value += 1 } }
}
