import Foundation
import Testing
@testable import YachtDice

@MainActor
final class RecordingSeatMoneyBackend: SeatMoneyBackend {
    var result: [Int: Int] = [0: 1_250_000, 1: 300_000]
    var fail = false
    var calls: [UUID] = []
    func matchBalances(_ match: UUID) async throws -> [Int: Int] {
        calls.append(match)
        if fail { throw URLError(.notConnectedToInternet) }
        return result
    }
}

@Suite("좌석 보유금") @MainActor
struct SeatMoneyTests {
    private let match = UUID()

    private func until(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test("서버 줄을 좌석 → 돈으로 읽는다")
    func 디코딩() throws {
        let rows = try JSONDecoder().decode([SeatBalance].self, from: Data(#"[{"seat":0,"money":1250000},{"seat":1,"money":300000}]"#.utf8))
        #expect(SeatBalance.table(rows) == [0: 1_250_000, 1: 300_000])
        #expect(SeatBalance.table([]) == [:])
    }

    @Test("판을 열 때 그 판의 id로 한 번 읽는다")
    func 열_때_읽기() async {
        let backend = RecordingSeatMoneyBackend()
        let money = SeatMoney(matchID: match, backend: backend)
        #expect(money.money.isEmpty)
        money.start()
        money.start()
        await until { !money.money.isEmpty }
        #expect(money.money == [0: 1_250_000, 1: 300_000])
        #expect(backend.calls == [match])
    }

    @Test("다시 읽기는 간격 안에 여러 번 불러도 간격이 찰 때 한 번만 서버를 부른다")
    func 간격() async throws {
        let backend = RecordingSeatMoneyBackend()
        let money = SeatMoney(matchID: match, backend: backend, minimumInterval: .milliseconds(80))
        money.start()
        await until { backend.calls.count == 1 }
        backend.result = [0: 1_000_000, 1: 550_000]
        money.refresh(); money.refresh(); money.refresh()
        try await Task.sleep(for: .milliseconds(20))
        #expect(backend.calls.count == 1, "간격 안에 다시 불렀다")
        await until { backend.calls.count == 2 }
        await until { money.money[1] == 550_000 }
        #expect(money.money == [0: 1_000_000, 1: 550_000])
        try await Task.sleep(for: .milliseconds(120))
        #expect(backend.calls.count == 2, "기다리던 읽기가 한 번보다 많다")
        // 간격이 지난 뒤의 다시 읽기는 바로 부른다.
        money.refresh()
        await until { backend.calls.count == 3 }
        #expect(backend.calls.count == 3)
    }

    @Test("읽지 못하면 가진 값을 비우지 않는다")
    func 실패() async throws {
        let backend = RecordingSeatMoneyBackend()
        let money = SeatMoney(matchID: match, backend: backend, minimumInterval: .zero)
        money.start()
        await until { !money.money.isEmpty }
        backend.fail = true
        money.refresh()
        await until { backend.calls.count == 2 }
        try await Task.sleep(for: .milliseconds(20))
        #expect(money.money == [0: 1_250_000, 1: 300_000])
    }

    @Test("차례가 바뀔 때만 다시 읽는다")
    func 차례() async throws {
        let backend = RecordingSeatMoneyBackend()
        let money = SeatMoney(matchID: match, backend: backend, minimumInterval: .zero)
        money.start()
        await until { backend.calls.count == 1 }
        // 처음 알린 차례는 기준일 뿐이다.
        money.noteTurn(0)
        money.noteTurn(0)
        try await Task.sleep(for: .milliseconds(20))
        #expect(backend.calls.count == 1)
        money.noteTurn(1)
        await until { backend.calls.count == 2 }
        #expect(backend.calls.count == 2)
        money.noteTurn(1)
        // 판이 끝나 차례가 없어지는 것도 바뀜이다.
        money.noteTurn(nil)
        await until { backend.calls.count == 3 }
        try await Task.sleep(for: .milliseconds(20))
        #expect(backend.calls.count == 3)
    }

    @Test("판이 끝나면 정산을 기다려 정한 때마다 한 번씩 다시 읽고, 끝남을 여러 번 알려도 한 벌만 읽는다")
    func 끝난_뒤() async throws {
        let backend = RecordingSeatMoneyBackend()
        let money = SeatMoney(matchID: match, backend: backend, minimumInterval: .seconds(60),
                              settleDelays: [.milliseconds(30), .milliseconds(90)])
        money.start()
        await until { backend.calls.count == 1 }
        backend.result = [0: 1_350_000, 1: 200_000]
        money.noteFinished()
        money.noteFinished()
        try await Task.sleep(for: .milliseconds(10))
        #expect(backend.calls.count == 1, "정산을 기다리지 않고 읽었다")
        await until { backend.calls.count == 3 }
        try await Task.sleep(for: .milliseconds(60))
        #expect(backend.calls.count == 3)
        #expect(money.money == [0: 1_350_000, 1: 200_000])
    }

    @Test("판 화면을 떠나면 기다리던 읽기를 접는다")
    func 멈춤() async throws {
        let backend = RecordingSeatMoneyBackend()
        let money = SeatMoney(matchID: match, backend: backend, minimumInterval: .milliseconds(40),
                              settleDelays: [.milliseconds(40)])
        money.start()
        await until { backend.calls.count == 1 }
        money.refresh()
        money.noteFinished()
        money.stop()
        try await Task.sleep(for: .milliseconds(100))
        #expect(backend.calls.count == 1)
    }

    @Test("고정 판의 보유금은 좌석마다 다른 눈에 띄는 값이다")
    func 고정_값() async throws {
        let money = try await FixtureSeatMoneyBackend().matchBalances(match)
        #expect(money.count == 4 && Set(money.values).count == 4 && money[0] == 1_250_000)
    }
}
