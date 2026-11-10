import SwiftUI
import GameCore

/// 온라인 맞고 한 판. 서버의 공개 투영과 내 손패로 만든 모형을 판 화면에 넘기고, 화면의 선택을 서버 함수로 보낸다.
/// 가위바위보로 선·후를 고르면 서버가 섞어 나눈다. 첫 수 전에 판이 깨지면(무효) 대기실로 돌아간다.
struct MatgoOnlineScreen: View {
    let match: MatgoOnlineMatch
    var onReturn: () -> Void = {}

    var body: some View {
        Group {
            if let model = match.model {
                MatgoTableView(model: model, actions: MatgoSession.actions({ move in
                    Task { await match.send(move) }
                }, leave: {
                    Task {
                        await match.leave()
                        onReturn()
                    }
                }), onAgain: onReturn, clock: MatgoClockReading(turn: { match.clockSession.turnCountdown(for: $0) },
                                                                 away: { match.clockSession.awayCountdown(for: $0) }))
            } else {
                Color.black.opacity(0.9).ignoresSafeArea()
            }
        }
        // 표 화면이 보내기 단추와 명패 배지를 그릴 수 있게 반응을 환경값으로 내려 준다(`@Environment(\.tableReactions)`).
        .environment(\.tableReactions, match.reactions.map { board in TableReactions(board: board, send: { match.sendReaction($0) }) })
        .openingLayer(match.opening, seatNames: match.players.map(\.name), firstLabels: ("선", "후"))
        .overlay { if let reactions = match.reactions { ReactionOverlay(board: reactions) } }
        .clockScreenPresence(match.setOnScreen)
        .onChange(of: match.serverEnd) { _, end in
            if end?.reason == .void { onReturn() }
        }
    }
}
