import Testing
import GameCore
@testable import YachtDice

private func cell(_ column: Int, _ row: Int) -> AppleGame.Cell { AppleGame.Cell(column: column, row: row) }

/// 9열 × 14행 판에서 칸을 활성화한다.
private func activate(_ pick: inout AppleCellPick, _ column: Int, _ row: Int, playing: Bool = true) -> AppleCellPick.Step {
    pick.activate(cell(column, row), columns: 9, rows: 14, playing: playing)
}

@Suite("사과 게임 보조 기술 선택")
struct AppleCellPickTests {
    @Test("첫 칸은 시작 칸으로 잡힌다(빈 칸이든 판의 네 모서리든)")
    func 첫_선택() {
        for (column, row) in [(0, 0), (8, 0), (0, 13), (8, 13), (4, 6)] {
            var pick = AppleCellPick()
            #expect(pick.start == nil)
            #expect(activate(&pick, column, row) == .started(cell(column, row)))
            #expect(pick.start == cell(column, row))
        }
    }

    @Test("두 번째 칸은 두 칸을 모서리로 하는 사각형을 만들고 선택을 푼다(네 방향 모두 같은 사각형)",
          arguments: [((2, 3), (5, 7)), ((5, 7), (2, 3)), ((5, 3), (2, 7)), ((2, 7), (5, 3))])
    func 두_번째_선택(first: (Int, Int), second: (Int, Int)) {
        var pick = AppleCellPick()
        _ = activate(&pick, first.0, first.1)
        let want = AppleGame.Rect(cell(2, 3), cell(5, 7))
        #expect(activate(&pick, second.0, second.1) == .completed(want))
        #expect(pick.start == nil)
    }

    @Test("한 줄이나 한 열만 다른 두 칸도 사각형이 된다")
    func 한_줄() {
        var pick = AppleCellPick()
        _ = activate(&pick, 3, 4)
        #expect(activate(&pick, 6, 4) == .completed(AppleGame.Rect(cell(3, 4), cell(6, 4))))
        _ = activate(&pick, 0, 9)
        #expect(activate(&pick, 0, 2) == .completed(AppleGame.Rect(cell(0, 2), cell(0, 9))))
    }

    @Test("같은 칸을 다시 활성화하면 선택을 풀고, 그다음 칸은 다시 시작 칸이 된다")
    func 같은_칸() {
        var pick = AppleCellPick()
        _ = activate(&pick, 1, 1)
        #expect(activate(&pick, 1, 1) == .cancelled)
        #expect(pick.start == nil)
        #expect(activate(&pick, 2, 2) == .started(cell(2, 2)))
    }

    @Test("판 밖 칸은 무시하고 잡아 둔 시작 칸을 그대로 둔다",
          arguments: [(-1, 0), (0, -1), (9, 0), (0, 14), (9, 14), (Int.min, Int.max)])
    func 판_밖(column: Int, row: Int) {
        var empty = AppleCellPick()
        #expect(activate(&empty, column, row) == .ignored)
        #expect(empty.start == nil)
        var pick = AppleCellPick()
        _ = activate(&pick, 4, 4)
        #expect(activate(&pick, column, row) == .ignored)
        #expect(pick.start == cell(4, 4))
    }

    @Test("크기가 0 이하인 판에서는 어떤 칸도 잡지 않는다")
    func 빈_판() {
        var pick = AppleCellPick()
        #expect(pick.activate(cell(0, 0), columns: 0, rows: 0, playing: true) == .ignored)
        #expect(pick.activate(cell(0, 0), columns: -3, rows: 14, playing: true) == .ignored)
        #expect(pick.start == nil)
    }

    @Test("게임이 진행 중이 아니면 아무 일도 없고 잡아 둔 시작 칸도 풀린다")
    func 게임이_끝난_뒤() {
        var pick = AppleCellPick()
        #expect(activate(&pick, 0, 0, playing: false) == .ignored)
        #expect(pick.start == nil)
        _ = activate(&pick, 3, 3)
        #expect(activate(&pick, 5, 5, playing: false) == .ignored)
        #expect(pick.start == nil)
        // 다시 진행 중이면 새로 시작한다(앞 시작 칸으로 사각형을 만들지 않는다).
        #expect(activate(&pick, 5, 5) == .started(cell(5, 5)))
    }

    @Test("reset은 잡아 둔 시작 칸을 푼다")
    func 선택_풀기() {
        var pick = AppleCellPick()
        _ = activate(&pick, 7, 12)
        pick.reset()
        #expect(pick.start == nil)
        #expect(activate(&pick, 1, 2) == .started(cell(1, 2)))
    }

    @Test("칸은 행·열(1부터)과 숫자로, 빈 칸은 빈 칸으로 읽는다")
    func 레이블() {
        #expect(AppleCellPick.label(cell(1, 2), value: 7) == "3행 2열, 7")
        #expect(AppleCellPick.label(cell(1, 2), value: 0) == "3행 2열, 빈 칸")
        #expect(AppleCellPick.label(cell(0, 0), value: 9) == "1행 1열, 9")
        #expect(AppleCellPick.label(cell(8, 13), value: 1) == "14행 9열, 1")
    }
}
