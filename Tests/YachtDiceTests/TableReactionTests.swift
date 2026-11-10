import Foundation
import Testing
import GameCore
@testable import YachtDice

@Suite("맞고·섯다·뱀주사위의 이모티콘") @MainActor
struct TableReactionTests {
    private let man = 10_000

    private func until(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<400 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    // MARK: 맞고

    private func matgo() async -> (MatgoOnlineMatch, InMemoryTurnTransport, InMemoryTurnTransport) {
        let server = InMemoryMatgoServer(state: Matgo.initial(Opening(firstSeat: 0, seed: 5)))
        let (mine, theirs) = InMemoryTurnTransport.pair()
        await server.attach(mine, seat: 0)
        await server.attach(theirs, seat: 1)
        let players = [MatgoSession.Seat(name: "나", avatarStyle: 0, money: nil), MatgoSession.Seat(name: "상대", avatarStyle: 1, money: nil)]
        let match = MatgoOnlineMatch(matchID: UUID(), mySeat: 0, players: players, pointValue: 1_000, needsOpening: false,
                                     transport: mine, backend: await server.backend(seat: 0), pollInterval: .seconds(30))
        return (match, mine, theirs)
    }

    @Test("맞고: 상대 좌석과 반응을 주고받고, 보낸 것은 지금 상태 번호를 싣는다")
    func 맞고_주고받기() async throws {
        let (match, mine, theirs) = await matgo()
        let board = try #require(match.reactions)
        #expect(board.localSeat == 0 && board.remoteSeats == [1] && board.remoteName == "상대")
        match.start()
        await until { match.model != nil }
        await theirs.sendReaction(Reaction(emoji: "👍", eventCount: match.revision))
        await until { board.bursts.contains { $0.seat == 1 } }
        #expect(board.bursts.map(\.emoji) == ["👍"] && board.badges[1]?.emoji == "👍")
        #expect(!match.sendReaction("안녕"))
        #expect(match.sendReaction("🔥"))
        await until { mine.sentReactions.count == 1 }
        #expect(mine.sentReactions == [Reaction(emoji: "🔥", eventCount: match.revision, seat: nil)])
        match.stop()
    }

    @Test("맞고: 판을 접으면 반응을 받지 않는다")
    func 맞고_멈춤() async throws {
        let (match, _, theirs) = await matgo()
        let board = try #require(match.reactions)
        match.start()
        await until { match.model != nil }
        match.stop()
        await theirs.sendReaction(Reaction(emoji: "👍", eventCount: 1))
        try await Task.sleep(for: .milliseconds(60))
        #expect(board.bursts.isEmpty)
    }

    @Test("맞고: 배지는 차례가 넘어가면 사라진다")
    func 맞고_배지() async throws {
        let (match, _, _) = await matgo()
        let board = try #require(match.reactions)
        match.start()
        await until { match.model != nil }
        #expect(match.currentSeat == 0)
        #expect(match.sendReaction("🔥") && board.badges[0]?.emoji == "🔥")
        // 내 차례가 끝날 때까지 둔다(패를 내고, 물음이 뜨면 답한다).
        for _ in 0..<6 where match.currentSeat == 0 {
            switch match.model?.prompt {
            case .chooseFloor(_, let options)?: await match.send(.choose(options[0]))
            case .gukjin?: await match.send(.gukjin(asPi: false))
            case .chongtong?: await match.send(.chongtong(win: false))
            case .goStop?: await match.send(.go)
            default: if let card = match.hand.first { await match.send(.play(card, shake: false)) }
            }
        }
        #expect(match.currentSeat == 1)
        #expect(board.badges[0] == nil)
        match.stop()
    }

    // MARK: 섯다

    private func seotda(house: [Bool] = [false, false]) async -> (SeotdaOnlineMatch, InMemorySeotdaServer, InMemoryTurnTransport, InMemoryTurnTransport) {
        let server = InMemorySeotdaServer(chips: Array(repeating: 30 * man, count: house.count), ante: man, house: house)
        await server.deal(dealer: 0, clockwise: true)
        let (mine, theirs) = InMemoryTurnTransport.pair()
        await server.attach(mine, seat: 0)
        if let other = house.indices.dropFirst().first(where: { !house[$0] }) { await server.attach(theirs, seat: other) }
        let players = house.indices.map { seat in
            SeotdaSession.Seat(name: seat == 0 ? "나" : house[seat] ? "컴퓨터 \(seat)" : "하늘", avatarStyle: seat, isComputer: house[seat])
        }
        let match = SeotdaOnlineMatch(matchID: UUID(), mySeat: 0, players: players, stake: man, held: 30 * man, transport: mine,
                                      backend: await server.backend(seat: 0), groupSeats: nil, needsOpening: false, pollInterval: .seconds(30))
        return (match, server, mine, theirs)
    }

    @Test("섯다: 사람 상대가 없으면 반응이 없고, 있으면 컴퓨터를 뺀 다른 좌석이 원격 좌석이다")
    func 섯다_원격_좌석() async throws {
        let (alone, _, _, _) = await seotda(house: [false, true, true])
        #expect(alone.reactions == nil && !alone.sendReaction("👍"))
        let (match, _, _, _) = await seotda(house: [false, true, false, true])
        let board = try #require(match.reactions)
        #expect(board.localSeat == 0 && board.remoteSeats == [2] && board.name(for: 2) == "하늘")
    }

    @Test("섯다: 배지는 베팅으로 차례가 넘어가도 남고 손이 바뀌면 사라진다")
    func 섯다_배지() async throws {
        let (match, server, mine, _) = await seotda()
        let board = try #require(match.reactions)
        match.start()
        await until { match.model != nil }
        let hand = try #require(match.model?.handNumber)
        #expect(match.sendReaction("🔥") && board.badges[0]?.emoji == "🔥")
        await until { mine.sentReactions.count == 1 }
        #expect(mine.sentReactions.first?.eventCount == 1)
        await match.perform(.bet(.check))
        #expect(match.currentSeat == 1 && match.model?.handNumber == hand)
        #expect(board.badges[0]?.emoji == "🔥", "베팅 한 번에 배지가 사라졌다")
        // 하늘이 다이하면 이 손이 끝나고 다음 손이 나뉜다.
        _ = try await server.move(seat: 1, revision: match.revision, move: .die)
        await until { match.model?.handNumber != hand }
        #expect(match.model?.handNumber != hand)
        #expect(board.badges[0] == nil)
        match.stop()
    }

    @Test("섯다: 받은 반응이 떠오르고, 자리에서 일어난 뒤에는 보내지 못한다")
    func 섯다_일어남() async throws {
        let (match, server, _, theirs) = await seotda()
        let board = try #require(match.reactions)
        match.start()
        await until { match.model != nil }
        await theirs.sendReaction(Reaction(emoji: "😂", eventCount: match.revision))
        await until { !board.bursts.isEmpty }
        #expect(board.bursts.first?.seat == 1)
        await server.leave(seat: 0)
        await until { match.isFinished }
        #expect(board.canSend && !match.sendReaction("👍"))
        match.stop()
    }

    // MARK: 뱀주사위

    /// 처음 굴림들이 더블이 아닌 씨앗.
    private func plainSeed(rolls: Int) -> UInt64 {
        var seed: UInt64 = 1
        while true {
            var r = seed
            if (0..<rolls).allSatisfy({ _ in !Snakes.dice(&r).isDouble }) { return seed }
            seed += 1
        }
    }

    private func snakes(bots: [Bool] = [false, false]) async -> (SnakesOnlineMatch, InMemorySnakesServer, InMemoryTurnTransport, InMemoryTurnTransport) {
        let server = InMemorySnakesServer(map: .gym, players: bots.count, bots: bots, seed: plainSeed(rolls: 12), autoplay: [])
        await server.begin(first: 0, clockwise: true)
        let (mine, theirs) = InMemoryTurnTransport.pair()
        await server.attach(mine, seat: 0)
        if let other = bots.indices.dropFirst().first(where: { !bots[$0] }) { await server.attach(theirs, seat: other) }
        let players = bots.indices.map { seat in
            SnakesSession.Seat(name: seat == 0 ? "나" : bots[seat] ? "컴퓨터 \(seat)" : "하늘", isComputer: bots[seat])
        }
        let match = SnakesOnlineMatch(matchID: UUID(), mySeat: 0, players: players, stake: man, transport: mine,
                                      backend: await server.backend(seat: 0), groupSeats: nil, needsOpening: false, pollInterval: .seconds(30))
        return (match, server, mine, theirs)
    }

    @Test("뱀주사위: 사람 상대가 없으면 반응이 없고, 있으면 컴퓨터를 뺀 다른 좌석이 원격 좌석이다")
    func 뱀주사위_원격_좌석() async throws {
        let (alone, _, _, _) = await snakes(bots: [false, true])
        #expect(alone.reactions == nil && !alone.sendReaction("👍"))
        let (match, _, _, _) = await snakes(bots: [false, true, false])
        let board = try #require(match.reactions)
        #expect(board.localSeat == 0 && board.remoteSeats == [2] && board.name(for: 2) == "하늘")
    }

    @Test("뱀주사위: 반응을 주고받고, 배지는 차례가 넘어가면 사라진다")
    func 뱀주사위_주고받기() async throws {
        let (match, _, mine, theirs) = await snakes()
        let board = try #require(match.reactions)
        match.start()
        await until { match.model != nil }
        await match.perform(.dismissIntro)
        await theirs.sendReaction(Reaction(emoji: "😂", eventCount: match.revision))
        await until { !board.bursts.isEmpty }
        #expect(board.bursts.first?.seat == 1)
        #expect(match.sendReaction("🔥") && board.badges[0]?.emoji == "🔥")
        await until { mine.sentReactions.count == 1 }
        #expect(mine.sentReactions == [Reaction(emoji: "🔥", eventCount: 1, seat: nil)])
        await match.perform(.roll)
        #expect(match.currentSeat == 1)
        #expect(board.badges[0] == nil)
        match.stop()
    }

    @Test("뱀주사위: 판에서 나간 뒤에는 보내지 못한다")
    func 뱀주사위_나간_뒤() async throws {
        let (match, _, mine, _) = await snakes()
        let board = try #require(match.reactions)
        match.start()
        await until { match.model != nil }
        await match.perform(.leave)
        await until { match.isFinished }
        #expect(board.canSend && !match.sendReaction("👍"))
        try await Task.sleep(for: .milliseconds(30))
        #expect(mine.sentReactions.isEmpty)
        match.stop()
    }

    // MARK: 고정 판

    @Test("고정 온라인 판은 -fakeRivalReactions일 때 상대의 반응을 흘려보낸다")
    func 고정_판() async throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "yacht-reaction-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = AppContainer(store: MatchStore(directory: directory), arguments: ["-openingNoTimeout", "-noGameCenter", "-fakeWallet"])
        defer { container.returnToHub() }
        container.openFakeMatgoOnline(rivalReactions: true, firstReaction: .milliseconds(50))
        await until { if case .playingMatgoOnline(let match) = container.status { match.reactions?.bursts.isEmpty == false } else { false } }
        guard case .playingMatgoOnline(let matgo) = container.status else { Issue.record("맞고가 아니다: \(container.status)"); return }
        #expect(matgo.reactions?.bursts.first?.seat == 1)
        container.openFakeSeotdaOnline(rivalReactions: true, firstReaction: .milliseconds(50))
        await until { if case .playingSeotdaOnline(let match) = container.status { match.reactions?.bursts.isEmpty == false } else { false } }
        guard case .playingSeotdaOnline(let seotda) = container.status else { Issue.record("섯다가 아니다: \(container.status)"); return }
        #expect(seotda.reactions?.bursts.first?.seat == 2)
        container.openFakeSnakesOnline(rivalReactions: true, firstReaction: .milliseconds(50))
        await until { if case .playingSnakesOnline(let match) = container.status { match.reactions?.bursts.isEmpty == false } else { false } }
        guard case .playingSnakesOnline(let snakes) = container.status else { Issue.record("뱀주사위가 아니다: \(container.status)"); return }
        #expect(snakes.reactions?.bursts.first?.seat == 2)
    }
}
