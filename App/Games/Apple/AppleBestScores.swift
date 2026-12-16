import Foundation

/// 끝난 혼자 하기 판의 최고 기록. 결과 화면이 읽는다.
struct AppleBestRecord: Equatable, Sendable {
    /// 이 판까지의 최고 점수.
    let score: Int
    /// 이 판이 최고 기록을 새로 세웠는가.
    let isNew: Bool
}

/// 사과 게임 혼자 하기 최고 기록. 서버에 보내지 않고 기기(UserDefaults)에만 두며, 판 크기와 제한 시간마다 따로 센다
/// (기본값이 바뀌어도 예전 기록과 섞이지 않는다). 0점은 기록으로 남기지 않는다.
struct AppleBestScores {
    let defaults: UserDefaults

    /// 저장 키. `apple.best.<열>x<행>.<초>s` 꼴이다(기본 판은 `apple.best.9x14.90s`).
    static func key(columns: Int, rows: Int, seconds: Int) -> String { "apple.best.\(columns)x\(rows).\(seconds)s" }

    /// 저장된 최고 점수. 없으면 nil이다.
    func best(columns: Int, rows: Int, seconds: Int) -> Int? {
        let key = Self.key(columns: columns, rows: rows, seconds: seconds)
        return defaults.object(forKey: key) == nil ? nil : defaults.integer(forKey: key)
    }

    /// 끝난 판의 점수를 기록한다. 저장된 기록(없으면 0)보다 높을 때만 저장한다. 기록이 없고 0점이면 nil이다.
    func record(_ score: Int, columns: Int, rows: Int, seconds: Int) -> AppleBestRecord? {
        let stored = best(columns: columns, rows: rows, seconds: seconds)
        guard score > (stored ?? 0) else { return stored.map { AppleBestRecord(score: $0, isNew: false) } }
        defaults.set(score, forKey: Self.key(columns: columns, rows: rows, seconds: seconds))
        return AppleBestRecord(score: score, isNew: true)
    }
}
