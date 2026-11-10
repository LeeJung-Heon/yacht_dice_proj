import Foundation
import Testing
@testable import GameCore

/// 20b 온라인 규칙: 집(컴퓨터) 좌석 정산, 나가기, 대신 고르기, 공개 순서.
@Suite("섯다 온라인 규칙")
struct SeotdaOnlineRulesTests {
    private let man = 10_000

    private func play(_ state: Seotda.State, _ moves: Seotda.Move...) -> Seotda.State {
        moves.reduce(state) { s, m in
            #expect(Seotda.legalMoves(s).contains(m), "\(m)는 좌석 \(String(describing: Seotda.currentSeat(s)))에게 합법이어야 한다")
            return Seotda.apply(m, to: s)
        }
    }

    /// 선 0, 시계 방향, 사람 0·1과 집 2. 첫 바퀴 0 따당·1 콜·2 콜, 둘째 바퀴 모두 체크로 공개하면 각자 3만 원을 냈다.
    private func houseHand(_ prefix: [HwatuCard]) -> Seotda.State {
        let s = Seotda.start(chips: [20 * man, 20 * man, 20 * man], ante: man, dealer: 0, clockwise: true,
                             deck: seotdaDeck(prefix), house: [false, false, true])
        return play(s, .ttadang, .call, .call, .check, .check, .check)
    }

    @Test("사람이 이기면 사람들이 낸 돈만 받고 컴퓨터가 낸 칩은 사라진다")
    func 사람이_이기면_사람_몫만_받고_컴퓨터_칩은_사라진다() {
        let s = houseHand([.m10Yeol, .m02Yeol, .m03Hongdan, .m10Cheongdan, .m07Chodan, .m05Chodan])
        let won = s.events.firstIndex(of: .won(seat: 0, pot: 6 * man))
        let vanished = s.events.firstIndex(of: .vanished(amount: 3 * man))
        #expect(won != nil && vanished != nil && won! < vanished!)
        // 다음 판 앤티까지 낸 뒤: 0은 20 − 3 + 6 − 1, 1과 집은 20 − 3 − 1이다.
        #expect(s.chips == [22 * man, 16 * man, 16 * man])
        #expect(s.pot == 3 * man)
    }

    @Test("컴퓨터가 이기면 사람마다 그 판에 낸 돈을 돌려받는다")
    func 컴퓨터가_이기면_사람마다_낸_돈을_돌려받는다() {
        let s = houseHand([.m03Hongdan, .m02Yeol, .m10Yeol, .m05Chodan, .m07Chodan, .m10Cheongdan])
        let refunds = s.events.compactMap { if case .refunded(let seat, let amount) = $0 { (seat, amount) } else { nil } }
        #expect(refunds.map(\.0) == [0, 1] && refunds.allSatisfy { $0.1 == 3 * man })
        #expect(s.events.contains(.won(seat: 2, pot: 3 * man)))
        #expect(!s.events.contains { if case .vanished = $0 { true } else { false } })
        // 사람은 그 판을 시작할 때(앤티 뒤 19만 원)와 같고, 집은 사람 몫 없이 자기 칩만 되찾는다.
        #expect(s.chips == [19 * man, 19 * man, 19 * man])
    }

    @Test("집 좌석이 낀 무작위 판에서 판이 시작할 때마다 사람 좌석의 칩과 낸 돈의 합이 처음과 같다")
    func 집_좌석이_낀_무작위_판의_사람_칩_합() {
        for seed in UInt64(1)...300 {
            var rng = seed &* 0x9E37_79B9_7F4A_7C15
            let players = 2 + Int(Seotda.next(&rng) % 3)
            var house = (0..<players).map { _ in Seotda.next(&rng) % 2 == 0 }
            house[0] = false; house[1] = false
            let chips = (0..<players).map { _ in (5 + Int(Seotda.next(&rng) % 16)) * man }
            var s = Seotda.start(chips: chips, ante: man, dealer: Int(Seotda.next(&rng) % UInt64(players)),
                                 clockwise: Seotda.next(&rng) % 2 == 0, seed: seed, house: house)
            let humans = (0..<players).filter { !house[$0] }
            let total = humans.map { chips[$0] }.reduce(0, +)
            func humanSum() -> Int { humans.map { s.chips[$0] + s.bets[$0] }.reduce(0, +) }
            var moves = 0
            while Seotda.currentSeat(s) != nil, moves < 20_000 {
                if s.events.contains(where: { if case .ante = $0 { true } else { false } }) {
                    #expect(humanSum() == total, "씨앗 \(seed)")
                    #expect(humans.filter { s.seated[$0] }.count >= 2, "씨앗 \(seed): 사람이 둘 이상일 때만 판을 연다")
                }
                let legal = Seotda.legalMoves(s)
                s = Seotda.apply(legal[Int(Seotda.next(&rng) % UInt64(legal.count))], to: s)
                moves += 1
            }
            #expect(Seotda.currentSeat(s) == nil, "씨앗 \(seed): 경기가 끝난다")
            #expect(humans.filter { s.seated[$0] }.count <= 1, "씨앗 \(seed): 사람이 하나 이하로 남으면 끝난다")
            #expect(humans.map { s.chips[$0] }.reduce(0, +) == total, "씨앗 \(seed)")
        }
    }

