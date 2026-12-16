import Foundation
import Testing
import GameCore
import YachtBot
@testable import YachtDice

@Suite("사과 게임 혼자 하기 최고 기록")
struct AppleBestScoresTests {
    private func scores() -> AppleBestScores {
        AppleBestScores(defaults: UserDefaults(suiteName: "apple.best.\(UUID().uuidString)")!)
    }

    @Test("저장 키에 열·행·초가 들어간다")
    func 저장_키() {
        #expect(AppleBestScores.key(columns: 9, rows: 14, seconds: 90) == "apple.best.9x14.90s")
        #expect(AppleBestScores.key(columns: 10, rows: 8, seconds: 120) == "apple.best.10x8.120s")
    }

    @Test("저장값이 없으면 첫 판의 점수가 새 기록이다")
    func 첫_판() {
        let best = scores()
        #expect(best.best(columns: 9, rows: 14, seconds: 90) == nil)
        #expect(best.record(42, columns: 9, rows: 14, seconds: 90) == AppleBestRecord(score: 42, isNew: true))
        #expect(best.best(columns: 9, rows: 14, seconds: 90) == 42)
        #expect(best.defaults.integer(forKey: "apple.best.9x14.90s") == 42)
    }

    @Test("더 높은 점수만 새 기록이고 같거나 낮은 점수는 기록을 그대로 둔다")
    func 높은_같은_낮은_점수() {
        let best = scores()
        _ = best.record(50, columns: 9, rows: 14, seconds: 90)
        #expect(best.record(51, columns: 9, rows: 14, seconds: 90) == AppleBestRecord(score: 51, isNew: true))
        #expect(best.record(51, columns: 9, rows: 14, seconds: 90) == AppleBestRecord(score: 51, isNew: false))
        #expect(best.record(12, columns: 9, rows: 14, seconds: 90) == AppleBestRecord(score: 51, isNew: false))
        #expect(best.best(columns: 9, rows: 14, seconds: 90) == 51)
    }

    @Test("0점은 기록으로 남기지 않는다(기록이 있으면 그 기록을 돌려준다)")
    func 영_점() {
        let best = scores()
        #expect(best.record(0, columns: 9, rows: 14, seconds: 90) == nil)
        #expect(best.best(columns: 9, rows: 14, seconds: 90) == nil)
        _ = best.record(7, columns: 9, rows: 14, seconds: 90)
        #expect(best.record(0, columns: 9, rows: 14, seconds: 90) == AppleBestRecord(score: 7, isNew: false))
    }

    @Test("판 크기나 제한 시간이 다르면 기록을 따로 센다")
    func 판_크기와_시간() {
        let best = scores()
        _ = best.record(80, columns: 9, rows: 14, seconds: 90)
        #expect(best.best(columns: 9, rows: 14, seconds: 60) == nil)
        #expect(best.best(columns: 10, rows: 14, seconds: 90) == nil)
        #expect(best.best(columns: 9, rows: 15, seconds: 90) == nil)
        #expect(best.record(30, columns: 9, rows: 14, seconds: 60) == AppleBestRecord(score: 30, isNew: true))
        #expect(best.best(columns: 9, rows: 14, seconds: 90) == 80 && best.best(columns: 9, rows: 14, seconds: 60) == 30)
    }
}

/// 앱 컨테이너가 끝난 혼자 하기 판만 최고 기록에 남기는 흐름. 6×5 판·120초라 기본 판(9×14·90초)의 기록과 키가 다르다.
@MainActor
@Suite("사과 게임 혼자 하기 기록 연결", .serialized)
struct AppleSoloRecordTests {
    @MainActor private final class Clock { var date = Date(timeIntervalSince1970: 1_000_000) }
    private let clock = Clock()
    private static let key = AppleBestScores.key(columns: 6, rows: 5, seconds: 120)

