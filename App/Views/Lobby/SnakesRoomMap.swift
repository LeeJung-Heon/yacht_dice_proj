import GameCore

/// 방·초대의 전송 값을 같은 맵 이름으로 읽는다. 맵 값이 없는 기존 고정 방은 기본 맵으로 보인다.
enum SnakesRoomMap {
    static func title(_ wire: String?) -> String {
        switch SnakesMapChoice(wire: wire ?? "gym") ?? .map(.gym) {
        case .map(let map): SnakesGuide.title(map)
        case .random: "무작위"
        }
    }
}