    private func three() -> Seotda.State {
        Seotda.start(chips: [20 * man, 20 * man, 20 * man], ante: man, dealer: 0, clockwise: true,
                     deck: seotdaDeck([.m01Gwang, .m02Yeol, .m03Hongdan, .m05Yeol, .m06Yeol, .m07Yeol]))
    }

    @Test("차례가 아닐 때 나가면 그 판의 상한까지 채워 내고 다이하며 차례는 그대로다")
    func 차례_밖에서_나가면_상한까지_내고_다이한다() {
        let s = Seotda.leave(2, from: three())
        // 상한 20만 원에서 앤티 1만 원을 뺀 19만 원을 더 낸다. 사건은 다이의 amount에 싣는다.
        #expect(s.events == [.bet(seat: 2, move: .die, amount: 19 * man), .stoodUp(seat: 2)])
        #expect(!s.alive[2] && !s.seated[2])
        #expect(Seotda.currentSeat(s) == 0)
        #expect(s.chips[2] == 0 && s.bets[2] == 20 * man && s.pot == 22 * man)
    }

    @Test("내 차례에 나가면 다음 살아 있는 사람에게 차례가 간다")
    func 차례에_나가면_다음_살아_있는_사람에게_간다() {
        let s = Seotda.leave(0, from: three())
        #expect(Seotda.currentSeat(s) == 1)
        #expect(!s.seated[0])
        #expect(s.bets[0] == s.cap && s.pot == 22 * man)
    }

    @Test("둘이서 한 사람이 나가면 공개 없이 남은 사람이 상한까지 받고 경기가 끝난다")
    func 둘이서_나가면_남은_사람이_상한까지_받는다() {
        let start = Seotda.start(chips: [20 * man, 30 * man], ante: man, dealer: 0, clockwise: true,
                                 deck: seotdaDeck([.m01Gwang, .m02Yeol]))
        let s = Seotda.leave(1, from: start)
        #expect(s.events.first == .bet(seat: 1, move: .die, amount: 19 * man))
        #expect(s.events.contains(.uncontested(seat: 0)))
        // 판돈은 남은 사람의 앤티 1만 원과 나간 사람의 상한 20만 원이다.
        #expect(s.events.contains(.won(seat: 0, pot: 21 * man)))
        #expect(!s.events.contains { if case .showdown = $0 { true } else { false } })
        #expect(s.events.last == .matchOver(winner: 0))
        #expect(Seotda.currentSeat(s) == nil && Seotda.winner(s) == 0)
        // 남은 사람은 상한(20만 원)만큼 벌고, 나간 사람은 상한을 넘는 판 칩 10만 원을 돌려받는다.
        #expect(s.chips == [40 * man, 10 * man])
    }

    @Test("셋이서 한 사람이 나가면 그 판의 승자가 나간 사람의 상한까지 받는다")
    func 셋이서_나가면_그_판의_승자가_받는다() {
        var s = Seotda.leave(2, from: three())
        s = play(s, .check, .check, .check, .check)
        // 둘째 장은 남은 두 사람에게만 간다: 0은 1·5월 6끗, 1은 2·6월 8끗이라 1이 22만 원을 받는다.
        #expect(s.events.contains(.won(seat: 1, pot: 22 * man)))
        #expect(s.chips[2] == 0)
        #expect(s.events.contains(.ante(seats: [0, 1], amount: man)))
        #expect(!s.alive[2] && s.hands[2].isEmpty)
        #expect(s.chips.reduce(0, +) + s.pot == 60 * man)
    }

