import GameCore
import SwiftUI

/// 바깥에서 폭을 정한다. nil 패는 뒷면이며 선택에 필요한 위쪽 여백은 호출부가 둔다.
struct HwatuCardView: View {
    enum State: CaseIterable {
        case normal, lifted, playable, dimmed

        var spokenValue: String {
            switch self {
            case .normal: ""
            case .lifted: "선택됨"
            case .playable: "낼 수 있음"
            case .dimmed: "낼 수 없음"
            }
        }
    }

    struct Badge {
        let text: String
        let spokenName: String

        static let ssangpi = Badge(text: "••", spokenName: "쌍피로 씀")
    }

    var card: HwatuCard? = nil
    var state: State = .normal
    var badge: Badge? = nil
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private let theme = Theme.felt
    private var reduceMotion: Bool {
        systemReduceMotion || ProcessInfo.processInfo.arguments.contains("-fakeHwatuReduceMotion")
    }

    var accessibilityName: String { card?.spokenName ?? "뒷면" }
    var accessibilityState: String {
        [state.spokenValue, badge?.spokenName ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let radius = width * 4 / 92
            let outlined = state == .playable || state == .lifted

            Image(card.map { "hwatu-\($0.rawValue)" } ?? "hwatu-back")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: radius))
                .brightness(state == .playable ? 0.06 : 0)
                .overlay {
                    // 패와 고리가 같은 바깥 경계를 쓰며 안쪽 모서리는 선 두께만큼 줄인다.
                    RoundedRectangle(cornerRadius: radius)
                        .strokeBorder(outlined ? theme.brass : theme.ivory.opacity(0.25),
                                      lineWidth: outlined ? 2 : 1)
                }
                .overlay(alignment: .bottomTrailing) {
                    if let badge {
                        Text(badge.text)
                            .font(.system(size: width * 0.24, weight: .heavy, design: .rounded))
                            .lineLimit(1).minimumScaleFactor(0.75)
                            .foregroundStyle(theme.brassInk)
                            .padding(.horizontal, 4).padding(.vertical, 2)
                            .background(theme.brass, in: RoundedRectangle(cornerRadius: radius))
                            .padding(3)
                    }
                }
                .opacity(state == .dimmed ? 0.45 : 1)
                .shadow(color: .black.opacity(0.4), radius: state == .lifted ? 6 : 2, y: state == .lifted ? 5 : 2)
                .offset(y: state == .lifted ? -min(12, width * 0.16) : 0)
        }
        .aspectRatio(92.0 / 144.0, contentMode: .fit)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: state)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityName)
        .accessibilityValue(accessibilityState)
        .accessibilityAddTraits(.isImage)
        .accessibilityAddTraits(state == .lifted ? .isSelected : [])
    }
}
