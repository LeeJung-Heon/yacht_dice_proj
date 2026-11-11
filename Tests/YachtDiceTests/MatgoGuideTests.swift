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
            // 쌍피·국진의 1점은 다른 피 8장을 더한 예시의 점수이므로 값은 "피 2장"이다.
            if !["ssangpi", "gukjin"].contains(item.id) {
                #expect(item.value.contains("\(item.points!)점"), "\(item.id)의 값에 점수가 없다")
            }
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
        #expect(!text.contains("× 20") && text.contains("× 100") && !text.contains("× 7") && text.contains("90초"))
        #expect(text.contains(Won.text(StakeRules.maxHold(for: .matgo, stake: 1_000)!)))
    }

    private func item(_ id: String) -> MatgoGuide.Item? { allItems.first { $0.id == id } }

    @Test("쌍피와 국진은 값이 피 2장이다")
    func 쌍피_값() {
        #expect(item("ssangpi")?.value == "피 2장" && item("gukjin")?.value == "피 2장")
        #expect(MatgoScore.score([.m11Ssangpi], gukjinAsPi: false).piCount == 2)
        #expect(MatgoScore.score([.m09Yeol], gukjinAsPi: true).piCount == 2)
    }

    @Test("마지막 차례: 고 없이 7점 이상이면 자동 스톱이고, 고를 부른 뒤 점수가 그대로면 나가리이며 안내가 둘 다 말한다")
    func 마지막_차례() throws {
        func lastTurn(goCount: Int) -> Matgo.State {
            var s = Matgo.State(dealer: 0, hands: [[.m02Pi1], []], floor: [], deck: [.m03Pi1], nagari: 1, rng: 1)
            s.captured[0] = [.m01Gwang, .m03Gwang, .m08Gwang, .m11Gwang, .m12Gwang]
            s.goCount[0] = goCount
            s.goScore[0] = goCount > 0 ? Matgo.score(s, seat: 0).total : 0
            return Matgo.apply(.play(.m02Pi1, shake: false), to: s)
        }
        #expect(lastTurn(goCount: 0).phase == .finished(winner: 0, chongtong: false))
        let afterGo = lastTurn(goCount: 1)
        #expect(afterGo.nagari == 2 && Matgo.result(afterGo) == nil)
        let auto = try #require(item("autoStop"))
        #expect(auto.detail.contains("저절로 스톱") && auto.detail.contains("나가리"))
        #expect(try #require(item("nagariHow")).detail.contains("고를 부르고"))
    }

    @Test("받는 돈 설명은 배수까지 말하고, 세 번 초과는 점수와 상관없이 나가기와 같은 돈이다")
    func 온라인_돈_문구() throws {
        let point = try #require(item("point")).detail
        #expect(point.contains("먹은 패 점수") && point.contains("고 가산") && point.contains("모든 배수") && point.contains("점당"))
        let clock = try #require(item("clock")).detail
        #expect(clock.contains("점수와 상관없이") && clock.contains("나가기와 같은 돈"))
    }

    @Test("온라인 배율이 판돈 규칙과 같고 배수 줄이 엔진 배수 이름과 경계에 맞는다")
    func 엔진_경계() throws {
        for value in StakeRules.matgoPointValues {
            #expect(StakeRules.minimumBalance(for: .matgo, stake: value) == value * 100)
            #expect(StakeRules.maxHold(for: .matgo, stake: value) == value * 100)
        }
        #expect(try #require(item("seat")).value == "점당 × \(StakeRules.minimumBalance(for: .matgo, stake: 1))")
        #expect(try #require(item("hold")).value == "점당 × \(try #require(StakeRules.maxHold(for: .matgo, stake: 1)))")
        // 나가면(시간 초과·자리 비움 포함) 그 판의 최대 금액을 낸다.
        let leave = try #require(item("leave"))
        #expect(leave.value == "점당 × \(try #require(StakeRules.maxHold(for: .matgo, stake: 1)))")
        #expect(leave.detail.contains("100배") && !leave.detail.contains("7배") && leave.detail.contains("무효"))
        let multipliers = try #require(MatgoGuide.rules(online: false).first { $0.id == "multipliers" }).items
        for line in multipliers where line.id != "nagari" {
            #expect(MatgoMultiplier(rawValue: line.id) != nil, "\(line.id)는 엔진 배수가 아니다")
        }
        func preview(mine: [HwatuCard], theirs: [HwatuCard]) -> [MatgoMultiplier] {
            var s = Matgo.deal(deck: HwatuCard.allCases, dealer: 0, nagari: 1, rng: 1)
            s.captured = [mine, theirs]
            return Matgo.stopPreview(s, seat: 0).multipliers
        }
        let tenPi: [HwatuCard] = [.m01Pi1, .m01Pi2, .m02Pi1, .m02Pi2, .m03Pi1, .m03Pi2, .m04Pi1, .m04Pi2, .m05Pi1, .m05Pi2]
        let theirPi: [HwatuCard] = [.m06Pi1, .m06Pi2, .m07Pi1, .m07Pi2, .m08Pi1, .m08Pi2, .m09Pi1, .m09Pi2]
        #expect(try #require(item("piBak")).detail.contains("7장 이하"))
        #expect(preview(mine: tenPi, theirs: Array(theirPi.prefix(7))).contains(.piBak))
        #expect(!preview(mine: tenPi, theirs: theirPi).contains(.piBak))
        let yeols: [HwatuCard] = [.m02Yeol, .m04Yeol, .m05Yeol, .m06Yeol, .m07Yeol, .m08Yeol, .m10Yeol]
        #expect(try #require(item("meongTta")).detail.contains("7장 이상"))
        #expect(preview(mine: yeols, theirs: []).contains(.meongTta))
        #expect(!preview(mine: Array(yeols.prefix(6)), theirs: []).contains(.meongTta))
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
