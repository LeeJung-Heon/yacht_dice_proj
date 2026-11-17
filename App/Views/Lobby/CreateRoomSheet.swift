import SwiftUI
import GameCore

/// 방 만들기 팝업. 제목·판돈·인원 수·비밀번호를 같은 색 칸에 두고, 비밀번호를 켜면 그 칸만 짙어진다.
struct CreateRoomSheet: View {
    let game: GameID
    let available: Int?
    let defaultTitle: String
    let onCancel: () -> Void
    let onCreate: (_ title: String, _ stake: Int, _ capacity: Int, _ password: String?, _ snakesMap: SnakesMapChoice?, _ archeryVenue: String?) async -> String?
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var title = ""
    @State private var stake = 100_000
    @State private var capacity = 2
    @State private var snakesMap = SnakesMapChoice.map(.gym)
    @State private var archeryVenue = UserDefaults.standard.string(forKey: "archery.venue") ?? "random"
    @State private var locked = false
    @State private var password = ""
    @State private var busy = false
    @State private var message: String?

    private var passwordValid: Bool { !locked || password.range(of: "^[0-9]{4,8}$", options: .regularExpression) != nil }
    private var titleValid: Bool { (1...20).contains(title.trimmingCharacters(in: .whitespaces).count) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("방 만들기").font(.system(.title3, design: .rounded, weight: .heavy)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader).accessibilityIdentifier("create.heading")
            field("방 제목") {
                TextField("방 제목", text: $title)
                    .textFieldStyle(.plain).font(.body.weight(.semibold)).foregroundStyle(theme.ink)
                    .padding(10).background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: fieldMetrics.innerRadius))
                    .submitLabel(.done)
                    .onChange(of: title) { _, v in if v.count > 20 { title = String(v.prefix(20)) } }
                    .accessibilityIdentifier("create.title")
                    .accessibilityLabel("방 제목").accessibilityHint("스무 글자까지 입력한다")
            }
            field(game == .matgo ? "점당" : "판돈") {
                StakePicker(available: available, selection: $stake, idPrefix: "create.stake", game: game)
            }
            if let available, let required = StakeRules.shortfall(for: game, available: available) {
                Text("보유금이 가장 낮은 판돈의 최대 금액보다 적다\n필요한 돈 🪙 \(Won.text(required))")
                    .font(.footnote.weight(.semibold)).foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: fieldMetrics.innerRadius))
                    .accessibilityIdentifier("createRoom.shortfall")
            }
            if game == .snakes { field("맵") { mapPicker } }
            if game == .archery { field("사로") { venuePicker } }
            field("인원 수") {
                (dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))) {
                    ForEach(RoomCapacity.options(for: game), id: \.self) { count in
                        let tournament = RoomCapacity.isTournament(game: game, capacity: count)
                        Button { capacity = count } label: {
                            Text(tournament ? "\(count)명 · 토너먼트" : "\(count)명")
                                .font(.subheadline.weight(.heavy))
                                .foregroundStyle(capacity == count ? theme.brassInk : theme.ink)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .padding(.horizontal, 6)
                                .background(capacity == count ? theme.brass : LobbyPalette.well,
                                            in: RoundedRectangle(cornerRadius: fieldMetrics.innerRadius))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tournament ? "\(count)명, 토너먼트" : "\(count)명")
                        .accessibilityAddTraits(capacity == count ? [.isSelected] : [])
                        .accessibilityIdentifier("create.capacity.\(count)")
                    }
                }
            }
            field("비밀번호", deep: locked) {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("비밀번호 걸기", isOn: $locked).font(.subheadline.weight(.semibold)).foregroundStyle(theme.ink)
                        .tint(theme.brass).accessibilityIdentifier("create.password.toggle")
                    if locked {
                        SecureField("숫자 4–8자리", text: $password)
                            .keyboardType(.numberPad).textFieldStyle(.plain).font(.body.weight(.semibold)).foregroundStyle(theme.ink)
                            .padding(10).background(LobbyPalette.well, in: RoundedRectangle(cornerRadius: fieldMetrics.innerRadius))
                            .onChange(of: password) { _, v in password = String(v.filter(\.isNumber).prefix(8)) }
                            .accessibilityIdentifier("create.password")
                            .accessibilityLabel("방 비밀번호").accessibilityHint("숫자 4자리에서 8자리를 입력한다")
                    }
                }
            }
            if let message { Text(message).font(.footnote.weight(.semibold)).foregroundStyle(theme.error) }
            // 큰 글자에서는 두 단추를 위아래로 쌓아 글자가 잘리지 않게 한다.
            (dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))) {
                Button(action: onCancel) { Text("취소").frame(maxWidth: .infinity).brassButton(prominent: false) }
                    .buttonStyle(.plain).accessibilityIdentifier("create.cancel")
                Button {
                    busy = true
                    Task {
                        message = await onCreate(title.trimmingCharacters(in: .whitespaces), stake, capacity, locked ? password : nil,
                                                 game == .snakes ? snakesMap : nil, game == .archery ? archeryVenue : nil)
                        busy = false
                    }
                } label: { Text("방 만들기").frame(maxWidth: .infinity).brassButton(prominent: true) }
                    .buttonStyle(.plain)
                    .disabled(busy || !titleValid || !passwordValid || (available.map { StakeRules.minimumBalance(for: game, stake: stake) > $0 } ?? true))
                    .accessibilityIdentifier("create.submit")
                    .accessibilityHint("선택한 조건으로 대기실을 만든다")
            }
        }
        .onAppear {
            title = defaultTitle
            if let available, let fallback = StakeRules.defaultStake(for: game, available: available) {
                stake = fallback
            } else if !StakeRules.options(for: game).contains(stake), let first = StakeRules.options(for: game).first {
                stake = first
            }
        }
    }

    private let fieldMetrics = ConcentricCard(innerRadius: 12, inset: 10)

    private var venuePicker: some View {
        MenuMapPicker(keys: ["random"] + ArcheryVenue.allCases.map(\.rawValue),
                      selection: $archeryVenue, identifier: "create.archeryVenues", itemPrefix: "create.archeryVenue",
                      title: { ArcheryVenue(rawValue: $0)?.title ?? "무작위" }) { key in
            if let url = Bundle.main.url(forResource: "\(key)-thumb", withExtension: "jpg"),
               let image = UIImage(contentsOfFile: url.path) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "shuffle").frame(maxWidth: .infinity, maxHeight: .infinity).background(theme.leather)
            }
        }
    }

    private var mapPicker: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2), spacing: 8) {
            ForEach(Snakes.MapID.allCases.map(SnakesMapChoice.map) + [.random], id: \.self) { choice in
                let selected = snakesMap == choice
                Button { snakesMap = choice } label: {
                    HStack(spacing: 6) {
                        Text(SnakesRoomMap.title(choice.wire)).font(.caption.weight(.heavy))
                            .fixedSize(horizontal: false, vertical: true)
                        if selected { Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)) }
                    }
                    .foregroundStyle(selected ? theme.brassInk : theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 44).padding(8)
                    .background(selected ? theme.brass : LobbyPalette.well, in: RoundedRectangle(cornerRadius: fieldMetrics.innerRadius))
                }
                .buttonStyle(.plain).accessibilityAddTraits(selected ? [.isSelected] : [])
                .accessibilityIdentifier("create.snakesMap.\(choice.wire)")
            }
        }
    }

    private func field(_ label: String, deep: Bool = false, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.caption.weight(.heavy)).foregroundStyle(deep ? theme.ivory : theme.inkSecondary)
                .accessibilityHidden(label == "방 제목")
            content()
        }
        .padding(fieldMetrics.inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(deep ? LobbyPalette.fieldDeep : LobbyPalette.field, in: RoundedRectangle(cornerRadius: fieldMetrics.outerRadius))
        .animation(.easeOut(duration: 0.2), value: deep)
    }
}
