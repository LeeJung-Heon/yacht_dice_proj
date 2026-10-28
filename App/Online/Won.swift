import Foundation

/// 원 금액 표기. 만 원 이상은 "16만 5천 원"처럼 만 단위로, 억 원 이상은 "1억 2345만 원"처럼 억·만 단위로,
/// 그 아래는 "5,000원"처럼 쓴다.
enum Won {
    static func text(_ amount: Int) -> String {
        let n = abs(amount)
        if n >= 100_000_000 {
            let eok = n / 100_000_000, man = n % 100_000_000 / 10_000, rest = n % 10_000
            var parts = ["\(grouped(eok))억"]
            if man > 0 { parts.append("\(man)만") }
            if rest > 0 { parts.append(rest % 1_000 == 0 ? "\(rest / 1_000)천" : grouped(rest)) }
            return parts.joined(separator: " ") + (rest > 0 && rest % 1_000 != 0 ? "원" : " 원")
        }
        guard n >= 10_000 else { return "\(grouped(n))원" }
        let man = n / 10_000, rest = n % 10_000
        if rest == 0 { return "\(grouped(man))만 원" }
        if rest % 1_000 == 0 { return "\(grouped(man))만 \(rest / 1_000)천 원" }
        return "\(grouped(man))만 \(grouped(rest))원"
    }

    /// 증감. 늘면 "+", 줄면 "−"(U+2212)를 붙인다.
    static func signed(_ amount: Int) -> String {
        amount > 0 ? "+" + text(amount) : amount < 0 ? "−" + text(amount) : text(0)
    }

    private static func grouped(_ n: Int) -> String {
        n.formatted(.number.grouping(.automatic).locale(Locale(identifier: "en_US")))
    }
}
