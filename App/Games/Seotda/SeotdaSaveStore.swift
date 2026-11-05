import Foundation
import GameCore
import YachtBot

/// 기기 안 섯다 판 하나의 저장. 엔진 상태와 좌석마다의 컴퓨터 단계(사람 좌석은 nil)를 함께 든다.
struct SeotdaSave: Codable, Equatable, Sendable {
    var state: Seotda.State
    var levels: [BotDifficulty?]
    /// 새 경기를 연(보상 표를 받은) 시각. 서버 최소 진행 시간을 이어 하기에서도 셈한다.
    var began: Date? = nil

    /// 메뉴 이어 하기 카드의 설명. 컴퓨터는 모두 같은 단계로 앉는다.
    var subtitle: String {
        let computers = levels.compactMap { $0 }
        return "컴퓨터 \(computers.count)명 · \((computers.first ?? .normal).displayName)"
    }
}

/// 다른 게임의 저장 칸(`MatchStore`)과 따로 둔다. 섯다는 좌석 수가 바뀌고 수 기록 대신 상태를 저장하기 때문이다.
struct SeotdaSaveStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "seotda.saved"

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func save(_ save: SeotdaSave) {
        defaults.set(try? JSONEncoder().encode(save), forKey: key)
    }

    func load() -> SeotdaSave? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(SeotdaSave.self, from: $0) }
    }

    func clear() { defaults.removeObject(forKey: key) }
}
