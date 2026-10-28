import SwiftUI
import GameCore

struct OpeningOverlay: View {
    let session: OpeningSession
    let seatNames: [String]
    var firstLabels: (first: String, second: String)? = nil
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var announcedDecision = false

    var body: some View {
        ZStack {
            theme.feltShade.opacity(0.4).ignoresSafeArea()
            if case .handoff(let seat) = session.phase {
                HandoffOverlay(playerName: seatNames[seat]) { session.acknowledgeHandoff() }
            } else {
                card
                    .frame(maxWidth: 350)
                    .padding(.horizontal, 28)
            }
        }
        .onAppear { session.start() }
        .onChange(of: session.phase) { _, phase in
            if case .revealed(_, let hands, _) = phase {
                let description = zip(seatNames, hands).map { "\($0.0) \($0.1.title)" }.joined(separator: ", ")
                AccessibilityNotification.Announcement("\(description), \(resultTitle)").post()
            }
            announceDecision()
        }
        .onDisappear { announceDecision() }
    }

    private func announceDecision() {
        guard !announcedDecision, case .decided(let opening) = session.phase else { return }
        announcedDecision = true
        AccessibilityNotification.Announcement("\(seatNames[opening.firstSeat]) 먼저").post()
    }

    private var resultTitle: String {
        guard let winner = session.winningSeat else { return "비겼다!" }
        if session.isPassAndPlay { return "\(seatNames[winner]) 이겼다!" }
        return session.localSeat == winner ? "이겼다!" : "아쉽다!"
    }

    @ViewBuilder private var card: some View {
        VStack(spacing: 16) {
            switch session.phase {
            case .picking:
                HStack(spacing: 10) {
                    Text("가위바위보").font(.system(.title3, design: .rounded, weight: .heavy))
                    TimerRing(countdown: session.countdown)
                }
                HStack(spacing: 8) {
                    ForEach([Hand.scissors, .rock, .paper], id: \.rawValue) { hand in
                        Button { session.pick(hand) } label: {
                            VStack(spacing: 6) {
                                Text(hand.symbol).font(.system(size: 38))
                                Text(hand.title).font(.caption.weight(.bold))
                            }
                            .frame(maxWidth: .infinity, minHeight: 76)
                            .paperCard(padding: 8, cornerRadius: ConcentricCards.opening.innerRadius, fill: theme.raised)
                        }
                        .buttonStyle(.plain)
                        .disabled(session.pickingSeat == nil)
                        .accessibilityLabel(hand.title)
                        .accessibilityIdentifier("opening.hand.\(hand.identifier)")
                    }
                }
            case .revealed:
                Text(resultTitle)
                    .font(.system(.title3, design: .rounded, weight: .heavy))
                    .foregroundStyle(theme.brassInk)
                    .padding(.horizontal, 22).padding(.vertical, 10)
                    .background(theme.ivory, in: Capsule())
                    .accessibilityIdentifier("opening.result")
            case .choosing(let winner):
                if session.choosingHere {
                    HStack(spacing: 10) {
                        Text(session.isPassAndPlay ? "\(seatNames[winner]), 먼저 할래?" : "먼저 할래?")
                            .font(.system(.title3, design: .rounded, weight: .heavy))
                            .multilineTextAlignment(.center)
                        TimerRing(countdown: session.countdown)
                    }
                    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 10))
                    layout {
                        choice(first: true, title: "먼저", detail: firstLabels?.first)
                        choice(first: false, title: "나중에", detail: firstLabels?.second)
                    }
                } else {
                    Text("상대가 고르는 중").font(.headline.weight(.heavy))
                        .accessibilityIdentifier("opening.waiting")
                }
            case .handoff, .decided: EmptyView()
            }
        }
        .foregroundStyle(theme.ink)
        // 아래 모서리의 손 카드·단추와 동심이 되게 옆·아래 여백을 같게 두고, 제목 위쪽만 조금 더 띄운다.
        .padding(.top, ConcentricCards.openingTitleExtra)
        .paperCard(ConcentricCards.opening)
    }

    private func choice(first: Bool, title: String, detail: String?) -> some View {
        Button { session.choose(first: first) } label: {
            VStack(spacing: 5) {
                Text(title)
                if let detail { Text(detail).font(.caption.weight(.semibold)) }
            }
            .frame(maxWidth: .infinity)
            .brassButton(prominent: first)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(first ? "opening.first" : "opening.second")
    }
}

private struct OpeningLayer: ViewModifier {
    let session: OpeningSession?
    let seatNames: [String]
    let firstLabels: (first: String, second: String)?

    func body(content: Content) -> some View {
        ZStack {
            content
                .allowsHitTesting(session == nil)
                .accessibilityHidden(session?.isHandingOff == true)
            if let session { OpeningOverlay(session: session, seatNames: seatNames, firstLabels: firstLabels) }
        }
    }
}

extension View {
    func openingLayer(_ session: OpeningSession?, seatNames: [String], firstLabels: (first: String, second: String)? = nil) -> some View {
        modifier(OpeningLayer(session: session, seatNames: seatNames, firstLabels: firstLabels))
    }
}
