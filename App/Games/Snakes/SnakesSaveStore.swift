import Foundation
import GameCore

/// 기기 안 뱀주사위 판 하나의 저장. 엔진 상태(맵·좌석 수가 들어 있다)와 시작 팝업을 닫았는지를 함께 든다.
struct SnakesSave: Codable, Equatable, Sendable {
    var state: Snakes.State
    var introSeen: Bool
    /// 새 경기를 연(보상 표를 받은) 시각. 서버 최소 진행 시간을 이어 하기에서도 셈한다.
    var began: Date? = nil
    /// 미션 기록(직전 내 굴림이 더블이었나, 내려가는 길을 탔나). 예전 저장에는 없다.
    var missions: SnakesMissionTracker? = nil

    /// 메뉴 이어 하기 카드의 설명.
    var subtitle: String { "\(SnakesGuide.title(state.map)) · 컴퓨터 \(state.players - 1)명" }
}

/// 다른 게임의 저장 칸(`MatchStore`)·섯다 저장과 따로 둔다.
struct SnakesSaveStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "snakes.saved"

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func save(_ save: SnakesSave) {
        defaults.set(try? JSONEncoder().encode(save), forKey: key)
    }

    func load() -> SnakesSave? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(SnakesSave.self, from: $0) }
    }

    func clear() { defaults.removeObject(forKey: key) }
}
