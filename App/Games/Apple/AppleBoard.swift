import SwiftUI
import GameCore

/// 칸을 고정해 두고 선택한 사각형만 사과 뒤에 깐다. 손가락 좌표와 그림에 같은 칸 크기를 쓴다.
/// 칸마다 보조 기술의 활성화 동작이 있어 VoiceOver·스위치 제어로도 두 칸을 모서리로 하는 사각형을 만든다(`AppleCellPick`).
struct AppleBoard: View {
    let board: AppleGame.State
    let cell: CGFloat
    let selection: AppleGame.Rect?
    let style: AppleStyle.Selection
    /// 보조 기술로 잡아 둔 시작 칸. 선택된 것으로 읽힌다.
    var pickStart: AppleGame.Cell? = nil
    /// 보조 기술이 칸을 활성화했다(VoiceOver 이중 탭). 손가락 터치에는 불리지 않는다.
    var onActivate: (AppleGame.Cell) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let rect = selection {
                let inset = min(4, cell * 0.1)
                let radius = min(14, cell * 0.35)
                RoundedRectangle(cornerRadius: radius)
                    .fill(style.tone.color)
                    .overlay {
                        RoundedRectangle(cornerRadius: radius - inset)
                            .fill(style.wash.color).padding(inset)
                    }
                    .frame(width: CGFloat(rect.maxColumn - rect.minColumn + 1) * cell,
                           height: CGFloat(rect.maxRow - rect.minRow + 1) * cell)
                    .offset(x: CGFloat(rect.minColumn) * cell, y: CGFloat(rect.minRow) * cell)
                    .accessibilityHidden(true)
            }
            ForEach(board.cells.indices, id: \.self) { index in
                let column = index % board.columns
                let row = index / board.columns
                let selected = selection.map {
                    ($0.minColumn...$0.maxColumn).contains(column) && ($0.minRow...$0.maxRow).contains(row)
                } ?? false
                let spot = AppleGame.Cell(column: column, row: row)
                fruit(board.cells[index], selected: selected)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(AppleCellPick.label(spot, value: board.cells[index]))
                    .accessibilityAddTraits(spot == pickStart ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { onActivate(spot) }
                    .accessibilityIdentifier("apple.cell.\(column).\(row)")
                    .position(x: (CGFloat(column) + 0.5) * cell, y: (CGFloat(row) + 0.5) * cell)
            }
        }
        .frame(width: CGFloat(board.columns) * cell, height: CGFloat(board.rows) * cell)
        .contentShape(Rectangle())
    }

    private func fruit(_ value: Int, selected: Bool) -> some View {
        ZStack {
            if value == 0 {
                Circle().fill(AppleStyle.empty.color).frame(width: cell * 0.16)
                    .zIndex(-1)
                    .transition(.identity)
            } else {
                AppleStyle.fruit
                    .overlay {
                        Text("\(value)")
                            .font(.system(size: cell * 0.46, weight: .heavy, design: .rounded))
                            .offset(y: cell * 0.07)
                    }
                    .scaleEffect(selected && !reduceMotion ? 0.86 : 1)
                    .transition(reduceMotion ? .identity : .modifier(active: Harvest(progress: 1), identity: Harvest(progress: 0)))
            }
        }
        .frame(width: cell, height: cell)
        .animation(reduceMotion ? nil : .linear(duration: 0.2), value: value)
    }
}

/// 판에는 이미 빈 칸이 들어왔다. 사라지는 그림만 살짝 띄웠다가 작아지게 한다.
private struct Harvest: ViewModifier, Animatable {
    var progress: CGFloat
    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let lift = min(progress / 0.4, 1)
        let fade = max(0, (progress - 0.4) / 0.6)
        content
            .scaleEffect(1 + 0.25 * lift - 1.04 * fade)
            .offset(y: -2 * lift - 8 * fade)
            .opacity(1 - fade)
    }
}
