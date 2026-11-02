import SwiftUI
import GameCore

/// 맞고 한 판. 판 세션(`OnlineMatch<Matgo>`)의 엔진 상태를 `MatgoSession`으로 화면 모형으로 옮겨 판 화면에 넘기고,
/// 화면의 선택을 수로 보낸다. 가위바위보로 선·후를 고른 뒤 판이 시작된다.
struct MatgoScreen: View {
    let match: OnlineMatch<Matgo>
    var onReturn: () -> Void = {}
    var onAgain: () -> Void = {}
    @Environment(WalletStore.self) private var wallet: WalletStore?

    private var mySeat: Int { match.localSeat ?? 0 }

    private var seats: [MatgoSession.Seat] {
        match.participants.enumerated().map { seat, participant in
            MatgoSession.Seat(name: participant.displayName, avatarStyle: seat,
                              money: participant.isHuman ? wallet?.status?.balance : nil)
        }
    }

    private var model: MatgoTableModel {
        var model = MatgoSession.model(match.state, mySeat: mySeat, players: seats)
        // 컴퓨터를 이기면 받은 보상을 결과에 보인다.
        if case .versusBot = match.mode, model.result?.winner == mySeat, let reward = wallet?.lastReward {
            model.result?.money = reward.paid
        }
        // 컴퓨터가 생각하는 동안이나 차례가 아닐 때는 손패를 막는다.
        if !match.isLocalTurn { model.isMyTurn = false }
        return model
    }

    var body: some View {
        MatgoTableView(model: model, actions: MatgoSession.actions({ move in
            Task { await match.play(move) }
        }, leave: onReturn), onAgain: onAgain)
        .openingLayer(match.opening, seatNames: match.participants.map(\.displayName), firstLabels: ("선", "후"))
        .clockScreenPresence(match.setOnScreen)
    }
}

/// 맞고 메뉴. 컴퓨터 단계를 고르면 판을 열고, "화투 그림 출처"는 시트로 연다. 온라인 카드는 맞고 로비로 간다.
struct MatgoMenuScreen: View {
    let container: AppContainer
    @State private var showingCredits = false
    @State private var showingGuide = false

    private var resume: (subtitle: String, action: () -> Void)? {
        guard let saved = container.savedRecord, saved.game == Matgo.id else { return nil }
        return (saved.mode.title, { container.resumeSavedGame() })
    }

    var body: some View {
        MatgoMenu(onStart: { container.startMatgoBot($0) }, onBack: { container.returnToHub() },
                  onAttribution: { showingCredits = true }, onOnline: { container.showLobby(.matgo) },
                  onGuide: { showingGuide = true }, resume: resume)
            .sheet(isPresented: $showingCredits) {
                NavigationStack { HwatuCreditsView() }.environment(\.theme, Theme.felt).preferredColorScheme(.dark)
            }
            .sheet(isPresented: $showingGuide) { MatgoGuideView(online: true) }
    }
}
