import SwiftUI

/// 허브 맨 위 "오늘의 출석" 카드. 받으면 "내일 또"로 바뀌어 그날 내내 남는다.
struct AttendanceCard: View {
    let wallet: WalletStore
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.isNarrowScreen) private var narrowScreen
    @State private var claiming = false

    private var claimed: Bool { wallet.status?.attendanceToday ?? false }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HStack(spacing: 12) {
                Image(systemName: "calendar.badge.checkmark")
                    .font(narrowScreen && dynamicTypeSize.isAccessibilitySize ? .system(size: 24, weight: .bold) : .title3.weight(.bold)).foregroundStyle(theme.brassInk)
                    .frame(width: 40, height: 40).background(theme.brass, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("오늘의 출석").font(.system(.headline, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
                    Text("하루 한 번 \(Won.text(100_000))").font(.caption.weight(.medium)).foregroundStyle(theme.inkSecondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("hub.attendance")
            }
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Button {
                claiming = true
                Task { await wallet.claimAttendance(); claiming = false }
            } label: {
                Text(claimed ? "내일 또" : "받기")
                    .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil)
                    .brassButton(prominent: !claimed, compact: true)
            }
            .buttonStyle(.plain)
            .disabled(claimed || claiming)
            .accessibilityIdentifier("hub.attendance.claim")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // 받기 단추(반지름 20)가 카드 모서리를 차지하므로 카드 반지름은 단추 반지름에 여백을 더한 값이다.
        .paperCard(ConcentricCards.button(inset: 14))
    }
}
