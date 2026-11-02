import SwiftUI
import GameCore

enum MatgoLocalChoice: Equatable {
    case shake(HwatuCard), bomb(HwatuCard)
}

enum MatgoDecision: Equatable {
    case shake(HwatuCard, [HwatuCard]), bomb(HwatuCard, [HwatuCard])
    /// 고·스톱: 지금 스톱할 때의 최종 점수와 받을 돈(컴퓨터 대전은 nil).
    case floor(HwatuCard, [HwatuCard]), gukjin, chongtong([HwatuCard]), goStop(Int, Int?)

    var isSheet: Bool { if case .goStop = self { true } else { false } }
}

struct MatgoPromptView: View {
    let decision: MatgoDecision
    let actions: MatgoTableActions
    let onAnswer: () -> Void
    var waiting = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        // 판의 족보 단추까지 포함한 바깥 묶음이 물음의 접근성 범위를 정한다.
        MatgoModal(bottom: decision.isSheet, isolatesAccessibility: false) {
            VStack(spacing: 18) {
                switch decision {
                case .shake(let card, let cards):
                    faces(cards)
                    buttons {
                        action("그냥 낸다", "plain", first: true) { actions.play(card, false) }
                        action("흔든다", "shake", prominent: true) { actions.play(card, true) }
                    }
                case .bomb(let card, let cards):
                    faces(cards)
                    buttons {
                        action("한 장만 낸다", "plain", first: true) { actions.play(card, false) }
                        action("폭탄", "bomb", prominent: true) { actions.bomb(card.month) }
                    }
                case .floor(let played, let options):
                    MatgoCardFace(card: played).frame(width: 48)
                    HStack(spacing: 28) {
                        ForEach(options) { card in
                            Button { answer { actions.chooseFloor(card) } } label: { MatgoCardFace(card: card).frame(width: 76) }
                                .buttonStyle(.plain).accessibilityLabel("\(card.spokenName) 고르기")
                                .accessibilityIdentifier("matgo.choice.floor.\(card.id)")
                                .accessibilityFocused($focused, equals: options.first == card)
                        }
                    }
                case .gukjin:
                    MatgoCardFace(card: .m09Yeol).frame(width: 76)
                    buttons {
                        action("열끗", "yeol", first: true) { actions.gukjin(false) }
                        action("쌍피", "pi", prominent: true) { actions.gukjin(true) }
                    }
                case .chongtong(let cards):
                    faces(cards)
                    buttons {
                        action("계속", "continue", first: true) { actions.chongtong(false) }
                        action("바로 이긴다", "win", prominent: true) { actions.chongtong(true) }
                    }
                case .goStop(let points, let amount):
                    // 돈이 걸린 판은 받을 돈을, 컴퓨터 대전은 스톱할 때의 점수를 보인다.
                    if let amount {
                        Text("🪙 \(MatgoStyle.money(amount))").font(.title2.bold()).multilineTextAlignment(.center)
                            .accessibilityLabel("스톱할 때 받을 돈 \(MatgoStyle.money(amount))")
                            .accessibilityIdentifier("matgo.choice.amount")
                    } else {
                        Text("\(points)점").font(.title2.bold()).multilineTextAlignment(.center)
                            .accessibilityLabel("스톱하면 \(points)점")
                            .accessibilityIdentifier("matgo.choice.points")
                    }
                    buttons {
                        action("고", "go", first: true, perform: actions.go)
                        action("스톱", "stop", prominent: true, perform: actions.stop)
                    }
                }
            }
            .disabled(waiting)
        }
        .onAppear { focused = true }
    }

    private func faces(_ cards: [HwatuCard]) -> some View {
        HStack(spacing: 8) { ForEach(cards) { card in MatgoCardFace(card: card).frame(maxWidth: 64) } }
    }

    private func buttons<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return layout { content() }
    }

    private func action(_ title: String, _ id: String, prominent: Bool = false, first: Bool = false,
                        perform: @escaping () -> Void) -> some View {
        MatgoButton(title: title, id: "matgo.choice.\(id)", prominent: prominent) { answer(perform) }
            .accessibilityFocused($focused, equals: first)
    }

    private func answer(_ perform: () -> Void) {
        guard !waiting else { return }
        onAnswer()
        perform()
    }
}

/// 닫을 수 없는 규칙 물음은 빈 곳을 눌러도 유지한다. 식별자는 안의 잎 요소에만 둔다.
struct MatgoModal<Content: View>: View {
    var bottom = false
    var isolatesAccessibility = true
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            Color.black.opacity(0.62).ignoresSafeArea().accessibilityHidden(true)
            GeometryReader { geometry in
                ScrollView {
                    content
                        .padding(16).frame(maxWidth: 480)
                        .foregroundStyle(Theme.felt.ink)
                        .background(Theme.felt.paper, in: RoundedRectangle(cornerRadius: 32))
                        .padding(16)
                        .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: bottom ? .bottom : .center)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isolatesAccessibility ? .isModal : [])
    }
}