    @Test("이미 다이한 판에서 나가면 더 내지 않는다")
    func 이미_다이한_사람은_더_내지_않는다() {
        let died = play(three(), .die)
        let s = Seotda.leave(0, from: died)
        #expect(s.events == [.stoodUp(seat: 0)])
        #expect(s.chips[0] == 19 * man && s.bets[0] == man && s.pot == 3 * man)
        #expect(Seotda.currentSeat(s) == 1)
    }

    @Test("이번 판에 낸 돈이 있으면 상한에서 모자란 만큼만 더 낸다")
    func 낸_돈이_있으면_모자란_만큼만_더_낸다() {
        // 0이 따당(2만 원)을 치고 1이 콜한 뒤 1이 나간다: 1은 앤티 1만 원과 콜 2만 원을 이미 냈으므로 17만 원을 더 낸다.
        let s = Seotda.leave(1, from: play(three(), .ttadang, .call))
        #expect(s.events.first == .bet(seat: 1, move: .die, amount: 17 * man))
        #expect(s.bets[1] == 20 * man && s.chips[1] == 0)
    }

    @Test("경기가 끝났거나 앉지 않은 좌석의 나가기는 상태를 바꾸지 않는다")
    func 끝난_뒤의_나가기는_상태를_바꾸지_않는다() {
        let start = Seotda.start(chips: [20 * man, 20 * man], ante: man, dealer: 0, clockwise: true,
                                 deck: seotdaDeck([.m01Gwang, .m02Yeol]))
        let over = Seotda.leave(1, from: start)
        #expect(Seotda.leave(0, from: over) == over && Seotda.leave(1, from: over) == over && Seotda.leave(5, from: over) == over)
    }

    @Test("집이 이기면 나간 사람도 상한까지 낸 돈을 돌려받는다")
    func 집이_이기면_나간_사람도_낸_돈을_돌려받는다() {
        // 사람 0·1과 집 2. 1이 나간 뒤 둘째 장은 0과 집에게만 간다: 0은 3·5월 8끗, 집은 장땡이다.
        let start = Seotda.start(chips: [20 * man, 20 * man, 20 * man], ante: man, dealer: 0, clockwise: true,
                                 deck: seotdaDeck([.m03Hongdan, .m02Yeol, .m10Yeol, .m05Chodan, .m10Cheongdan]),
                                 house: [false, false, true])
        var s = Seotda.leave(1, from: start)
        #expect(s.bets[1] == 20 * man && s.chips[1] == 0)
        s = play(s, .check, .check, .check, .check)
        #expect(s.events.contains(.refunded(seat: 1, amount: 20 * man)))
        #expect(s.events.contains(.refunded(seat: 0, amount: man)))
        #expect(s.chips[0] == 20 * man && s.chips[1] == 20 * man)
        #expect(Seotda.currentSeat(s) == nil)
    }

    @Test("사람이 이기면 나간 사람이 상한까지 낸 돈을 받는다(집이 낀 판)")
    func 집이_낀_판에서_사람이_이기면_나간_사람의_돈을_받는다() {
        // 0은 장땡, 집은 3·5월 8끗이다.
        let start = Seotda.start(chips: [20 * man, 20 * man, 20 * man], ante: man, dealer: 0, clockwise: true,
                                 deck: seotdaDeck([.m10Yeol, .m02Yeol, .m03Hongdan, .m10Cheongdan, .m05Chodan]),
                                 house: [false, false, true])
        let s = play(Seotda.leave(1, from: start), .check, .check, .check, .check)
        #expect(s.events.contains(.won(seat: 0, pot: 21 * man)))
        #expect(s.events.contains(.vanished(amount: man)))
        #expect(s.chips[0] == 40 * man && s.chips[1] == 0)
    }

