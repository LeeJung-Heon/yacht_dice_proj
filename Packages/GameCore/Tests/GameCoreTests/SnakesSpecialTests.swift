import Testing
@testable import GameCore

@Suite("뱀주사위 맵별 규칙")
struct SnakesSpecialTests {
    @Test("빙판에 멈추면 끝까지 미끄러지고 끝의 길을 탄다")
    func 빙판에_멈추면_끝까지_미끄러지고_끝의_길을_탄다() {
        let s = Snakes.apply(snakesDice(1, 2), to: snakesTable(.ice, positions: [24, 1]))
        #expect(Array(s.events.prefix(4)) == [.rolled(seat: 0, dice: snakesDice(1, 2)), .walked(seat: 0, path: [25, 26, 27]),
                                               .iceSlid(seat: 0, path: [28, 29]), .descended(seat: 0, from: 29, to: 10)])
        #expect(s.positions[0] == 10)
    }

    @Test("빙판 끝에 멈추면 더 가지 않는다")
    func 빙판_끝에_멈추면_더_가지_않는다() {
        let a = Snakes.apply(snakesDice(1, 2), to: snakesTable(.ice, positions: [51, 1]))
        #expect(a.positions[0] == 54 && !a.events.contains { if case .iceSlid = $0 { true } else { false } })
        let b = Snakes.apply(snakesDice(1, 2), to: snakesTable(.ice, positions: [26, 1]))
        #expect(!b.events.contains { if case .iceSlid = $0 { true } else { false } } && b.events.contains(.descended(seat: 0, from: 29, to: 10)))
        let c = Snakes.apply(snakesDice(1, 3), to: snakesTable(.ice, positions: [81, 1]))
        #expect(c.events.contains(.iceSlid(seat: 0, path: [86])) && c.positions[0] == 86)
    }

    @Test("세 바퀴마다 파도가 물 구역을 민다")
    func 세_바퀴마다_파도가_물_구역을_민다() {
        let s = Snakes.apply(snakesDice(2, 3), to: snakesTable(.pool, players: 4, positions: [24, 39, 68, 45], turn: 3, rounds: 2))
        let pushes = [Snakes.Push(seat: 0, from: 24, to: 23), Snakes.Push(seat: 1, from: 39, to: 38), Snakes.Push(seat: 2, from: 68, to: 67)]
        #expect(Array(s.events.suffix(3)) == [.roundEnded(round: 3), .wave(pushes: pushes), .turn(seat: 0)])
        #expect(s.positions == [23, 38, 67, 50] && s.rounds == 3)
    }

    @Test("파도로 밀린 칸의 길은 타지 않는다")
    func 파도로_밀린_칸의_길은_타지_않는다() {
        let s = Snakes.apply(snakesDice(1, 2), to: snakesTable(.pool, players: 3, positions: [29, 72, 60], turn: 2, rounds: 2))
        #expect(s.positions == [28, 71, 62])
        #expect(!s.events.contains { if case .descended = $0 { true } else if case .climbed = $0 { true } else { false } })
    }

    @Test("파도는 물 밖으로도 한 칸 민다")
    func 파도는_물_밖으로도_한_칸_민다() {
        let s = Snakes.apply(snakesDice(1, 2), to: snakesTable(.pool, positions: [21, 58], turn: 1, rounds: 2))
        #expect(s.positions == [20, 60])
    }

    @Test("더블의 추가 굴림은 바퀴를 늘리지 않는다")
    func 더블의_추가_굴림은_바퀴를_늘리지_않는다() {
        var s = Snakes.apply(snakesDice(2, 2), to: snakesTable(turn: 1))
        #expect(s.rounds == 0 && s.turn == 1)
        s = Snakes.apply(snakesDice(1, 2), to: s)
        #expect(s.rounds == 1 && s.events.contains(.roundEnded(round: 1)))
    }

    @Test("이긴 차례에는 파도가 없다")
    func 이긴_차례에는_파도가_없다() {
        let s = Snakes.apply(snakesDice(2, 2), to: snakesTable(.pool, positions: [30, 96], turn: 1, rounds: 2))
        #expect(s.events == [.rolled(seat: 1, dice: snakesDice(2, 2)), .walked(seat: 1, path: [97, 98, 99, 100]), .won(seat: 1)])
        #expect(s.positions == [30, 100])
    }

    @Test("파도까지 남은 바퀴")
    func 파도까지_남은_바퀴() {
        var s = snakesTable(.pool)
        #expect(Snakes.wavesIn(s) == 3)
        s.rounds = 1; #expect(Snakes.wavesIn(s) == 2)
        s.rounds = 2; #expect(Snakes.wavesIn(s) == 1)
        s.rounds = 3; #expect(Snakes.wavesIn(s) == 3)
        #expect(Snakes.wavesIn(snakesTable(.gym)) == nil)
    }

    @Test("짝수 합으로 컨베이어에 멈추면 두 칸 더 간다")
    func 짝수_합으로_컨베이어에_멈추면_두_칸() {
        let even = Snakes.apply(snakesDice(1, 3), to: snakesTable(.workshop, positions: [28, 1]))
        #expect(even.events.contains(.conveyed(seat: 0, path: [33, 34])) && even.positions[0] == 34)
        let odd = Snakes.apply(snakesDice(1, 2), to: snakesTable(.workshop, positions: [29, 1]))
        #expect(odd.positions[0] == 32 && !odd.events.contains { if case .conveyed = $0 { true } else { false } })
    }

    @Test("컨베이어로 간 칸의 길은 타지 않는다")
    func 컨베이어로_간_칸의_길은_타지_않는다() {
        let s = Snakes.apply(snakesDice(2, 2), to: snakesTable(.workshop, positions: [52, 1]))
        #expect(s.events == [.rolled(seat: 0, dice: snakesDice(2, 2)), .walked(seat: 0, path: [53, 54, 55, 56]),
                             .conveyed(seat: 0, path: [57, 58]), .double(seat: 0)])
        #expect(s.positions[0] == 58)
    }

    @Test("홀수 합으로 분화구에 멈추면 한 칸 뒤로 간다")
    func 홀수_합으로_분화구에_멈추면_한_칸_뒤() {
        let odd = Snakes.apply(snakesDice(1, 2), to: snakesTable(.moon, positions: [30, 1]))
        #expect(odd.events.contains(.cratered(seat: 0, from: 33, to: 32)) && odd.positions[0] == 32)
        let even = Snakes.apply(snakesDice(2, 2), to: snakesTable(.moon, positions: [29, 1]))
        #expect(even.positions[0] == 33 && !even.events.contains { if case .cratered = $0 { true } else { false } })
    }

    @Test("길로 도착한 분화구에는 규칙이 없다")
    func 길로_도착한_분화구에는_규칙이_없다() {
        let s = Snakes.apply(snakesDice(2, 3), to: snakesTable(.moon, positions: [8, 1]))
        #expect(s.events.contains(.climbed(seat: 0, from: 13, to: 33)) && s.positions[0] == 33)
        #expect(!s.events.contains { if case .cratered = $0 { true } else { false } })
    }

    @Test("정글짐에는 특수 규칙이 없다")
    func 정글짐에는_특수_규칙이_없다() {
        #expect(Snakes.apply(snakesDice(1, 3), to: snakesTable(.gym, positions: [28, 1])).positions[0] == 32)
    }
}
