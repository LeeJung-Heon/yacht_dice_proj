import Foundation

/// 화투 앞면 48장. ID는 다듬은 위키미디어 패 그림 파일 이름(`01-gwang` 등)과 같고, 서버 맞고 판정도 같은 ID를 쓴다.
public enum HwatuCard: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case m01Gwang = "01-gwang", m01Hongdan = "01-hongdan", m01Pi1 = "01-pi-1", m01Pi2 = "01-pi-2"
    case m02Yeol = "02-yeol", m02Hongdan = "02-hongdan", m02Pi1 = "02-pi-1", m02Pi2 = "02-pi-2"
    case m03Gwang = "03-gwang", m03Hongdan = "03-hongdan", m03Pi1 = "03-pi-1", m03Pi2 = "03-pi-2"
    case m04Yeol = "04-yeol", m04Chodan = "04-chodan", m04Pi1 = "04-pi-1", m04Pi2 = "04-pi-2"
    case m05Yeol = "05-yeol", m05Chodan = "05-chodan", m05Pi1 = "05-pi-1", m05Pi2 = "05-pi-2"
    case m06Yeol = "06-yeol", m06Cheongdan = "06-cheongdan", m06Pi1 = "06-pi-1", m06Pi2 = "06-pi-2"
    case m07Yeol = "07-yeol", m07Chodan = "07-chodan", m07Pi1 = "07-pi-1", m07Pi2 = "07-pi-2"
    case m08Gwang = "08-gwang", m08Yeol = "08-yeol", m08Pi1 = "08-pi-1", m08Pi2 = "08-pi-2"
    case m09Yeol = "09-yeol", m09Cheongdan = "09-cheongdan", m09Pi1 = "09-pi-1", m09Pi2 = "09-pi-2"
    case m10Yeol = "10-yeol", m10Cheongdan = "10-cheongdan", m10Pi1 = "10-pi-1", m10Pi2 = "10-pi-2"
    case m11Gwang = "11-gwang", m11Ssangpi = "11-ssangpi", m11Pi1 = "11-pi-1", m11Pi2 = "11-pi-2"
    case m12Gwang = "12-gwang", m12Yeol = "12-yeol", m12Tti = "12-tti", m12Ssangpi = "12-ssangpi"

    public enum Kind: String, Codable, Sendable { case gwang, yeol, tti, ssangpi, pi }
    public enum Dan: String, Codable, Sendable { case hong, cheong, cho }

    public var id: String { rawValue }
    public init?(id: String) { self.init(rawValue: id) }

    public var month: Int { Int(rawValue.prefix(2))! }

    public var kind: Kind {
        let name = rawValue.dropFirst(3)
        if name == "gwang" { return .gwang }
        if name == "yeol" { return .yeol }
        if name == "ssangpi" { return .ssangpi }
        if name.hasPrefix("pi") { return .pi }
        return .tti
    }

    /// 띠가 드는 단. 12월 띠는 단에 들지 않는다.
    public var dan: Dan? {
        switch rawValue.dropFirst(3) {
        case "hongdan": .hong
        case "cheongdan": .cheong
        case "chodan": .cho
        default: nil
        }
    }

    public var isBiGwang: Bool { self == .m12Gwang }
    public var isGodoriBird: Bool { [.m02Yeol, .m04Yeol, .m08Yeol].contains(self) }
    /// 9월 열끗. 먹을 때 열끗과 쌍피 중 하나로 쓴다.
    public var isGukjin: Bool { self == .m09Yeol }

    public var spokenName: String {
        let kindName = switch kind {
        case .gwang: isBiGwang ? "비광" : "광"
        case .yeol: "열끗"
        case .tti: switch dan { case .hong: "홍단"; case .cheong: "청단"; case .cho: "초단"; case nil: "띠" }
        case .ssangpi: "쌍피"
        case .pi: "피"
        }
        return "\(month)월 \(kindName)"
    }
}