    @Test("나가기가 섞인 무작위 판에서 칩과 판돈의 합이 늘 같고 낸 돈이 상한을 넘지 않는다")
    func 나가기가_섞인_무작위_판의_합() {
        for seed in UInt64(1)...300 {
            var rng = seed &* 0xD6E8_FEB8_6659_FD93
            let players = 2 + Int(Seotda.next(&rng) % 3)
            let chips = (0..<players).map { _ in (10 + Int(Seotda.next(&rng) % 41)) * man }
            var s = Seotda.start(chips: chips, ante: man, dealer: Int(Seotda.next(&rng) % UInt64(players)),
                                 clockwise: Seotda.next(&rng) % 2 == 0, seed: seed)
            let total = chips.reduce(0, +)
            var moves = 0
            while Seotda.currentSeat(s) != nil, moves < 20_000 {
                if Seotda.next(&rng) % 20 == 0 {
                    let seat = Int(Seotda.next(&rng) % UInt64(players))
                    let before = s
                    s = Seotda.leave(seat, from: s)
                    if before.seated[seat], before.alive[seat] {
                        // 살아 있던 사람은 상한까지 채웠다(다음 판이 열렸으면 낸 돈이 비워졌다).
                        let paid = before.chips[seat] - s.chips[seat]
                        #expect(paid == before.cap - before.bets[seat], "씨앗 \(seed)")
                    } else if before.seated[seat] {
                        #expect(s.chips[seat] == before.chips[seat], "씨앗 \(seed)")
                    }
                } else {
                    let legal = Seotda.legalMoves(s)
                    s = Seotda.apply(legal[Int(Seotda.next(&rng) % UInt64(legal.count))], to: s)
                }
                #expect(s.chips.reduce(0, +) + s.pot == total, "씨앗 \(seed)")
                #expect(s.chips.allSatisfy { $0 >= 0 } && (0..<players).allSatisfy { s.bets[$0] <= s.cap }, "씨앗 \(seed)")
                moves += 1
            }
            #expect(Seotda.currentSeat(s) == nil, "씨앗 \(seed): 경기가 끝난다")
        }
    }

    @Test("대신 고르기는 체크할 수 있으면 체크, 아니면 다이다")
    func 대신_고르기는_체크_아니면_다이() {
        let s = three()
        #expect(Seotda.defaultMove(s) == .check)
        #expect(Seotda.defaultMove(play(s, .ttadang)) == .die)
    }

    @Test("공개 직전에 그 판의 선부터 방향대로 살아 있는 좌석 순서를 낸다")
    func 공개_직전에_선부터_방향대로_순서를_낸다() {
        // 반시계 4인, 선 2: 나누는 순서는 2·1·0·3이다. 선이 첫 바퀴에 다이한다.
        let start = Seotda.start(chips: [20 * man, 20 * man, 20 * man, 20 * man], ante: man, dealer: 2, clockwise: false,
                                 deck: seotdaDeck([.m02Yeol, .m01Gwang, .m06Yeol, .m08Gwang, .m05Yeol, .m07Yeol, .m09Yeol]))
        let s = play(start, .die, .check, .check, .check, .check, .check, .check)
        let showdown = s.events.firstIndex { if case .showdown = $0 { true } else { false } }
        #expect(showdown != nil && showdown! > 0)
        if let showdown { #expect(s.events[showdown - 1] == .reveal(order: [1, 0, 3])) }
    }

    @Test("빌드 26이 저장한 상태(house 키 없음)를 그대로 읽고 같은 모양으로 쓴다")
    func 빌드26_저장을_읽는다() throws {
        let json = #"{"acted":[false,false,false],"alive":[true,true,true],"ante":10000,"bets":[10000,10000,10000],"cap":170000,"chips":[250000,160000,160000],"clockwise":true,"dealer":0,"deck":["08-pi-1","09-yeol","10-yeol","05-chodan","04-yeol","07-chodan","02-hongdan","05-yeol","03-hongdan","10-cheongdan","07-yeol","09-cheongdan","06-yeol","06-cheongdan","01-gwang","08-gwang","04-chodan"],"events":[{"bet":{"amount":0,"move":"check","seat":2}},{"showdown":{"hands":{"0":["10-yeol","10-cheongdan"],"1":["02-yeol","07-chodan"],"2":["03-hongdan","05-chodan"]},"result":{"win":{"seat":0}}}},{"won":{"pot":90000,"seat":0}},{"ante":{"amount":10000,"seats":[0,1,2]}},{"dealt":{"seat":0}},{"dealt":{"seat":1}},{"dealt":{"seat":2}}],"handNumber":2,"hands":[["03-gwang"],["01-hongdan"],["02-yeol"]],"players":3,"pot":30000,"raised":[false,false,false],"rng":13699396756335703446,"round":1,"roundBets":[0,0,0],"seated":[true,true,true],"turn":0}"#
        let state = try JSONDecoder().decode(Seotda.State.self, from: Data(json.utf8))
        #expect(state.house == nil)
        #expect(state.players == 3 && state.handNumber == 2 && state.events.count == 7)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        #expect(String(data: try encoder.encode(state), encoding: .utf8) == json)
    }
}
