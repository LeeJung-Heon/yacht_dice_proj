import Foundation
import GameCore
import GameBots

extension AppContainer {
    /// UI 테스트 전용(`-fakeAppleOnline`): 운영 서버 없이 Swift 엔진의 가짜 서버(`InMemoryAppleServer`)로 3인 온라인 사과 판을 연다.
    /// 나·하늘·바다가 씨앗 7의 같은 판을 받고, 5초 카운트다운 뒤 시작한다. 하늘과 바다는 가짜 서버 안에서 `AppleBot`(보통)이 1.5초마다
    /// 지우고 막히면 신고한다. 서버는 끝 시각 3초 뒤에 판을 끝내므로(15초마다 도는 `clock_sweep`처럼) 그동안 "기다리는 중"이 보인다.
    /// 판돈은 1만 원이고, 끝나면 3초 동안 "금액 확인 중"을 보인 뒤 서버 정산과 같은 내 돈을 결과에 넣는다.
    /// `-fakeAppleSeconds <초>`는 제한 시간을, `-fakeAppleStartsIn <초>`는 카운트다운을 바꾸고, `-fakeRivalReactions`를 함께 주면
    /// 하늘이 2초 뒤부터 6초마다 이모지를 보낸다. `-fakeAppleLeaveFails`는 첫 나가기를 통신 실패로 만든다.
    func openFakeAppleOnline(arguments: [String] = ProcessInfo.processInfo.arguments) {
        func number(_ flag: String) -> TimeInterval? {
            arguments.firstIndex(of: flag).flatMap { arguments.indices.contains($0 + 1) ? TimeInterval(arguments[$0 + 1]) : nil }
        }
        let seconds = number("-fakeAppleSeconds") ?? TimeInterval(AppleGame.defaultSeconds)
        let stake = 10_000
        let server = InMemoryAppleServer(board: AppleGame.initial(seed: 7), seats: 3,
                                         startsAt: Date().addingTimeInterval(number("-fakeAppleStartsIn") ?? 5), seconds: seconds)
        let (mine, theirs) = InMemoryTurnTransport.pair(uidA: "me", uidB: "rival")
        if arguments.contains("-fakeAppleLeaveFails") { mine.failNextLeaves(1) }
        Task {
            await server.attach(mine, seat: 0)
            let match = AppleOnlineMatch(matchID: UUID(), mySeat: 0, names: ["나", "하늘", "바다"], stake: stake, transport: mine,
                                         backend: await server.backend(seat: 0))
            launchAppleOnline(match)
            let finished = match.onFinished
            match.onFinished = { [weak match] in
                finished?()
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(3))
                    if let match, let snapshot = match.snapshot { match.money = Self.fixtureMoney(snapshot, seat: match.mySeat, stake: stake) }
                }
            }
            Task { await Self.runFakeAppleRivals(server, seats: [1, 2]) }
            if Self.fixtureRivalReactions {
                playFixtureReactions(over: theirs, seat: 1) { [weak match] in match.map { $0.isFinished ? nil : $0.revision } ?? nil }
            }
        }
    }

    /// 가짜 서버 안의 상대들. 시작 뒤 끝 시각까지 1.5초마다 한 수씩 지우고 막히면 신고하며, 끝 시각 3초 뒤에 판을 끝낸다(`apple_tick`).
    private static func runFakeAppleRivals(_ server: InMemoryAppleServer, seats: [Int]) async {
        var random = SplitMix(seed: 11)
        while await server.status == .playing {
            try? await Task.sleep(for: .milliseconds(500))
            let now = Date(), endsAt = await server.endsAt
            if now >= endsAt.addingTimeInterval(3) { await server.tick(); continue }
            guard now >= (await server.startsAt), now < endsAt else { continue }
            try? await Task.sleep(for: .seconds(1))
            for seat in seats {
                let board = await server.boards[seat]
                if let move = AppleBot.move(for: board, level: .normal, using: &random) {
                    _ = try? await server.clear(seat: seat, rect: move)
                } else if !(await server.done[seat]) {
                    _ = try? await server.reportDone(seat: seat)
                }
            }
        }
    }

    /// 서버 정산(`settle_ranked`, 2좌석은 `settle_pay`)과 같은 내 돈. 무효이거나 모두 공동 1등이면 돌려받고, 1등이면 사람 판돈의 합을
    /// 1등 수로 나눈 몫(나머지는 좌석 순서로 1원씩)에서 판돈을 뺀 만큼, 아니면 판돈만큼 잃는다. 내가 먼저 나가 순위가 없으면 판돈을 잃는다.
    static func fixtureMoney(_ snapshot: AppleSnapshot, seat: Int, stake: Int) -> MatchMoney {
        if snapshot.status == .abandoned || snapshot.ending == .void {
            return MatchMoney(state: .refunded, stake: stake, amount: 0, balanceAfter: nil)
        }
        let seats = snapshot.scores.count
        let winners = snapshot.ranks.map { ranks in ranks.indices.filter { ranks[$0] == 1 && !snapshot.left[$0] } } ?? []
        if winners.count == seats { return MatchMoney(state: .refunded, stake: stake, amount: 0, balanceAfter: nil) }
        guard let order = winners.firstIndex(of: seat) else { return MatchMoney(state: .settled, stake: stake, amount: -stake, balanceAfter: nil) }
        let pot = stake * seats
        return MatchMoney(state: .settled, stake: stake, amount: pot / winners.count + (order < pot % winners.count ? 1 : 0) - stake,
                          balanceAfter: nil)
    }
}
