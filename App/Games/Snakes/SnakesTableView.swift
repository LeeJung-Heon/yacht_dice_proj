import SwiftUI
import GameCore

struct SnakesTableView: View {
    let model: SnakesTableModel
    let onAction: (SnakesTableAction) -> Void
    let onPresented: () -> Void
    let onAgain: () -> Void
    let clock: SnakesClockReading?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.tableReactions) private var reactions
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption2) private var seatTextSize: CGFloat = 11
    @State private var playback: SnakesPlayback
    @State private var guide = false
    @State private var leaving = false
    @State private var top = false
    @State private var expanded = false
    @State private var loading = SnakesLoading()

    init(model: SnakesTableModel, onAction: @escaping (SnakesTableAction) -> Void,
         onPresented: @escaping () -> Void = {}, onAgain: @escaping () -> Void = {}, clock: SnakesClockReading? = nil) {
        self.model = model; self.onAction = onAction; self.onPresented = onPresented; self.onAgain = onAgain
        self.clock = clock
        _playback = State(initialValue: SnakesPlayback(model: model, onPresented: onPresented))
    }

    private var large: Bool { typeSize.isAccessibilitySize }
    private var reduced: Bool { reduceMotion || ProcessInfo.processInfo.arguments.contains("-snakesReduceMotion") }
    private var shown: SnakesTableModel { playback.model }

    var body: some View {
        Group {
            if let result = shown.result, !playback.isPlaying {
                SnakesResultView(model: shown, result: result, onAgain: onAgain, onLeave: { onAction(.leave) })
            } else {
                VStack(spacing: large ? 8 : 12) {
                    header
                    seats
                    VStack(spacing: 0) {
                        Group {
                            if expanded { Color.clear }
                            else { SnakesBoardView(loading: loading, onReady: { loading.rendered(reduced: reduced) { playback.synchronize(playback.model, notify: true) } }, playback: playback, top: top) }
                        }.frame(maxWidth: .infinity,maxHeight: .infinity)
                        boardTools
                    }.frame(maxWidth: .infinity,maxHeight: .infinity)
                    controls
                }.padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 8)
                .background { SnakesStyle.paper.ignoresSafeArea() }
                .accessibilityHidden(model.showsIntro || (leaving && model.online != nil))
                .overlay {
                    if model.showsIntro { SnakesIntroView(map: model.map) { onAction(.dismissIntro) } }
                }
            }
        }
        .overlay {
            if loading.visible, shown.result == nil {
                SceneLoadingCover(identifier: "snakes.loading", title: SnakesGuide.title(model.map),
                    background: SnakesLoadingArt.image("snakes-loading-\(model.map.rawValue).jpg"),
                    accent: RGB(hex: SnakesPalette.of(model.map).up).color, failed: loading.failed,
                    retry: { loading.attempt += 1 }, leave: requestLeave) {
                        SnakesLoadingIndicator(accent: RGB(hex: SnakesPalette.of(model.map).up).color, reduced: reduced)
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityAddTraits(.isModal)
                    .accessibilityHidden(leaving)
                    .accessibilityLabel("\(SnakesGuide.title(model.map)) 판을 준비하고 있다")
                    .accessibilityIdentifier("snakes.loading")
            }
        }
        .overlay {
            if leaving, let online = model.online { onlineLeave(stake: online.stake) }
        }
        .foregroundStyle(SnakesStyle.ink).background(SnakesStyle.paper.ignoresSafeArea())
        .preferredColorScheme(.light)
        .preference(key: LightGameSurfacePreference.self,value: true)
        .sheet(isPresented: $guide) { SnakesGuideView(map: model.map) }
        .sheet(isPresented: $expanded) {
            VStack {
                HStack { Text(SnakesGuide.title(model.map)).font(.headline); Spacer(); Button("닫기") { expanded = false } }.padding()
                SnakesBoardView(playback: playback, top: true)
            }.background(SnakesStyle.paper).preferredColorScheme(.light)
        }
        .alert("판에서 나가겠는가?", isPresented: Binding(get: { leaving && model.online == nil }, set: { leaving = $0 })) {
            Button("취소", role: .cancel) {}
            Button("나가기", role: .destructive) { onAction(.leave) }
        } message: {
            Text("진 것으로 끝나고 이어 하기가 지워진다.")
        }
        .onChange(of: model, initial: true) { _, target in if !loading.ready || target.map != playback.model.map { playback.synchronize(target) }
            else { playback.receive(target, reduced: reduced) } }
        .onChange(of: reduced) { _, value in playback.setReduceMotion(value) }
        .onDisappear { playback.cancel(); loading.cancel() }
    }

    private func requestLeave() {
        if model.online?.isFinished == true { onAction(.leave) } else { leaving = true }
    }

    private var header: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                // 끝난 온라인 판(정산을 기다리는 몇 초)은 잃을 판돈이 없으므로 확인 없이 대기실로 간다.
                Button(action: requestLeave) {
                    Image(systemName: "chevron.left").frame(width: 44, height: 44)
                }
                    .accessibilityLabel("나가기").accessibilityIdentifier("snakes.leave")
                Spacer(minLength: 0)
                Text(SnakesGuide.title(model.map)).font(large ? .caption.bold() : .title3.bold())
                    .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader).accessibilityIdentifier("snakes.table")
                Spacer(minLength: 0)
                if let reactions {
                    ReactionButton(canSend: reactions.board.canSend) { _ = reactions.send($0) }
                }
                Button { guide = true } label: { Image(systemName: "questionmark.circle").frame(width: 44, height: 44) }
                    .accessibilityLabel("규칙").accessibilityIdentifier("snakes.rules")
            }.buttonStyle(.plain).font(.system(size: 21,weight: .semibold))
            MatchStakeChip(game: .snakes, stake: model.online?.stake)
        }
    }

    private var scrollsSeats: Bool { large && shown.seats.contains { $0.name.count > 8 } }

    @ViewBuilder private var seats: some View {
        if scrollsSeats {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 8) { seatCards }
                    .padding(.top, 10)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: 164)
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: large ? 2 : shown.seats.count), spacing: 8) {
                seatCards
            }
        }
    }

    private var seatCards: some View {
        ForEach(shown.seats) { seat in
            VStack(spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: SnakesStyle.symbol(seat.token)).font(.system(size: 16, weight: .bold))
                        .foregroundStyle(SnakesStyle.color(seat.seat)).accessibilityHidden(true)
                    if large { Text(seat.name).font(.system(size: min(seatTextSize, 28), weight: .bold)).fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(seat.name + SeatMoneyText.reading(seat.money))
                        .accessibilityIdentifier("snakes.seat.\(seat.seat)") }
                    else { Spacer(minLength: 0) }
                    if seat.isTurn { Image(systemName: "smallcircle.filled.circle").font(.system(size: 12)).accessibilityHidden(true) }
                    if seat.left {
                        Image(systemName: "rectangle.portrait.and.arrow.right").font(.system(size: 13, weight: .bold))
                            .accessibilityLabel("\(seat.name), 나감").accessibilityIdentifier("snakes.seat.\(seat.seat).left")
                    } else if !seat.isComputer, let online = model.online {
                        let present = online.present[seat.seat] == true
                        Image(systemName: present ? "circle.fill" : "circle")
                            .font(.system(size: 8, weight: .bold)).foregroundStyle(present ? SnakesStyle.green : SnakesStyle.secondary)
                            .accessibilityLabel("\(seat.name), 접속 상태").accessibilityValue(present ? "접속 중" : "접속 끊김")
                            .accessibilityIdentifier("snakes.seat.\(seat.seat).present")
                    }
                }
                if !large { Text(seat.name).font(.caption.bold()).fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .ignore)
                        .accessibilityLabel(seat.name + SeatMoneyText.reading(seat.money))
                        .accessibilityIdentifier("snakes.seat.\(seat.seat)") }
                SeatMoneyText(money: seat.money, seat: seat.seat,
                              font: large ? .system(size: min(seatTextSize, 24), weight: .semibold) : .caption2.weight(.semibold))
                    .accessibilityHidden(true)
                Text("\(seat.cell)칸")
                    .font(large ? .system(size: min(seatTextSize, 24)).monospacedDigit() : .caption2.monospacedDigit())
                    .foregroundStyle(SnakesStyle.secondary)
                    .accessibilityIdentifier("snakes.seat.\(seat.seat).cell")
                if !seat.left, let away = clock?.away(seat.seat) {
                    Color.clear.awayBadge(away, seat: seat.seat, name: seat.name)
                }
            }
            .frame(maxWidth: .infinity).padding(large ? 8 : 10)
            .background(seat.isTurn ? Color(red: 1, green: 0.95, blue: 0.82) : SnakesStyle.well.opacity(0.6), in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(seat.isTurn ? SnakesStyle.gold : .clear, lineWidth: 2) }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(SnakesStyle.tokenName(seat.token)), \(seat.isTurn ? "차례" : "")")
            .clockRing(seat.left ? nil : clock?.turn(seat.seat), seat: seat.seat, ink: SnakesStyle.green)
            .reactionBadge(reactions?.board.badge(for: seat.seat)?.emoji, seat: seat.seat)
            .opacity(seat.left ? 0.45 : 1)
            .frame(width: scrollsSeats ? 320 : nil)
        }
    }

    private func onlineLeave(stake: Int) -> some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea().onTapGesture { leaving = false }.accessibilityHidden(true)
            VStack(spacing: 16) {
                Text("−\(SnakesStyle.money(stake))").font(.title2.bold().monospacedDigit())
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("잃을 판돈 \(SnakesStyle.money(stake))").accessibilityIdentifier("snakes.leave.stake")
                SnakesButton(title: "나가기", id: "snakes.leave.confirm", prominent: true) {
                    leaving = false
                    onAction(.leave)
                }
                SnakesButton(title: "계속", id: "snakes.leave.continue") { leaving = false }
            }
            .padding(20).frame(maxWidth: 430)
            .background(SnakesStyle.paper, in: RoundedRectangle(cornerRadius: 40)).padding(20)
            .accessibilityAddTraits(.isModal).accessibilityAction(.escape) { leaving = false }
        }
    }

    private var boardTools: some View {
        HStack {
            Button(top ? "기울여서" : "위에서") { top.toggle() }.accessibilityIdentifier("snakes.camera")
            Spacer()
            if let waves = shown.wavesIn {
                Label("\(waves)", systemImage: "water.waves").accessibilityLabel("파도까지 \(waves)바퀴")
                    .accessibilityIdentifier("snakes.wavesIn")
                    .foregroundStyle(playback.waveWarning ? SnakesStyle.green : SnakesStyle.secondary)
                    .padding(5).background(playback.waveWarning ? SnakesStyle.gold : .clear, in: Capsule())
            }
            Spacer()
            Button { expanded = true } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                .accessibilityLabel("크게 보기").accessibilityIdentifier("snakes.expand")
        }.font(.caption2.bold()).buttonStyle(.plain).frame(minHeight: 44).padding(.horizontal, 10)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            SnakesDiceView(playback: playback).frame(maxWidth: .infinity).frame(height: large ? 120 : 112)
            SnakesButton(title: "굴리기", id: "snakes.roll", prominent: true,
                         enabled: loading.ready && model.canRoll && !playback.isPlaying && !model.showsIntro) { onAction(.roll) }
                .frame(width: large ? 126 : 104)
        }.padding(12).background(SnakesStyle.well, in: RoundedRectangle(cornerRadius: 32))
    }
}
