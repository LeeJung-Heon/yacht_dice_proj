import Foundation

/// 서버가 나를 대기실에서 뺀 까닭(`take_room_notice`). 지금은 보유금이 그 방의 최대 판돈보다 적을 때(`funds`)뿐이다.
/// 받으면 서버가 내 알림을 모두 지우므로 한 번만 온다.
struct RoomNotice: Decodable, Equatable, Sendable {
    let reason: String
    let game: String
    let title: String
    /// 그 방의 판돈(맞고는 점당).
    let stake: Int
    /// 그 방에 앉는 데 필요한 돈(최대 판돈).
    let required: Int
    /// 빠질 때의 내 쓸 수 있는 돈.
    let balance: Int

    static let alertTitle = "방에서 나왔다"

    /// 알림 본문. 모르는 까닭이면 돈 이야기를 하지 않는다.
    var message: String {
        guard reason == "funds" else { return "이 방에 더 앉아 있을 수 없다." }
        return "보유금이 이 방의 최대 판돈보다 적다. 필요한 돈 🪙 \(Won.text(required)), 내 돈 🪙 \(Won.text(balance))"
    }
}
