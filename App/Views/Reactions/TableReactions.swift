import SwiftUI

/// 맞고·섯다·뱀주사위의 표 화면이 이모티콘 단추와 명패 배지를 그릴 때 읽는 길. 온라인 화면이 환경값으로 내려 주고,
/// 컴퓨터 대전과 사람 상대가 없는 판에는 없다(nil).
/// - 명패 배지: `board.badge(for: 좌석)?.emoji`를 `.reactionBadge(_:seat:)`에 넘긴다.
/// - 보내기 단추: `ReactionButton(canSend: board.canSend) { send($0) }`.
struct TableReactions {
    let board: ReactionBoard
    /// 이모티콘 하나를 보낸다. 간격·판정에 걸리거나 내가 자리에서 일어났으면(나갔으면) 거짓이다.
    let send: @MainActor (String) -> Bool
}

private struct TableReactionsKey: EnvironmentKey {
    static let defaultValue: TableReactions? = nil
}

extension EnvironmentValues {
    var tableReactions: TableReactions? {
        get { self[TableReactionsKey.self] }
        set { self[TableReactionsKey.self] = newValue }
    }
}
