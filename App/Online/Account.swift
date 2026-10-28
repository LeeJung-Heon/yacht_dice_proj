import Foundation

/// Sign in with Apple 계정의 공개 프로필. 서버 `accounts` 행이다.
struct Account: Codable, Equatable, Sendable {
    let uid: UUID
    let nickname: String?
    let tag: Int?
    let avatarStyle: Int

    enum CodingKeys: String, CodingKey {
        case uid, nickname, tag
        case avatarStyle = "avatar_style"
    }

    /// 남에게 보이는 이름 `닉네임#0042`. 닉네임을 정하기 전이면 nil.
    var displayName: String? {
        guard let nickname, let tag else { return nil }
        return "\(nickname)#\(String(format: "%04d", tag))"
    }
}

/// `complete_account_transfer`가 옮긴 행 수.
struct TransferSummary: Decodable, Equatable, Sendable {
    let matches: Int
    let profiles: Int
    let designs: Int
    let tokens: Int
    var isEmpty: Bool { matches + profiles + designs + tokens == 0 }
}

/// 서버 `account_records` 뷰의 한 줄. 예전 `records`와 같은 모양으로 바꿔 쓴다.
struct AccountRecordRow: Decodable, Equatable, Sendable {
    let uid: UUID
    let game: String
    let wins: Int
    let losses: Int
    let draws: Int

    var recordRow: RecordRow {
        RecordRow(player: uid.uuidString.lowercased(), game: game, wins: wins, losses: losses, draws: draws)
    }
}
