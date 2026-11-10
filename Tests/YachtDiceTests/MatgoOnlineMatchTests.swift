import Foundation
import Testing
import GameCore
@testable import YachtDice

@MainActor
@Suite("온라인 맞고 세션")
struct MatgoOnlineMatchTests {
    private let players = [MatgoSession.Seat(name: "나", avatarStyle: 0, money: 100_000),
                           MatgoSession.Seat(name: "상대", avatarStyle: 1, money: 100_000)]

    /// 손패 읽기를 처음 몇 번 실패시키는 서버 함수(일시적인 망 오류).
    private actor Failures { var left: Int; init(_ n: Int) { left = n }; func take() -> Bool { guard left > 0 else { return false }; left -= 1; return true } }
    private struct FlakyBackend: MatgoBackend {
        let inner: InMemoryMatgoBackend
        let failures: Failures
        func move(match: UUID, revision: Int, move: MatgoWire.Move) async throws -> MatgoSnapshot {
            try await inner.move(match: match, revision: revision, move: move)
        }
        func hand(match: UUID) async throws -> MatgoSnapshot {
            if await failures.take() { throw URLError(.networkConnectionLost) }
            return try await inner.hand(match: match)
        }
    }

    /// 서버 대역과 그 서버를 보는 내 세션(좌석 0). `attach`가 거짓이면 서버가 바뀌어도 세션에 알리지 않는다.
    private func session(_ state: Matgo.State?, needsOpening: Bool = false, attach: Bool = true, failures: Int = 0,
                         poll: Duration = .seconds(30))
        async -> (MatgoOnlineMatch, InMemoryMatgoServer, InMemoryTurnTransport) {
        let server = InMemoryMatgoServer(state: state)
        let (mine, theirs) = InMemoryTurnTransport.pair()
        if attach {
            await server.attach(mine, seat: 0)
            await server.attach(theirs, seat: 1)
        }
        let inner = await server.backend(seat: 0)
        let backend: any MatgoBackend = failures > 0 ? FlakyBackend(inner: inner, failures: Failures(failures)) : inner
        let match = MatgoOnlineMatch(matchID: UUID(), mySeat: 0, players: players, pointValue: 1_000, needsOpening: needsOpening,
                                     transport: mine, backend: backend, pollInterval: poll)
        match.start()
        return (match, server, mine)
    }

