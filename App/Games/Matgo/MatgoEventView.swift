import SwiftUI
import GameCore

struct MatgoEventPresentation: Equatable {
    var title: String
    var spoken: String
    var stolenCard: HwatuCard?
    var towardMe = true

    static func make(_ events: [MatgoTableModel.Event], mySeat: Int) -> [Self] {
        var result: [Self] = []
        for event in events {
            switch event {
            // 낸·뒤집은·가져온 패는 배지가 아니라 판 위 움직임으로 보인다.
            case .played, .flipped, .captured: continue
            case .ppeok: result.append(.init(title: "뻑", spoken: "뻑"))
            case .jjok: result.append(.init(title: "쪽", spoken: "쪽"))
            case .ttadak: result.append(.init(title: "따닥", spoken: "따닥"))
            case .sseul: result.append(.init(title: "쓸", spoken: "쓸"))
            case .shake: result.append(.init(title: "흔들기", spoken: "흔들기"))
            case .bomb: result.append(.init(title: "폭탄", spoken: "폭탄"))
            case .go(_, let count): result.append(.init(title: "\(count)고", spoken: "\(count)고"))
            case .nagari(let multiplier): result.append(.init(title: "나가리 ×\(multiplier)", spoken: "나가리, 다음 판 \(multiplier)배"))
            case .stolePi(let from, let card):
                let mine = from != mySeat
                let words = mine ? "상대 피 한 장" : "내 피 한 장을 상대에게 준다"
                if !result.isEmpty, result[result.count - 1].stolenCard == nil {
                    result[result.count - 1].spoken += ", \(words)"
                    result[result.count - 1].title += mine ? " · +1" : " · −1"
                    result[result.count - 1].stolenCard = card
                    result[result.count - 1].towardMe = mine
                } else {
                    result.append(.init(title: mine ? "피 +1" : "피 −1", spoken: words, stolenCard: card, towardMe: mine))
                }
            }
        }
        return result
    }
}

private struct MatgoHoldEventsKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var matgoHoldEvents: Bool {
        get { self[MatgoHoldEventsKey.self] }
        set { self[MatgoHoldEventsKey.self] = newValue }
    }
}

/// 재생기가 고른 배지만 보인다. 패 이동과 배지 유지 시간은 같은 사건 줄에서 관리한다.
struct MatgoEventView: View {
    let current: MatgoEventPresentation?

    var body: some View {
        if let current {
            Text(current.title).font(.title3.bold()).multilineTextAlignment(.center)
                .padding(.horizontal, 18).padding(.vertical, 12)
                .foregroundStyle(MatgoStyle.theme.brassInk)
                .background(MatgoStyle.theme.brass, in: RoundedRectangle(cornerRadius: 24))
                .accessibilityElement(children: .ignore).accessibilityLabel(current.spoken)
                .accessibilityIdentifier("matgo.event")
                .allowsHitTesting(false)
        }
    }
}
