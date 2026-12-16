import Foundation
import Testing
import Supabase
import GameCore
@testable import YachtDice

@Suite("온라인 사과 게임 경계")
struct AppleBackendTests {
    private func snapshotJSON(seat: Int = 1, cells: [Int]? = nil, columns: Int = 9, rows: Int = 14, score: Int = 18,
                              scores: String = "[21, 18, 9]", done: String = "[false, false, true]", left: String = "[false, false, false]",
                              status: String = "\"playing\"", ending: String = "null", ranks: String = "null",
                              applied: String? = "true", endsAt: String = "2026-12-17T03:01:35.123456+00:00") -> Data {
        let cells = cells ?? Array(repeating: 3, count: columns * rows)
        let appliedField = applied.map { ", \"applied\": \($0)" } ?? ""
        return Data("""
        {"seat": \(seat), "revision": 42, "status": \(status),
         "board": {"columns": \(columns), "rows": \(rows), "cells": \(cells), "score": \(score)},
         "scores": \(scores), "done": \(done), "left": \(left),
         "startsAt": "2026-12-17T03:00:05.123456+00:00", "endsAt": "\(endsAt)",
         "ending": \(ending), "ranks": \(ranks)\(appliedField)}
        """.utf8)
    }

    private func decode(_ data: Data) throws -> AppleSnapshot { try JSONDecoder().decode(AppleSnapshot.self, from: data) }

    @Test func 설계의_스냅샷을_읽는다() throws {
        var cells = Array(repeating: 5, count: 126)
        cells[1] = 0
        let snapshot = try decode(snapshotJSON(cells: cells))
        #expect(snapshot.seat == 1 && snapshot.revision == 42 && snapshot.status == .playing)
        #expect(snapshot.board.columns == 9 && snapshot.board.rows == 14 && snapshot.board.cells == cells && snapshot.board.score == 18)
        #expect(snapshot.scores == [21, 18, 9] && snapshot.done == [false, false, true] && snapshot.left == [false, false, false])
        #expect(snapshot.ending == nil && snapshot.ranks == nil && snapshot.applied == true)
        #expect(snapshot.endsAt.timeIntervalSince(snapshot.startsAt) == 90)
    }

    @Test func applied가_없는_상태_응답도_읽는다() throws {
        #expect(try decode(snapshotJSON(applied: nil)).applied == nil)
    }

    @Test func 끝난_판의_이유와_순위를_읽는다() throws {
        for ending in ["time", "done", "away", "last", "void"] {
            let snapshot = try decode(snapshotJSON(status: "\"finished\"", ending: "\"\(ending)\"", ranks: "[1, 2, 3]"))
            #expect(snapshot.ending?.rawValue == ending && snapshot.ranks == [1, 2, 3] && snapshot.status == .finished)
        }
        #expect(try decode(snapshotJSON(status: "\"abandoned\"", ending: "\"void\"")).status == .abandoned)
    }

    @Test(arguments: [
        ("칸 수가 크기와 다르다", 9, 14, 125, 18),
        ("칸 값이 9보다 크다", 9, 14, -10, 18),
        ("점수가 음수다", 9, 14, 126, -1),
    ])
    func 판이_틀리면_읽지_않는다(_ name: String, columns: Int, rows: Int, count: Int, score: Int) {
        let cells = count < 0 ? Array(repeating: 10, count: 126) : Array(repeating: 1, count: count)
        #expect(throws: (any Error).self, "\(name)") { try decode(snapshotJSON(cells: cells, columns: columns, rows: rows, score: score)) }
    }

    @Test func 좌석이_맞지_않으면_읽지_않는다() {
        #expect(throws: (any Error).self) { try decode(snapshotJSON(seat: 3)) }
        #expect(throws: (any Error).self) { try decode(snapshotJSON(scores: "[1]", done: "[false]", left: "[false]", applied: nil)) }
        #expect(throws: (any Error).self) { try decode(snapshotJSON(done: "[false, false]")) }
        #expect(throws: (any Error).self) { try decode(snapshotJSON(left: "[false, false, false, false]")) }
        #expect(throws: (any Error).self) { try decode(snapshotJSON(ranks: "[1, 2]")) }
        #expect(throws: (any Error).self) { try decode(snapshotJSON(ranks: "[1, 0, 3]")) }
        #expect(throws: (any Error).self) { try decode(snapshotJSON(scores: "[1, -2, 0]")) }
        #expect(throws: (any Error).self) { try decode(snapshotJSON(status: "\"waiting\"")) }
        #expect(throws: (any Error).self) { try decode(snapshotJSON(ending: "\"timeout\"")) }
        #expect(throws: (any Error).self) { try decode(snapshotJSON(endsAt: "2026-12-17T03:00:05.123456+00:00")) }
        #expect(throws: (any Error).self) { try decode(snapshotJSON(endsAt: "어제")) }
    }

