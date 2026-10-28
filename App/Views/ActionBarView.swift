import SwiftUI
import YachtCore

struct ActionBarView: View {
    let session: GameSession

    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var rollBadgeSize = 26.0
    @State private var chip = DieChipMetrics(columnWidth: 70)

    private var state: GameState { session.visibleState }

    var body: some View {
        VStack(spacing: 12) {
            diceRow
            // 큰 글씨(AX5)에서는 Assist와 Roll이 한 줄에 다 안 들어가고 Roll의
            // 텍스트가 뭉개진다. 안 들어가면 세로로 쌓는다.
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 10) {
                    assistToggle
                    rollButton
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) {
                        assistToggle
                        Spacer()
                        rollButton
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        assistToggle
                        rollButton
                    }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    /// 각 주사위의 keep 상태를 누를 수 있는 주사위 면. 3D 주사위를 직접 만지는 것보다
    /// 정확하고, VoiceOver로도 조작할 수 있다.
    private var diceRow: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(0..<YachtCore.diceCount, id: \.self) { index in
                let value = state.dice[index]
                let isHeld = state.held.contains(index)
                Button {
                    Task { await session.send(.toggleHold(index)) }
                } label: {
                    VStack(spacing: 6) {
                        DieFaceView(value: value, isHeld: isHeld, size: chip.dieSize,
                                    cornerRadius: chip.dieRadius, platePadding: chip.platePadding)
                            .animation(reduceMotion ? nil : .spring(duration: 0.25), value: isHeld)
                        holdCaption(isHeld: isHeld, rolled: value != 0)
                    }
                    .frame(width: chip.wellWidth)
                    // 우물만 기존 여백으로 확장해 액션 바와 점수판의 높이를 유지한다. 위아래도 옆과 같은 간격이다.
                    .background {
                        RoundedRectangle(cornerRadius: chip.wellRadius).fill(theme.scoreboard)
                            .padding(.vertical, -chip.inset)
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: chip.wellRadius)
                            .strokeBorder(isHeld ? theme.brass : theme.paperLine.opacity(0.5), lineWidth: 2)
                            .padding(.vertical, -chip.inset)
                            .allowsHitTesting(false)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .disabled(!state.allows(.toggleHold(index)) || session.isBusy || !session.isLocalTurn)
                .accessibilityIdentifier("action.die.\(index)")
                .accessibilityLabel(value == 0 ? "주사위 \(index + 1), 아직 안 굴림"
                                               : "주사위 \(index + 1), \(value)")
                .accessibilityValue(isHeld ? "고정됨" : "고정 안 됨")
                .accessibilityHint("두 번 탭하면 고정을 바꿉니다")
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            chip = DieChipMetrics(columnWidth: (width - 8 * CGFloat(YachtCore.diceCount - 1)) / CGFloat(YachtCore.diceCount))
        }
    }

    /// 칩 아래 "고정" 표시. 고정 안 된 칩도 같은 높이의 자리를 차지해 레이아웃이 튀지 않는다.
    @ViewBuilder
    private func holdCaption(isHeld: Bool, rolled: Bool) -> some View {
        Group {
            // 표시는 주사위와 같은 폭·같은 반지름이라 우물 아래 모서리와도 나란하다.
            if isHeld {
                HStack(spacing: 3) {
                    Image(systemName: "lock.fill")
                    Text("고정")
                }
                .font(.caption2.weight(.bold))
                .foregroundStyle(theme.brassInk)
                .padding(.horizontal, 4)
                .frame(width: chip.dieSize, height: chip.captionHeight)
                .background(Capsule().fill(theme.brass))
            } else {
                Text(rolled ? "탭하여 고정" : " ")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(theme.inkLow.opacity(rolled ? 1 : 0))
                    .padding(.vertical, 2)
            }
        }
        .frame(height: chip.captionHeight)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .accessibilityHidden(true)
    }

    private var assistToggle: some View {
        Button {
            session.assistEnabled.toggle()
        } label: {
            Text("Assist")
                .font(.footnote.weight(.semibold))
                .brassButton(prominent: false)
                .overlay(RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(session.assistEnabled ? theme.brass : theme.paperLine, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("action.assist")
        .accessibilityLabel("예상 점수 표시")
        .accessibilityValue(session.assistEnabled ? "켜짐" : "꺼짐")
        .accessibilityAddTraits(session.assistEnabled ? [.isSelected] : [])
    }

    private var rollButton: some View {
        Button {
            Task { await session.send(.roll) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "dice.fill")
                Text("Roll")
                // 남은 횟수. 점 세 개는 한눈에 안 읽혀서 숫자로 쓴다.
                Text("\(state.rollsRemaining)")
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(theme.brass)
                    .frame(width: rollBadgeSize, height: rollBadgeSize)
                    .background(Circle().fill(theme.brassInk))
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: state.rollsRemaining)
                    .accessibilityHidden(true)
            }
            .brassButton(prominent: true)
        }
        .buttonStyle(.plain)
        .disabled(!state.allows(.roll) || session.isBusy || !session.isLocalTurn)
        .accessibilityIdentifier("action.roll")
        .accessibilityLabel("주사위 굴리기, \(state.rollsRemaining)회 남음")
    }
}
