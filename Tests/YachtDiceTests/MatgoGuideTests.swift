import Testing
import GameCore
@testable import YachtDice

/// 안내에 적힌 숫자가 엔진 계산과 같아야 한다. 규칙이 바뀌면 이 시험이 안내와의 어긋남을 잡는다.
@Suite("맞고 족보·규칙 안내")
struct MatgoGuideTests {
    private var allItems: [MatgoGuide.Item] {
        (MatgoGuide.jokbo + MatgoGuide.rules(online: true)).flatMap(\.items)
    }

    @Test("족보 줄마다 예시 패를 먹었을 때의 엔진 점수가 줄에 적힌 점수와 같다")
    func 족보_점수() {
        let scored = MatgoGuide.jokbo.flatMap(\.items).filter { $0.points != nil }
        #expect(scored.count >= 12)
        for item in scored {
            let total = MatgoScore.score(item.cards, gukjinAsPi: item.gukjinAsPi).total
            #expect(total == item.points, "\(item.id): 엔진 \(total)점, 안내 \(item.points ?? -1)점")
            #expect(item.value.contains("\(item.points!)점"), "\(item.id)의 값에 점수가 없다")
        }
        let ids = Set(scored.map(\.id))
        for id in ["gwang3", "gwang3bi", "gwang4", "gwang5", "yeol5", "tti5", "pi10", "ssangpi", "gukjin",
                   "godori", "hongdan", "cheongdan", "chodan"] {
            #expect(ids.contains(id), "족보 줄 \(id)이 없다")
        }
    }

    @Test("고 가산 표가 엔진의 스톱 계산과 같다")
    func 고_가산() {
        #expect(MatgoGuide.goExamples.map(\.count) == [1, 2, 3, 4, 5])
        for example in MatgoGuide.goExamples {
            var s = Matgo.deal(deck: HwatuCard.allCases, dealer: 0, nagari: 1, rng: 1)
            s.goCount[0] = example.count
            let preview = Matgo.stopPreview(s, seat: 0)
            #expect(preview.goAdd == example.add && preview.goMultiplier == example.multiplier, "\(example.count)고")
        }
    }

    @Test("배수 절이 엔진의 배수 여섯과 나가리를 모두 덮고, 규칙 숫자가 엔진 상수와 같다")
    func 배수와_숫자() {
        let rules = MatgoGuide.rules(online: false)
        let multipliers = rules.first { $0.id == "multipliers" }?.items.map(\.id) ?? []
        for kind in ["piBak", "gwangBak", "meongTta", "shake", "bomb", "goBak", "nagari"] {
            #expect(multipliers.contains(kind), "배수 \(kind)가 없다")
        }
        let text = rules.flatMap(\.items).map { $0.title + " " + $0.value + " " + $0.detail }.joined(separator: "\n")
        #expect(text.contains("손패 \(Matgo.handSize)장") && text.contains("바닥 \(Matgo.floorSize)장") && text.contains("더미 20장"))
        #expect(text.contains("\(Matgo.goThreshold)점") && text.contains("\(Matgo.maxNagari)배"))
    }

    @Test("온라인 절은 온라인일 때만 있고 점당·앉기·묶음·나가기 금액을 판돈 규칙에서 쓴다")
    func 온라인() throws {
        #expect(!MatgoGuide.rules(online: false).contains { $0.id == "online" })
        let online = try #require(MatgoGuide.rules(online: true).first { $0.id == "online" })
        let text = online.items.map { $0.title + " " + $0.value + " " + $0.detail }.joined(separator: "\n")
        for value in StakeRules.matgoPointValues { #expect(text.contains(Won.text(value)), "점당 \(value)") }
        #expect(text.contains("× 20") && text.contains("× 100") && text.contains("× 7") && text.contains("90초"))
        #expect(text.contains(Won.text(StakeRules.maxHold(for: .matgo, stake: 1_000)!)))
    }

    @Test("모든 줄은 제목과 값이 있고 문장은 ~다로 끝나며 id가 겹치지 않는다")
    func 문구() {
        let items = allItems
        #expect(Set(items.map(\.id)).count == items.count)
        let sections = MatgoGuide.jokbo + MatgoGuide.rules(online: true)
        #expect(Set(sections.map(\.id)).count == sections.count)
        for item in items {
            #expect(!item.title.isEmpty && !item.value.isEmpty, "\(item.id)")
            #expect(item.detail.hasSuffix("다."), "\(item.id): \(item.detail)")
        }
    }
}
