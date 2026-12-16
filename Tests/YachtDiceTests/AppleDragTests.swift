import CoreGraphics
import Testing
import GameCore
@testable import YachtDice

/// 360×560pt 판, 9열 × 14행이면 칸은 40×40pt다.
private let board = CGSize(width: 360, height: 560)

private func drag(_ x: CGFloat, _ y: CGFloat, size: CGSize = board, columns: Int = 9, rows: Int = 14) -> AppleDrag? {
    AppleDrag(size: size, columns: columns, rows: rows, start: CGPoint(x: x, y: y))
}

private func cell(_ column: Int, _ row: Int) -> AppleGame.Cell { AppleGame.Cell(column: column, row: row) }

@Suite("사과 게임 끌기 계산")
struct AppleDragTests {
    @Test("시작 칸은 시작점이 놓인 칸이고 판의 오른쪽·아래 끝도 마지막 칸이다")
    func 시작_칸() throws {
        #expect(try #require(drag(5, 5)).start == cell(0, 0))
        #expect(try #require(drag(40, 0)).start == cell(1, 0))
        #expect(try #require(drag(359, 559)).start == cell(8, 13))
        #expect(try #require(drag(360, 560)).start == cell(8, 13))
        let first = try #require(drag(50, 90))
        #expect(first.current == first.start && first.rect == AppleGame.Rect(cell(1, 2), cell(1, 2)))
    }

    @Test("시작점이 판 밖(네 방향, 음수 좌표)이면 선택을 시작하지 않는다",
          arguments: [CGPoint(x: -1, y: 10), CGPoint(x: 361, y: 10), CGPoint(x: 10, y: -0.5), CGPoint(x: 10, y: 561),
                      CGPoint(x: -20, y: -20), CGPoint(x: CGFloat.nan, y: 10)])
    func 시작점이_판_밖(point: CGPoint) {
        #expect(drag(point.x, point.y) == nil)
    }

    @Test("크기가 0인 판, 열이나 행이 0 이하인 판에서는 선택을 시작하지 않는다",
          arguments: [(CGSize.zero, 9, 14), (CGSize(width: 0, height: 560), 9, 14), (CGSize(width: 360, height: 0), 9, 14),
                      (board, 0, 14), (board, 9, 0), (board, -1, 14), (CGSize(width: -360, height: 560), 9, 14)])
    func 빈_판(size: CGSize, columns: Int, rows: Int) {
        #expect(drag(0, 0, size: size, columns: columns, rows: rows) == nil)
        #expect(drag(10, 10, size: size, columns: columns, rows: rows) == nil)
    }

    @Test("경계 바로 위에서는 지금 칸이 그대로다")
    func 경계_위() throws {
        var d = try #require(drag(50, 50))
        d.move(to: CGPoint(x: 80, y: 80))
        #expect(d.current == cell(1, 1))
    }

    @Test("경계를 3pt 넘지 못하면 그대로이고 3pt 넘으면 옆 칸으로 바뀐다")
    func 삼_pt() throws {
        var d = try #require(drag(50, 50))
        d.move(to: CGPoint(x: 82.9, y: 82.9))
        #expect(d.current == cell(1, 1))
        d.move(to: CGPoint(x: 83, y: 82.9))
        #expect(d.current == cell(2, 1))
        d.move(to: CGPoint(x: 83, y: 83))
        #expect(d.current == cell(2, 2) && d.rect == AppleGame.Rect(cell(1, 1), cell(2, 2)))
        #expect(AppleDrag.threshold == 3)
    }

    @Test("넘어갔다가 되돌아올 때도 경계를 3pt 넘어야 앞 칸으로 돌아간다")
    func 되돌아오기() throws {
        var d = try #require(drag(50, 50))
        d.move(to: CGPoint(x: 85, y: 50))
        #expect(d.current == cell(2, 1))
        d.move(to: CGPoint(x: 78, y: 50))
        #expect(d.current == cell(2, 1))
        d.move(to: CGPoint(x: 77, y: 50))
        #expect(d.current == cell(1, 1))
        d.move(to: CGPoint(x: 50, y: 50))
        #expect(d.current == cell(1, 1) && d.rect == AppleGame.Rect(cell(1, 1), cell(1, 1)))
    }

    @Test("끄는 중에 판 밖으로 나가면 가장 가까운 가장자리 칸으로 본다",
          arguments: [(CGPoint(x: -100, y: 50), 0, 1), (CGPoint(x: 1_000, y: 50), 8, 1), (CGPoint(x: 50, y: -100), 1, 0),
                      (CGPoint(x: 50, y: 1_000), 1, 13), (CGPoint(x: -5, y: -5), 0, 0), (CGPoint(x: 1_000, y: 1_000), 8, 13),
                      (CGPoint(x: -5, y: 1_000), 0, 13), (CGPoint(x: 1_000, y: -5), 8, 0), (CGPoint(x: 361, y: 50), 8, 1)])
    func 판_밖으로(point: CGPoint, column: Int, row: Int) throws {
        var d = try #require(drag(50, 50))
        d.move(to: point)
        #expect(d.current == cell(column, row))
        #expect(d.rect == AppleGame.Rect(cell(1, 1), cell(column, row)))
    }

    @Test("한 번에 여러 칸을 건너뛰면 도착한 곳의 경계 규칙대로 칸을 정한다")
    func 여러_칸_건너뛰기() throws {
        var d = try #require(drag(50, 50))
        d.move(to: CGPoint(x: 300, y: 450))
        #expect(d.current == cell(7, 11))
        d.move(to: CGPoint(x: 41, y: 450))
        #expect(d.current == cell(1, 11))
        d.move(to: CGPoint(x: 281, y: 50))
        #expect(d.current == cell(6, 1))
        d.move(to: CGPoint(x: 78, y: 50))
        #expect(d.current == cell(2, 1))
    }

    @Test("칸이 정사각형이 아니어도 축마다 칸 길이로 계산한다")
    func 직사각형_칸() throws {
        var d = try #require(drag(31, 41, size: CGSize(width: 270, height: 560)))
        #expect(d.start == cell(1, 1))
        d.move(to: CGPoint(x: 62.9, y: 82.9))
        #expect(d.current == cell(1, 1))
        d.move(to: CGPoint(x: 63, y: 83))
        #expect(d.current == cell(2, 2))
    }

    @Test("칸이 아주 작으면 넘어야 할 거리를 칸의 절반으로 줄인다")
    func 작은_칸() throws {
        var d = try #require(drag(1, 1, size: CGSize(width: 18, height: 28)))
        d.move(to: CGPoint(x: 2.5, y: 1))
        #expect(d.current == cell(0, 0))
        d.move(to: CGPoint(x: 3, y: 1))
        #expect(d.current == cell(1, 0))
    }

    @Test("좌표가 숫자가 아니면 지금 칸을 바꾸지 않는다")
    func 숫자가_아닌_좌표() throws {
        var d = try #require(drag(50, 50))
        d.move(to: CGPoint(x: CGFloat.nan, y: 50))
        #expect(d.current == cell(1, 1))
    }
}
