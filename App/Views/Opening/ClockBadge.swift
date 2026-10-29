import SwiftUI

/// 그림과 접근성 값이 같은 남은 시간을 사용한다. 화면 갱신은 알림을 발송하지 않는다.
struct ClockBadgeState {
    let remaining: Double
    let fraction: Double
    let urgent: Bool
    var remainingSeconds: Int { Int(ceil(remaining)) }
    var awayText: String? {
        guard remaining <= 60 else { return nil }
        return String(format: "%d:%02d", remainingSeconds / 60, remainingSeconds % 60)
    }
    init(countdown: OpeningSession.Countdown, now: ContinuousClock.Instant = .now,
         urgentBelow: Duration = .seconds(10)) {
        remaining = max(0, now.duration(to: countdown.deadline).clockSeconds)
        fraction = min(1, remaining / max(0.001, countdown.total.clockSeconds))
        urgent = remaining <= urgentBelow.clockSeconds
    }
}

private extension Duration {
    var clockSeconds: Double { Double(components.seconds) + Double(components.attoseconds) / 1e18 }
}

extension ServerEnd {
    /// 무효가 아닌데 승자가 없으면 서버가 끝낸 요트가 동점인 경우다.
    var isDraw: Bool { reason != .void && winnerSeat == nil }
    func title(localSeat: Int?) -> String {
        if reason == .void { return "무효" }
        if isDraw { return "무승부" }
        return winnerSeat == localSeat ? "승리!" : "패배"
    }
    func message(localSeat: Int?) -> String {
        if isDraw { return "점수가 같은 채 끝나 비겼다" }
        return switch reason {
        case .timeout: winnerSeat == localSeat ? "상대가 시간을 넘겨 이겼다" : "시간 초과로 졌다"
        case .away: winnerSeat == localSeat ? "상대가 돌아오지 않아 이겼다" : "돌아오지 않아 졌다"
        case .void: "무효가 된 경기다"
        case .last: winnerSeat == localSeat ? "다른 사람이 모두 빠져 1등이다" : "남은 사람이 1등으로 끝났다"
        }
    }
}

private struct AwayAnchor {
    let bounds: Anchor<CGRect>
    let countdown: OpeningSession.Countdown
    let seat: Int
    let name: String?
}
private struct AwayAnchors: PreferenceKey {
    static var defaultValue: [AwayAnchor] { [] }
    static func reduce(value: inout [AwayAnchor], nextValue: () -> [AwayAnchor]) { value += nextValue() }
}

private struct AwayClock: View {
    let countdown: OpeningSession.Countdown
    let seat: Int
    let ink: Color
    let name: String?
    @Environment(\.theme) private var theme
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let state = ClockBadgeState(countdown: countdown, urgentBelow: .seconds(60))
            HStack(spacing: 4) {
                ZStack {
                    Circle().strokeBorder(ink.opacity(0.2), lineWidth: 3)
                    Circle().inset(by: 1.5).trim(from: 0, to: state.fraction)
                        .stroke(state.urgent ? theme.error : ink, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }.frame(width: 22, height: 22)
                if let text = state.awayText {
                    Text(text).font(.system(size: 12, weight: .heavy, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.5).frame(width: 32)
                }
            }
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name.map { "\($0), 자리 비움 남은 시간" } ?? "남은 몫\(state.awayText.map { " \($0)" } ?? "")")
            .accessibilityValue("\(state.remainingSeconds)초")
            .accessibilityIdentifier("clock.away.\(seat)")
        }
    }
}

private struct TurnClockBorder: View {
    let countdown: OpeningSession.Countdown
    let urgentBelow: Duration
    let seat: Int
    let ink: Color
    @Environment(\.theme) private var theme
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let state = ClockBadgeState(countdown: countdown, urgentBelow: urgentBelow)
            // 명패(반지름 18)와 같은 중심의 곡선이라 모서리에서도 테두리와의 간격이 고르다.
            RoundedRectangle(cornerRadius: TurnClockMetrics.cardRadius).inset(by: TurnClockMetrics.inset)
                .trim(from: 0, to: state.fraction)
                .stroke(state.urgent ? theme.error : ink, style: StrokeStyle(lineWidth: TurnClockMetrics.lineWidth, lineCap: .round))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("차례 남은 시간")
                .accessibilityValue("\(state.remainingSeconds)초")
                .accessibilityIdentifier("clock.turn.\(seat)")
        }
    }
}

private struct ClockScreenPresence: ViewModifier {
    let setOnScreen: (Bool) -> Void
    @Environment(\.scenePhase) private var phase
    @State private var appeared = false
    func body(content: Content) -> some View {
        content
            .onAppear { appeared = true; setOnScreen(phase == .active) }
            .onDisappear { appeared = false; setOnScreen(false) }
            .onChange(of: phase) { _, value in setOnScreen(appeared && value == .active) }
    }
}

struct ServerEndReason: View {
    let end: ServerEnd?
    let localSeat: Int?
    @Environment(\.theme) private var theme
    var body: some View {
        if let end {
            Text(end.message(localSeat: localSeat))
                .font(.callout.weight(.semibold)).foregroundStyle(theme.inkSecondary)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("result.reason")
        }
    }
}

extension View {
    func clockRing(_ countdown: OpeningSession.Countdown?, urgentBelow: Duration = .seconds(10), seat: Int = 0,
                   ink: Color = Theme.felt.ink) -> some View {
        overlay {
            if let countdown { TurnClockBorder(countdown: countdown, urgentBelow: urgentBelow, seat: seat, ink: ink).allowsHitTesting(false) }
        }
        // 명패가 자식 접근성을 합치거나 숨겨도 고리와 몫은 따로 읽힌다.
        .overlayPreferenceValue(AwayAnchors.self) { anchors in
            GeometryReader { geometry in
                ForEach(Array(anchors.enumerated()), id: \.offset) { _, item in
                    let rect = geometry[item.bounds]
                    AwayClock(countdown: item.countdown, seat: item.seat, ink: ink, name: item.name)
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                }
            }.allowsHitTesting(false)
        }
    }
    @ViewBuilder func awayBadge(_ countdown: OpeningSession.Countdown?, seat: Int = 0, name: String? = nil) -> some View {
        if let countdown {
            // 마지막 1분의 글자 자리도 미리 남겨 이름이 갑자기 밀리지 않는다.
            Color.clear.frame(width: 58, height: 26).accessibilityHidden(true)
                .anchorPreference(key: AwayAnchors.self, value: .bounds) { [.init(bounds: $0, countdown: countdown, seat: seat, name: name)] }
        } else { self }
    }
    func clockScreenPresence(_ setOnScreen: @escaping (Bool) -> Void) -> some View {
        modifier(ClockScreenPresence(setOnScreen: setOnScreen))
    }
}
