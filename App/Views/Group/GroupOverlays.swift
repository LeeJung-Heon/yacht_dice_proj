import SwiftUI

/// 다인 판에서 나가기 전에 무엇이 되는지 알린다. 첫 수가 놓인 뒤면 꼴찌 처리와 판돈 손실을, 첫 수 전이면 판 전체가 무효가 되어
/// 모두 판돈을 돌려받는다는 것을 알린다(서버는 첫 수 전의 빠짐을 까닭과 상관없이 무효로 끝낸다). 실제 퇴장 처리는 호출자가 맡는다.
struct LeaveGroupMatchPopup: View {
    let stake: Int
    /// 누군가 첫 수를 두었는가.
    var started = true
    let onLeave: () -> Void
    let onStay: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    static func message(stake: Int, started: Bool) -> String {
        guard started else {
            return stake > 0 ? "아직 첫 수 전이라 나가면 판이 무효가 되고 모두 판돈을 돌려받는다." : "아직 첫 수 전이라 나가면 판이 무효가 된다."
        }
        let consequence = stake > 0
            ? "나가면 꼴찌로 빠지고 판돈 🪙 \(Won.text(stake))을 잃는다."
            : "나가면 꼴찌로 빠진다."
        return consequence + " 나머지 사람은 끝까지 둔다."
    }

    private var message: String { Self.message(stake: stake, started: started) }

    var body: some View {
        DimmedPopup(onDismiss: onStay) {
            VStack(alignment: .leading, spacing: 16) {
                // 본문에만 식별자를 붙여 두 단추의 식별자를 덮어쓰지 않는다.
                VStack(alignment: .leading, spacing: 10) {
                    Text("판에서 나갈까?")
                        .font(.system(.title3, design: .rounded, weight: .heavy))
                        .foregroundStyle(theme.ink)
                    Text(message).font(.body.weight(.medium)).foregroundStyle(theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("판에서 나갈까? " + message.replacingOccurrences(of: "🪙 ", with: ""))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("group.leave.popup")

                (dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))) {
                    Button(action: onLeave) {
                        Text("나간다").frame(maxWidth: .infinity).brassButton(prominent: false)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("group.leave.confirm")
                    .accessibilityHint("꼴찌로 빠지고 나머지 사람은 판을 계속한다")
                    Button(action: onStay) {
                        Text("계속 둔다").frame(maxWidth: .infinity).brassButton(prominent: true)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("group.leave.stay")
                    .accessibilityHint("팝업을 닫고 판을 계속한다")
                }
            }
        }
        .accessibilityAction(.escape, onStay)
    }
}

/// `ScoreToast`와 같은 카드·여백이다. 호출자가 위쪽 overlay에서 표시하고 수명을 관리한다.
struct GroupDropToast: View {
    /// 서버 시계의 `dropReasons` 값. `deleted`는 그 사람이 판 도중 계정을 지운 경우다.
    enum Reason: String {
        case left, timeout, away, deleted

        func message(name: String) -> String {
            switch self {
            case .left: "\(name)가 나가 빠졌다"
            case .timeout: "\(name)가 시간을 넘겨 빠졌다"
            case .away: "\(name)가 자리를 오래 비워 빠졌다"
            // 서버가 계정 삭제 사유를 보내면 같은 경로로 표시하고 읽는다.
            case .deleted: "\(name)가 계정을 지워 빠졌다"
            }
        }
    }

    let name: String
    let reason: Reason
    /// 시스템 설정 외에도 표시하는 쪽에서 움직임을 줄일 수 있다.
    var reduceMotion = false
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "person.crop.circle.badge.xmark")
                .font(.system(size: 20, weight: .semibold)).foregroundStyle(theme.brass)
                .accessibilityHidden(true)
            Text(reason.message(name: name))
                .font(.subheadline.weight(.semibold)).foregroundStyle(theme.ink).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("group.drop.toast")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperCard(padding: 12)
        .padding(.horizontal, 24)
        .allowsHitTesting(false)
        .transition(reduceMotion || systemReduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
        .onChange(of: reason.message(name: name), initial: true) { _, message in
            // 알림이 뜰 때와 까닭이 갱신될 때 읽는다. 무관한 화면 갱신에서는 반복하지 않는다.
            AccessibilityNotification.Announcement(message).post()
        }
    }
}

/// 기존 차례 카드의 모양을 이어 쓴다. 컴퓨터 이름은 단계까지 포함해 받는다.
struct GroupTurnBanner: View {
    let name: String
    let isBot: Bool
    let isMe: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var myTurn: Bool { isMe && !isBot }
    private var spokenText: String { myTurn ? "내 차례" : "\(name) 차례" }