    private func makeContainer() throws -> (AppContainer, URL) {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "apple-best-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let container = AppContainer(store: MatchStore(directory: directory), arguments: ["-noGameCenter", "-noPush", "-fakeWallet"],
                                     missionBackend: RecordingMissionBackend(),
                                     missionDefaults: UserDefaults(suiteName: "apple.best.\(UUID().uuidString)")!)
        container.appleBestScores.defaults.removeObject(forKey: Self.key)
        container.appleBestScores.defaults.removeObject(forKey: AppleBestScores.key(columns: 2, rows: 1, seconds: 120))
        return (container, directory)
    }

    private func match(_ computers: [BotDifficulty] = [], seed: UInt64 = 7, columns: Int = 6, rows: Int = 5) -> AppleLocalMatch {
        let clock = clock
        return AppleLocalMatch(computers: computers, seed: seed, columns: columns, rows: rows, seconds: 120,
                               now: { clock.date }, computerDelay: { _ in .seconds(3600) })
    }

    private func timeUp(_ match: AppleLocalMatch) {
        clock.date = clock.date.addingTimeInterval(match.seconds + 1)
        let corner = AppleGame.Cell(column: 0, row: 0)
        _ = match.play(AppleGame.Rect(corner, corner))
    }

    private func stored(_ container: AppContainer) -> Int? { container.appleBestScores.best(columns: 6, rows: 5, seconds: 120) }

    @Test("저장값이 없을 때 끝난 첫 판은 새 기록이고, 다음 판은 높으면 새 기록·같거나 낮으면 아니다")
    func 첫_판과_다음_판() async throws {
        let (container, directory) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let first = match()
        container.launchApple(first)
        #expect(first.play(try #require(AppleGame.validMoves(in: first.boards[0]).first)))
        let score = first.scores[0]
        timeUp(first)
        #expect(first.bestRecord == AppleBestRecord(score: score, isNew: true) && stored(container) == score)

        // 같은 판을 아무것도 지우지 않고 끝내면(더 낮은 0점) 기록은 그대로이고 새 기록이 아니다.
        let lower = match()
        container.launchApple(lower)
        timeUp(lower)
        #expect(lower.bestRecord == AppleBestRecord(score: score, isNew: false) && stored(container) == score)

        // 같은 수를 두면 같은 점수라 새 기록이 아니다.
        let same = match()
        container.launchApple(same)
        #expect(same.play(try #require(AppleGame.validMoves(in: same.boards[0]).first)))
        timeUp(same)
        #expect(same.bestRecord == AppleBestRecord(score: score, isNew: false))

        // 수를 하나 더 두면 더 높아 새 기록이다.
        let higher = match()
        container.launchApple(higher)
        for _ in 0..<2 { #expect(higher.play(try #require(AppleGame.validMoves(in: higher.boards[0]).first))) }
        timeUp(higher)
        #expect(higher.bestRecord?.isNew == true && stored(container) == higher.scores[0] && higher.scores[0] > score)
    }

    @Test("저장값이 없을 때 0점으로 끝난 판은 기록하지 않는다")
    func 영_점() async throws {
        let (container, directory) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let m = match()
        container.launchApple(m)
        timeUp(m)
        #expect(m.phase == .finished(.timeUp) && m.bestRecord == nil && stored(container) == nil)
    }

    @Test("더 지울 수 없어 일찍 끝난 판도 기록한다")
    func 더_지울_수_없음() async throws {
        let (container, directory) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        var seed: UInt64 = 0
        while AppleGame.initial(seed: seed, columns: 2, rows: 1).cells.reduce(0, +) != AppleGame.target { seed += 1 }
        let m = match(seed: seed, columns: 2, rows: 1)
        container.launchApple(m)
        #expect(m.play(try #require(AppleGame.validMoves(in: m.boards[0]).first)))
        #expect(m.phase == .finished(.noMoves) && m.bestRecord == AppleBestRecord(score: 2, isNew: true))
        #expect(container.appleBestScores.best(columns: 2, rows: 1, seconds: 120) == 2 && stored(container) == nil)
    }

    @Test("도중에 나간 판과 컴퓨터 대전은 기록하지 않는다")
    func 나간_판과_컴퓨터_대전() async throws {
        let (container, directory) = try makeContainer()
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        let left = match()
        container.launchApple(left)
        #expect(left.play(try #require(AppleGame.validMoves(in: left.boards[0]).first)))
        container.returnToMenu()
        timeUp(left)
        #expect(left.phase == .playing && left.bestRecord == nil && stored(container) == nil)

        let versus = match([.easy])
        container.launchApple(versus)
        #expect(versus.play(try #require(AppleGame.validMoves(in: versus.boards[0]).first)))
        timeUp(versus)
        #expect(versus.phase == .finished(.timeUp) && versus.bestRecord == nil && stored(container) == nil)
    }

    @Test("메뉴는 기본 판·기본 제한 시간의 기록만 읽는다")
    func 메뉴_기록() throws {
        let (container, directory) = try makeContainer()
        defer { try? FileManager.default.removeItem(at: directory) }
        let key = AppleBestScores.key(columns: AppleGame.defaultColumns, rows: AppleGame.defaultRows, seconds: AppleGame.defaultSeconds)
        let defaults = container.appleBestScores.defaults
        let saved = defaults.object(forKey: key)
        defer { if let saved { defaults.set(saved, forKey: key) } else { defaults.removeObject(forKey: key) } }
        defaults.removeObject(forKey: key)
        _ = container.appleBestScores.record(55, columns: 6, rows: 5, seconds: 120)
        #expect(container.appleSoloBest == nil)
        _ = container.appleBestScores.record(31, columns: AppleGame.defaultColumns, rows: AppleGame.defaultRows,
                                             seconds: AppleGame.defaultSeconds)
        #expect(container.appleSoloBest == 31)
    }
}
