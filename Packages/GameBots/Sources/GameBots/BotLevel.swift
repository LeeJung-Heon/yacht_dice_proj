/// 컴퓨터의 세기. 앱은 요트와 같은 `BotDifficulty`를 이것으로 옮겨 넘긴다.
public enum BotLevel: String, CaseIterable, Sendable {
    case easy, normal, hard
}