    var body: some View {
        // 큰 글자에서는 이름·번호를 한 줄에 유지하고 "차례"를 다음 줄로 보낸다.
        let text = dynamicTypeSize.isAccessibilitySize && !myTurn ? "\(name)\n차례" : spokenText
        TurnBanner(text: text, identifier: "group.turn.banner")
            .multilineTextAlignment(.center)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : nil).minimumScaleFactor(0.6)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 24)
            .accessibilityLabel(spokenText)
    }
}

/// UI 시험·캡처용 화면이다. 실제 다인 판과 서버 동작에는 연결하지 않는다.
struct GroupOverlayFixture: View {
    enum Scenario: String {
        case leave, leaveFree = "leave-free"
        case dropLeft = "drop-left", dropTimeout = "drop-timeout", dropAway = "drop-away", dropDeleted = "drop-deleted"
        case turnMe = "turn-me", turnOther = "turn-other", turnBot = "turn-bot"

        var isLeave: Bool { self == .leave || self == .leaveFree }
        var dropReason: GroupDropToast.Reason? {
            switch self {
            case .dropLeft: .left
            case .dropTimeout: .timeout
            case .dropAway: .away
            case .dropDeleted: .deleted
            default: nil
            }
        }
    }

    static func requested(in arguments: [String]) -> Scenario? {
        guard let index = arguments.firstIndex(of: "-fakeGroupOverlay"), arguments.indices.contains(index + 1) else { return nil }
        return Scenario(rawValue: arguments[index + 1])
    }

    let scenario: Scenario
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var showingLeave = true
    @State private var result: String?
    @State private var showingDrop = false
    @State private var presentation = 0

    private var reduceMotion: Bool {
        systemReduceMotion || ProcessInfo.processInfo.arguments.contains("-groupOverlayReduceMotion")
    }

    var body: some View {
        ZStack {
            FeltBackground().accessibilityHidden(true)
            if scenario.isLeave {
                VStack {
                    HStack {
                        Button { result = nil; showingLeave = true } label: {
                            Text("메뉴로").brassButton(prominent: false, compact: true)
                        }
                        .buttonStyle(.plain).accessibilityIdentifier("group.fixture.menu")
                        Spacer()
                    }
                    Spacer()
                    if let result { Text(result).font(.title2.weight(.heavy)).foregroundStyle(Theme.felt.ink) }
                    Spacer()
                }
                .padding(16)
            } else if scenario.dropReason != nil {
                VStack {
                    Spacer()
                    Button { presentation += 1 } label: {
                        Text("알림 다시 보기").brassButton(prominent: false)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("group.fixture.replay")
                }
                .padding(16)
            } else {
                VStack {
                    GroupTurnBanner(name: scenario == .turnBot ? "컴퓨터 (보통)" : "주사위#0042",
                                    isBot: scenario == .turnBot, isMe: scenario == .turnMe)
                    Spacer()
                }
                .padding(.top, 16)
            }
        }
        .overlay(alignment: .top) {
            if showingDrop, let reason = scenario.dropReason {
                GroupDropToast(name: "주사위#0042", reason: reason, reduceMotion: reduceMotion)
                    .padding(.top, 118) // 다인 판의 ScoreToast와 같은 위치다.
            }
        }
        .accessibilityHidden(scenario.isLeave && showingLeave)
        .overlay {
            if scenario.isLeave && showingLeave {
                LeaveGroupMatchPopup(stake: scenario == .leave ? 10_000 : 0,
                                     onLeave: { result = "판에서 나왔다"; showingLeave = false },
                                     onStay: { result = "판을 계속 둔다"; showingLeave = false })
            }
        }
        .environment(\.theme, Theme.felt)
        .task(id: presentation) {
            guard scenario.dropReason != nil else { return }
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.3)) { showingDrop = true }
            // 캡처 인자는 이 고정 화면에서만 알림을 붙잡는다. 기본 수명은 ScoreToast와 같은 2.2초다.
            guard !ProcessInfo.processInfo.arguments.contains("-groupOverlayHold") else { return }
            do { try await Task.sleep(for: .milliseconds(2200)) } catch { return }
            withAnimation(.easeOut(duration: 0.25)) { showingDrop = false }
        }
    }
}
