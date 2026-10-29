import SwiftUI

/// 글자 없는 조건 아이콘. 켜면 금색이 되고 VoiceOver는 이름과 켜짐 여부를 읽는다.
struct LobbyFilterBar: View {
    @Binding var filters: LobbyFilters
    @Environment(\.theme) private var theme
    @Environment(\.isNarrowScreen) private var narrowScreen
    @Environment(\.dynamicTypeSize) private var typeSize
    private var compact: Bool { narrowScreen && typeSize.isAccessibilitySize }

    var body: some View {
        HStack(spacing: 8) {
            toggle("person.crop.circle.badge.plus", "빈자리 있는 방", "lobby.filter.openSeat", $filters.openSeat)
            toggle("lock.open.fill", "비밀번호 없는 방", "lobby.filter.noPassword", $filters.noPassword)
            toggle("dollarsign.circle.fill", "내 잔액으로 갈 수 있는 판돈", "lobby.filter.affordable", $filters.affordable)
            Spacer(minLength: 0)
        }
    }

    private func toggle(_ icon: String, _ name: String, _ id: String, _ on: Binding<Bool>) -> some View {
        Button { on.wrappedValue.toggle() } label: {
            Image(systemName: icon).font(compact ? .system(size: 24, weight: .bold) : .body.weight(.bold))
                .foregroundStyle(on.wrappedValue ? theme.brassInk : theme.inkSecondary)
                .frame(width: 44, height: compact ? 44 : 38)
                .background(on.wrappedValue ? theme.brass : LobbyPalette.well, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on.wrappedValue ? [.isSelected] : [])
        .accessibilityIdentifier(id)
    }
}