    @Test func 행_방송의_판_기록을_읽는다() throws {
        let log = Data("""
        {"apple": {"rulesVersion": 1, "columns": 9, "rows": 14,
                   "startsAt": "2026-12-17T03:00:05.123456+00:00", "endsAt": "2026-12-17T03:01:35.123456+00:00",
                   "scores": [3, 0, 7], "done": [false, true, false], "left": [false, false, true], "ending": "done"},
         "drops": [{"seat": 2}]}
        """.utf8)
        let wire = try #require(AppleWire.decode(log: log))
        #expect(wire.rulesVersion == 1 && wire.columns == 9 && wire.rows == 14 && wire.scores == [3, 0, 7])
        #expect(wire.done == [false, true, false] && wire.left == [false, false, true] && wire.ending == .done)
        #expect(wire.endsAt.timeIntervalSince(wire.startsAt) == 90)
    }

    @Test func 사과가_없거나_틀린_판_기록은_nil이다() {
        #expect(AppleWire.decode(log: Data("{}".utf8)) == nil)
        #expect(AppleWire.decode(log: Data("{\"snakes\": {}}".utf8)) == nil)
        #expect(AppleWire.decode(log: Data("""
        {"apple": {"rulesVersion": 1, "columns": 9, "rows": 14, "startsAt": "2026-12-17T03:00:05Z", "endsAt": "2026-12-17T03:01:35Z",
                   "scores": [3, 0], "done": [false], "left": [false, false], "ending": null}}
        """.utf8)) == nil)
    }

    @Test func 판_기록은_보낸_모양_그대로_다시_읽힌다() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000.25)
        let wire = AppleWire(columns: 9, rows: 14, startsAt: start, endsAt: start.addingTimeInterval(90), scores: [1, 2],
                             done: [false, true], left: [false, false], ending: .time)
        let data = try JSONEncoder().encode(["apple": wire])
        #expect(AppleWire.decode(log: data) == wire)
    }

    @Test func 서버_오류를_앱_오류로_바꾼다() {
        #expect(SupabaseAppleBackend.mapped(PostgrestError(message: "not a participant")) as? AppleBackendError == .notParticipant)
        let notSignedIn = SupabaseAppleBackend.mapped(PostgrestError(message: "not signed in"))
        #expect(notSignedIn.localizedDescription == SupabaseService.ServiceError.notSignedIn.localizedDescription)
        let funds = SupabaseAppleBackend.mapped(PostgrestError(message: "insufficient funds"))
        #expect(funds.localizedDescription == SupabaseService.ServiceError.insufficientFunds.localizedDescription)
        let network = SupabaseAppleBackend.mapped(URLError(.notConnectedToInternet))
        #expect((network as? URLError)?.code == .notConnectedToInternet)
    }
}

@Suite("사과 게임 가짜 서버")
struct InMemoryAppleServerTests {
    /// 3·7 하나와 1·9 하나만 지울 수 있는 판.
    private let board = AppleGame.State(columns: 4, rows: 1, cells: [3, 7, 1, 9])!
    private var first: AppleGame.Rect { .init(.init(column: 0, row: 0), .init(column: 1, row: 0)) }
    private var second: AppleGame.Rect { .init(.init(column: 2, row: 0), .init(column: 3, row: 0)) }

    @Test func 시작_전과_여유가_지난_뒤의_지우기는_거절하고_여유_안은_받는다() async throws {
        let server = InMemoryAppleServer(board: board, startsAt: Date().addingTimeInterval(5))
        #expect(try await server.clear(seat: 0, rect: first).applied == false)
        await server.move(startsAt: Date().addingTimeInterval(-10), endsAt: Date().addingTimeInterval(-0.5))
        let late = try await server.clear(seat: 0, rect: first)
        #expect(late.applied == true && late.board.score == 2 && late.scores == [2, 0] && late.status == .playing)
        await server.move(startsAt: Date().addingTimeInterval(-10), endsAt: Date().addingTimeInterval(-1.1))
        let after = try await server.clear(seat: 0, rect: second)
        #expect(after.applied == false && after.status == .finished && after.ending == .time && after.ranks == [1, 2])
    }

    @Test func 같은_사각형을_다시_보내면_거절한다() async throws {
        let server = InMemoryAppleServer(board: board, startsAt: Date().addingTimeInterval(-1))
        #expect(try await server.clear(seat: 0, rect: first).applied == true)
        let again = try await server.clear(seat: 0, rect: first)
        #expect(again.applied == false && again.revision == 1 && again.board.score == 2)
    }

    @Test func 모두_신고하면_done으로_끝나고_신고는_한_번만_받는다() async throws {
        let server = InMemoryAppleServer(board: board, startsAt: Date().addingTimeInterval(-1))
        _ = try await server.clear(seat: 1, rect: second)
        #expect(try await server.reportDone(seat: 0).applied == true)
        #expect(try await server.reportDone(seat: 0).applied == false)
        #expect(try await server.clear(seat: 0, rect: first).applied == false)
        let end = try await server.reportDone(seat: 1)
        #expect(end.status == .finished && end.ending == .done && end.ranks == [2, 1] && end.done == [true, true])
    }

    @Test func 시작_전_나가기는_무효다() async {
        let server = InMemoryAppleServer(board: board, startsAt: Date().addingTimeInterval(5))
        await server.leave(seat: 1)
        let snapshot = await server.snapshot(seat: 0)
        #expect(snapshot.status == .abandoned && snapshot.ending == .void && snapshot.ranks == nil && snapshot.left == [false, true])
    }

    @Test func 두_좌석은_시작_뒤_나가면_남은_사람이_이긴다() async {
        let server = InMemoryAppleServer(board: board, startsAt: Date().addingTimeInterval(-1))
        await server.leave(seat: 0)
        let snapshot = await server.snapshot(seat: 1)
        #expect(snapshot.status == .finished && snapshot.ending == .away && snapshot.ranks == [2, 1] && snapshot.left == [false, false])
    }

    @Test func 세_좌석은_나간_사람이_아래에_서고_하나_남으면_last로_끝난다() async throws {
        let server = InMemoryAppleServer(board: board, seats: 3, startsAt: Date().addingTimeInterval(-1))
        _ = try await server.clear(seat: 0, rect: first)
        await server.leave(seat: 1)
        #expect(await server.status == .playing)
        #expect(try await server.clear(seat: 1, rect: first).applied == false)
        await server.leave(seat: 2)
        let snapshot = await server.snapshot(seat: 0)
        #expect(snapshot.status == .finished && snapshot.ending == .last && snapshot.ranks == [1, 3, 2])
    }

    @Test func 남은_사람이_모두_신고했으면_나가기로_done이_된다() async throws {
        let server = InMemoryAppleServer(board: board, seats: 3, startsAt: Date().addingTimeInterval(-1))
        _ = try await server.reportDone(seat: 0)
        _ = try await server.reportDone(seat: 1)
        await server.leave(seat: 2)
        let snapshot = await server.snapshot(seat: 0)
        #expect(snapshot.status == .finished && snapshot.ending == .done && snapshot.ranks == [1, 1, 3])
    }

    @Test func 처리한_뒤_응답을_잃어도_다시_보내면_거절로_돌아온다() async throws {
        let server = InMemoryAppleServer(board: board, startsAt: Date().addingTimeInterval(-1))
        await server.failNext(1, afterApplying: true)
        await #expect(throws: URLError.self) { try await server.clear(seat: 0, rect: first) }
        let retry = try await server.clear(seat: 0, rect: first)
        #expect(retry.applied == false && retry.board.score == 2)
    }

    @Test func 바뀔_때마다_판_기록과_시계를_흘린다() async throws {
        let server = InMemoryAppleServer(board: board, startsAt: Date().addingTimeInterval(-1))
        let (mine, _) = InMemoryTurnTransport.pair()
        await server.attach(mine, seat: 0)
        var updates = mine.incoming.makeAsyncIterator()
        _ = try await server.clear(seat: 1, rect: second)
        let update = try #require(await updates.next())
        let wire = try #require(AppleWire.decode(log: update.log))
        #expect(update.eventCount == 1 && wire.scores == [0, 2] && wire.ending == nil)
        var clocks = mine.clock.makeAsyncIterator()
        let clock = try #require(await clocks.next())
        #expect(clock.clock.actors.isEmpty && clock.clock.deadline != nil && clock.status == "playing" && clock.serverNow != nil)
    }
}
