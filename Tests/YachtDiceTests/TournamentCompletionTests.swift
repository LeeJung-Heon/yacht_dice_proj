import Foundation
import Testing
@testable import YachtDice

/// 관전 중인 세션의 종료가 실제 화면 전환으로 이어지는지 검증한다.
@Suite("토너먼트 관전 종료", .serialized) @MainActor
struct TournamentCompletionTests {
    @Test func 관전하던_결승이_끝나면_우승_화면에서_대기실_복귀를_기다린다() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let container = AppContainer(store: MatchStore(directory: directory), arguments: [
            "-resetMatch", "-noGameCenter", "-fakeAccount", "나#0001", "-fakeWallet", "-fakeRoom", "tournament",
            "-fakeTournamentFlow", "eliminated", "-openingNoTimeout"
        ])
        defer { container.leaveTournament(); try? FileManager.default.removeItem(at: directory) }
        let initial = FixtureTournamentBackend.state(.eliminated)
        await container.openTournament(initial.id, game: .archery, initial: initial, showDraw: false)
        let session = try #require(container.tournament)
        session.watchFinal(); session.finishAdvance()
        #expect(await container.openTournamentMatch(FixtureTournamentBackend.finalID, spectating: true))
        guard case .playingArchery(let match) = container.status else { Issue.record("관전 판이 열리지 않았다"); return }
        #expect(match.isSpectating)
        let backend = try #require(container.tournaments as? FixtureTournamentBackend)
        backend.flow = .paidToOther
        await session.refresh()
        #expect(session.step == .finished && session.presentation?.champion == 2)
        guard case .tournament(.archery) = container.status else { Issue.record("우승 화면으로 가지 않았다"); return }
        await session.refresh()
        guard case .tournament(.archery) = container.status else { Issue.record("우승 화면을 자동으로 닫았다"); return }
        container.leaveTournament()
        guard case .room(.archery) = container.status else { Issue.record("대기실로 돌아오지 않았다"); return }
    }
}
