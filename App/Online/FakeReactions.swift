import Foundation

extension AppContainer {
    /// 고정 온라인 판(`-fakeMatgoOnline`·`-fakeSeotdaOnline`·`-fakeSnakesOnline`)에서 상대가 이모티콘을 보내는가(`-fakeRivalReactions`).
    static var fixtureRivalReactions: Bool { ProcessInfo.processInfo.arguments.contains("-fakeRivalReactions") }

    /// UI 시험 전용: 상대 쪽 전송으로 이모티콘을 흘려보낸다. 판을 연 지 `first` 뒤에 한 번, 그 뒤 `every`마다 👍·😂·🔥를 돌아가며 보낸다.
    /// `revision`은 지금 판의 상태 번호이고(배지가 그 차례에 남게 한다), nil을 주면(판이 사라졌으면) 멈춘다.
    func playFixtureReactions(over transport: InMemoryTurnTransport, seat: Int? = nil, first: Duration = .seconds(2),
                              every: Duration = .seconds(6), revision: @escaping @MainActor () -> Int?) {
        Task { @MainActor in
            let emojis = ["👍", "😂", "🔥"]
            var sent = 0
            try? await Task.sleep(for: first)
            while let count = revision() {
                await transport.sendReaction(Reaction(emoji: emojis[sent % emojis.count], eventCount: count, seat: seat))
                sent += 1
                try? await Task.sleep(for: every)
            }
        }
    }
}
