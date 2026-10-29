import Testing
@testable import YachtDice

@Suite("여럿 가위바위보의 화면 읽기 알림")
struct MultiOpeningAccessibilityTests {
    private func presentation(_ phase: MultiOpeningPresentation.Phase) -> MultiOpeningPresentation {
        .init(seats: [2, 0, 3, 1].map { id in
            .init(id: id, name: ["나", "주사위", "상대", "컴퓨터"][id], avatarStyle: id,
                  isBot: id == 3, isMe: id == 0, thrown: false, hand: nil, out: false)
        }, phase: phase, remainingMs: 5_000)
    }

    @Test func 재시도와_좁혀짐의_까닭을_알린다() {
        #expect(presentation(.redo(.allSame)).announcement == "모두 같은 손이라 다시 낸다")
        #expect(presentation(.redo(.allThree)).announcement == "세 손이 다 나와 다시 낸다")
        #expect(presentation(.narrowed(winners: [0, 1])).announcement == "이긴 사람끼리 다시 낸다")
    }

    @Test func 배열_저장_순서와_무관하게_확정된_차례를_읽는다() {
        let value = presentation(.decided(order: [2, 1, 0, 3]))
        #expect(value.announcement == "차례 순서, 첫 번째 상대, 두 번째 주사위, 세 번째 나, 네 번째 컴퓨터")
        #expect(value.spokenOrder([3, 0, 1]) == "첫 번째 컴퓨터, 두 번째 나, 세 번째 주사위")
    }

    @Test func 손_고르는_중이나_시간_갱신은_알림으로_끼어들지_않는다() {
        for phase: MultiOpeningPresentation.Phase in [.throwing(round: 1), .reveal(round: 1), .choosingDirection(chooser: 0)] {
            var value = presentation(phase)
            #expect(value.announcement == nil)
            value.remainingMs = 1_000
            #expect(value.announcement == nil)
        }
    }
}