    private func until(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private var dealt: Matgo.State { Matgo.initial(Opening(firstSeat: 0, seed: 5)) }

    @Test("내 손패 10장과 상대 손패 장수만 보이고, 내기를 보내면 상태 번호가 오르고 모형이 바뀐다")
    func 손패와_내기() async throws {
        let (match, _, _) = await session(dealt)
        await until { match.model != nil }
        let model = try #require(match.model)
        #expect(model.hand.count == 10 && model.opponentHandCount == 10 && model.isMyTurn)
        #expect(match.hand == dealt.hands[0])
        let card = dealt.hands[0][0]
        await match.send(.play(card, shake: false))
        #expect(match.revision == 2 && !match.hand.contains(card) && match.lastError == nil)
    }

    @Test("선공을 정하면 서버가 나눈 손패를 읽는다")
    func 선공_뒤_손패() async throws {
        let (match, server, _) = await session(nil, needsOpening: true)
        #expect(match.opening != nil && match.model == nil)
        await server.deal(Opening(firstSeat: 0, seed: 9))
        await until { match.model != nil }
        #expect(match.hand == Matgo.initial(Opening(firstSeat: 0, seed: 9)).hands[0])
    }

    @Test("옛 상태 번호로 보낸 수는 오류 없이 최신 상태를 다시 읽는다")
    func staleRevisionRefetches() async throws {
        let (match, server, _) = await session(dealt, attach: false)
        await until { match.model != nil }
        let card = dealt.hands[0][0]
        // 다른 기기가 먼저 같은 수를 보내 서버만 앞섰다.
        _ = try await server.move(seat: 0, revision: 1, move: .play(card, shake: false))
        await match.send(.play(dealt.hands[0][1], shake: false))
        #expect(match.lastError == nil)
        let revision = await server.revision
        let latest = await server.state
        #expect(match.revision == revision && match.hand == latest?.hands[0])
    }

    @Test("고·스톱 물음이 열린 채 서버가 스톱으로 대신 두면 물음이 닫히고 결과가 보인다")
    func substitutedTurnClosesPrompt() async throws {
        var s = Matgo.deal(deck: HwatuCard.allCases, dealer: 0, nagari: 1, rng: 1)
        s.captured[0] = [.m01Gwang, .m03Gwang, .m08Gwang, .m02Yeol, .m04Yeol, .m08Yeol]
        s.phase = .goStop(seat: 0)
        let (match, server, _) = await session(s)
        await until { match.model != nil }
        guard case .goStop = try #require(match.model).prompt else { Issue.record("고·스톱 물음이 없다"); return }
        await server.serverMoves([.stop])
        await until { match.model?.result != nil }
        let model = try #require(match.model)
        #expect(model.prompt == .none && model.result?.winner == 0 && !model.isMyTurn)
    }

    @Test("상태 번호가 여러 칸 뛰어 나가리 다음 판이 오면 그 판의 손패와 배수를 그린다")
    func revisionJumpShowsLatestNagari() async throws {
        let (match, server, _) = await session(dealt)
        await until { match.model != nil }
        var next = Matgo.deal(deck: HwatuCard.allCases.reversed(), dealer: 0, nagari: 2, rng: 3)
        next.events = [.nagari(multiplier: 2)]
        await server.replace(next, revisionJump: 3)
        await until { match.revision == 4 }
        #expect(match.model?.nagariMultiplier == 2 && match.hand == next.hands[0])
    }

    @Test("서버가 시간 초과로 끝내면 이긴 좌석으로 결과를 보이고 끝났다고 알린다")
    func 서버_시간_초과() async throws {
        let (match, _, transport) = await session(dealt)
        await until { match.model != nil }
        var finished = false
        match.onFinished = { finished = true }
        var clock = MatchClock()
        clock.phase = .play
        clock.started = true
        clock.end = .init(reason: .timeout, winner: 1)
        transport.emitClock(ClockUpdate(clock: clock, status: "finished", winnerSeat: 1, serverNow: Date(), endReason: .timeout))
        await until { finished }
        // 시간 초과로 진 사람은 그 판의 최대 금액인 점당 × 100을 낸다.
        #expect(match.serverEnd?.winnerSeat == 1 && match.model?.result?.winner == 1)
        #expect(match.model?.result?.points == 100 && match.model?.result?.totalMultiplier == 1 && match.model?.result?.multipliers == [])
    }

    @Test("온라인 판 모형은 나가면 잃을 돈(쌓인 나가리와 상관없이 점당 × 100)과 상대 접속, 점당을 든다")
    func 온라인_값() async throws {
        var next = Matgo.deal(deck: HwatuCard.allCases, dealer: 0, nagari: 4, rng: 3)
        next.events = []
        let (match, _, _) = await session(next)
        await until { match.model != nil }
        #expect(match.model?.online == MatgoTableModel.Online(leavePenalty: 100_000, opponentPresent: true, pointValue: 1_000))
        #expect(match.model?.online?.leavePenalty == StakeRules.maxHold(for: .matgo, stake: match.pointValue))
        #expect(MatgoFixtureScene.onlineLeave.deal.model.online?.leavePenalty == 100_000)
    }

    @Test("행 갱신이 오지 않아도(위조 방송으로 거르기가 막혀도) 주기적으로 읽어 따라잡는다")
    func 방송_없이_따라잡기() async throws {
        let (match, server, _) = await session(dealt, attach: false, poll: .milliseconds(50))
        await until { match.model != nil }
        let card = dealt.hands[0][0]
        _ = try await server.move(seat: 0, revision: 1, move: .play(card, shake: false))
        await until { match.revision == 2 }
        #expect(match.revision == 2 && !match.hand.contains(card))
    }

    @Test("손패 읽기가 일시적으로 실패해도 다시 읽어 판을 그린다")
    func 읽기_실패_다시_시도() async throws {
        let (match, _, _) = await session(dealt, failures: 2)
        await until { match.model != nil }
        #expect(match.model?.hand.count == 10)
    }

    @Test("스톱 때 받을 돈과 정산 전 결과 돈은 한 판 최대 묶음(점당 × 100)을 넘겨 보이지 않는다")
    func 묶음_한도_표시() async throws {
        var s = Matgo.deal(deck: HwatuCard.allCases, dealer: 0, nagari: 8, rng: 1)
        s.captured[0] = [.m01Gwang, .m03Gwang, .m08Gwang, .m11Gwang, .m12Gwang]
        s.phase = .goStop(seat: 0)
        let (match, server, _) = await session(s)
        await until { match.model != nil }
        guard case .goStop(_, let points, let amount, _) = try #require(match.model).prompt else { Issue.record("고·스톱 물음이 없다"); return }
        #expect(points * 1_000 > 100_000 && amount == 100_000)
        await server.serverMoves([.stop])
        await until { match.model?.result != nil }
        #expect(match.model?.result?.money == nil)
        match.settledMoney = 30_000
        #expect(match.model?.result?.money == 30_000)
    }

    @Test("나가기는 서버의 leave_match를 부른다")
    func 나가기() async throws {
        let (match, _, transport) = await session(dealt)
        await match.leave()
        #expect(transport.leaveCount == 1)
    }
}
