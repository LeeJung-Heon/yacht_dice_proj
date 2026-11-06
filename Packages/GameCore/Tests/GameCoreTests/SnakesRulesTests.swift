import Testing
@testable import GameCore

@Suite("뱀주사위 공통 규칙")
struct SnakesRulesTests {
    @Test("두 눈의 합만큼 가고 차례가 넘어간다")
    func 두_눈의_합만큼_가고_차례가_넘어간다() {
        let s = Snakes.apply(snakesDice(1, 3), to: snakesTable())
        #expect(s.events == [.rolled(seat: 0, dice: snakesDice(1, 3)), .walked(seat: 0, path: [2, 3, 4, 5]), .turn(seat: 1)])
        #expect(s.positions == [5, 1] && s.turn == 1 && s.rolls == 1 && s.dice == snakesDice(1, 3))
    }

    @Test("바퀴는 차례 순서의 마지막 사람이 마쳐야 센다")
    func 바퀴는_차례_순서의_마지막_사람이_마쳐야_센다() {
        var s = snakesTable(players: 3, first: 1, clockwise: false)
        #expect(Snakes.order(s) == [1, 0, 2])
        s = Snakes.apply(snakesDice(1, 2), to: s)
        #expect(s.turn == 0 && !s.events.contains(.roundEnded(round: 1)))
        s = Snakes.apply(snakesDice(1, 2), to: s)
        #expect(s.turn == 2 && !s.events.contains(.roundEnded(round: 1)))
        s = Snakes.apply(snakesDice(1, 3), to: s)
        #expect(s.turn == 1 && s.rounds == 1 && s.events.contains(.roundEnded(round: 1)))
    }

    @Test("더블이면 같은 사람이 한 번 더 굴린다")
    func 더블이면_같은_사람이_한_번_더() {
        let s = Snakes.apply(snakesDice(2, 2), to: snakesTable())
        #expect(s.events.last == .double(seat: 0) && s.turn == 0 && s.rounds == 0)
    }

    @Test("더블이 연달아 나와도 상한 없이 굴린다")
    func 더블이_연달아_나와도_상한_없이_굴린다() {
        var s = snakesTable()
        for _ in 0..<5 { s = Snakes.apply(snakesDice(1, 1), to: s) }
        #expect(s.turn == 0 && s.positions[0] == 11 && s.rolls == 5)
    }

    @Test("넘치면 되돌아오고 지나간 100은 이김이 아니다")
    func 넘치면_되돌아오고_지나간_100은_이김이_아니다() {
        let s = Snakes.apply(snakesDice(1, 2), to: snakesTable(positions: [99, 1]))
        #expect(s.events.contains(.walked(seat: 0, path: [100, 99, 98])) && s.events.contains(.bounced(seat: 0)))
        #expect(s.positions[0] == 98 && s.winner == nil && s.turn == 1)
    }

    @Test("정확히 100이면 이기고 더블이어도 끝난다")
    func 정확히_100이면_이기고_더블이어도_끝난다() {
        let s = Snakes.apply(snakesDice(1, 1), to: snakesTable(positions: [98, 1]))
        #expect(s.events == [.rolled(seat: 0, dice: snakesDice(1, 1)), .walked(seat: 0, path: [99, 100]), .won(seat: 0)])
        #expect(s.winner == 0 && s.turn == nil && Snakes.winner(s) == 0)
        #expect(Snakes.apply(snakesDice(3, 4), to: s) == s)
    }

    @Test("오르는 길과 내려가는 길")
    func 오르는_길과_내려가는_길() {
        let up = Snakes.apply(snakesDice(2, 3), to: snakesTable())
        #expect(up.events.contains(.climbed(seat: 0, from: 6, to: 27)) && up.positions[0] == 27)
        let down = Snakes.apply(snakesDice(2, 3), to: snakesTable(positions: [25, 1]))
        #expect(down.events.contains(.descended(seat: 0, from: 30, to: 9)) && down.positions[0] == 9)
    }

    @Test("되돌아와 멈춘 칸의 길도 탄다")
    func 되돌아와_멈춘_칸의_길도_탄다() {
        let s = Snakes.apply(snakesDice(3, 4), to: snakesTable(.pool, positions: [95, 1]))
        let bounced = s.events.firstIndex(of: .bounced(seat: 0)), descended = s.events.firstIndex(of: .descended(seat: 0, from: 98, to: 75))
        #expect(bounced != nil && descended != nil && bounced! < descended!)
        #expect(s.positions[0] == 75)
    }

    @Test("한 칸에 여러 말이 함께 선다")
    func 한_칸에_여러_말이_함께_선다() {
        let s = Snakes.apply(snakesDice(1, 3), to: snakesTable(players: 3, positions: [1, 5, 5]))
        #expect(s.events.contains(.stacked(cell: 5, seats: [0, 1, 2])) && s.positions == [5, 5, 5])
    }
}
