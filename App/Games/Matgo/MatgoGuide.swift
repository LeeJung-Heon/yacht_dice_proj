import Foundation
import GameCore

/// 맞고 족보·규칙 안내의 내용. 판 위 "족보" 단추와 메뉴 카드가 여는 시트가 이 절·줄을 그린다.
/// 족보 줄의 `points`는 `cards`를 먹었을 때의 엔진 점수이고, 숫자는 시험이 엔진에 견주어 묶는다.
enum MatgoGuide {
    struct Item: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        /// 짧은 값(점수·배수·장수).
        let value: String
        /// 한 문장 설명.
        let detail: String
        /// 줄 옆에 그리는 패.
        var cards: [HwatuCard] = []
        /// 족보 줄이면 `cards`를 먹었을 때의 점수. 규칙 줄은 nil.
        var points: Int? = nil
        var gukjinAsPi = false
    }

    struct Section: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        let items: [Item]
    }

    /// 고 가산 표: 고 횟수, 더하는 점수, 곱하는 배수.
    static let goExamples: [(count: Int, add: Int, multiplier: Int)] = [(1, 1, 1), (2, 2, 1), (3, 2, 2), (4, 2, 4), (5, 2, 8)]

    private static let tenPi: [HwatuCard] = [.m01Pi1, .m01Pi2, .m02Pi1, .m02Pi2, .m03Pi1, .m03Pi2, .m04Pi1, .m04Pi2, .m05Pi1, .m05Pi2]

    static let jokbo: [Section] = [
        Section(id: "gwang", title: "광", items: [
            Item(id: "gwang3", title: "광 3장", value: "3점", detail: "광은 1·3·8·11·12월에 한 장씩 있다.",
                 cards: [.m01Gwang, .m03Gwang, .m08Gwang], points: 3),
            Item(id: "gwang3bi", title: "비광 낀 3장", value: "2점", detail: "12월 광(비광)이 끼면 석 장이어도 2점이다.",
                 cards: [.m01Gwang, .m03Gwang, .m12Gwang], points: 2),
            Item(id: "gwang4", title: "광 4장", value: "4점", detail: "비광이 끼어도 넉 장이면 4점이다.",
                 cards: [.m01Gwang, .m03Gwang, .m08Gwang, .m11Gwang], points: 4),
            Item(id: "gwang5", title: "광 5장", value: "15점", detail: "다섯 장을 모두 모으면 15점이다.",
                 cards: [.m01Gwang, .m03Gwang, .m08Gwang, .m11Gwang, .m12Gwang], points: 15),
        ]),
        Section(id: "yeol", title: "열끗", items: [
            Item(id: "yeol5", title: "열끗 5장", value: "1점", detail: "5장에 1점이고 한 장 더할 때마다 1점씩 오른다.",
                 cards: [.m05Yeol, .m06Yeol, .m07Yeol, .m10Yeol, .m12Yeol], points: 1),
        ]),
        Section(id: "tti", title: "띠", items: [
            Item(id: "tti5", title: "띠 5장", value: "1점", detail: "5장에 1점이고 한 장 더할 때마다 1점씩 오른다.",
                 cards: [.m01Hongdan, .m02Hongdan, .m04Chodan, .m05Chodan, .m06Cheongdan], points: 1),
            Item(id: "tti12", title: "12월 띠", value: "단 없음", detail: "12월 띠는 띠 장수에는 들지만 홍단·청단·초단에는 들지 않는다.",
                 cards: [.m12Tti]),
        ]),
        Section(id: "pi", title: "피", items: [
            Item(id: "pi10", title: "피 10장", value: "1점", detail: "10장에 1점이고 한 장 더할 때마다 1점씩 오른다.",
                 cards: tenPi, points: 1),
            Item(id: "ssangpi", title: "쌍피", value: "피 2장", detail: "11월·12월 쌍피는 한 장을 피 두 장으로 센다.",
                 cards: Array(tenPi.prefix(8)) + [.m11Ssangpi], points: 1),
            Item(id: "gukjin", title: "국진(9월 열끗)", value: "피 2장", detail: "9월 열끗은 먹을 때 열끗이나 쌍피 가운데 하나로 쓴다.",
                 cards: Array(tenPi.prefix(8)) + [.m09Yeol], points: 1, gukjinAsPi: true),
        ]),
        Section(id: "sets", title: "고도리와 단", items: [
            Item(id: "godori", title: "고도리", value: "5점", detail: "2·4·8월 새가 그려진 열끗 석 장이다.",
                 cards: [.m02Yeol, .m04Yeol, .m08Yeol], points: 5),
            Item(id: "hongdan", title: "홍단", value: "3점", detail: "1·2·3월 붉은 띠 석 장이다.",
                 cards: [.m01Hongdan, .m02Hongdan, .m03Hongdan], points: 3),
            Item(id: "cheongdan", title: "청단", value: "3점", detail: "6·9·10월 푸른 띠 석 장이다.",
                 cards: [.m06Cheongdan, .m09Cheongdan, .m10Cheongdan], points: 3),
            Item(id: "chodan", title: "초단", value: "3점", detail: "4·5·7월 풀 띠 석 장이다.",
                 cards: [.m04Chodan, .m05Chodan, .m07Chodan], points: 3),
        ]),
    ]

    static func rules(online: Bool) -> [Section] {
        let deck = 48 - 2 * Matgo.handSize - Matgo.floorSize
        var sections = [
            Section(id: "deal", title: "나누기와 차례", items: [
                Item(id: "deal", title: "나누기", value: "손패 \(Matgo.handSize)장 · 바닥 \(Matgo.floorSize)장 · 더미 \(deck)장",
                     detail: "가위바위보로 선을 정하고 선부터 번갈아 둔다."),
                Item(id: "turn", title: "한 차례", value: "내고 뒤집기",
                     detail: "손패 한 장을 내고 더미 맨 위를 뒤집어, 바닥의 같은 월과 짝지어 가져온다."),
                Item(id: "match", title: "바닥 짝", value: "0장 놓기 · 1장 가져오기 · 2장 고르기 · 3장 모두",
                     detail: "같은 월이 바닥에 두 장이면 하나를 고르고, 석 장이면 넉 장을 모두 가져온다."),
            ]),
            Section(id: "special", title: "뻑·쪽·따닥·쓸·흔들기·폭탄·총통", items: [
                Item(id: "ppeok", title: "뻑", value: "셋 다 바닥에",
                     detail: "낸 패가 바닥 한 장과 짝인데 뒤집은 패도 같은 월이면 셋 다 바닥에 남고, 나중에 넉 번째로 가져오면 상대 피 한 장을 받는다."),
                Item(id: "jjok", title: "쪽", value: "상대 피 1장",
                     detail: "바닥에 없던 월을 냈는데 뒤집은 패가 같은 월이면 둘 다 가져오고 상대 피 한 장을 받는다."),
                Item(id: "ttadak", title: "따닥", value: "상대 피 1장",
                     detail: "바닥 같은 월 두 장에 내고 뒤집은 패도 같은 월이면 넉 장을 모두 가져오고 상대 피 한 장을 받는다."),
                Item(id: "sseul", title: "쓸", value: "상대 피 1장",
                     detail: "내 차례 끝에 바닥이 비면 상대 피 한 장을 받고, 마지막 차례에는 받지 않는다."),
                Item(id: "steal", title: "상대 피 가져오기", value: "피 → 쌍피 → 국진",
                     detail: "상대 피는 일반 피부터 가져오고, 없으면 쌍피, 그것도 없으면 쌍피로 쓴 국진을 가져온다."),
                Item(id: "shakeHow", title: "흔들기", value: "이기면 ×2",
                     detail: "손에 같은 월 석 장이 있고 바닥에 그 월이 없으면 석 장을 보이고 한 장을 내며, 이기면 두 배다.",
                     cards: [.m07Yeol, .m07Chodan, .m07Pi1]),
                Item(id: "bombHow", title: "폭탄", value: "이기면 ×2",
                     detail: "손의 같은 월 석 장과 바닥의 그 월 한 장이 있으면 석 장을 한꺼번에 내 넉 장과 상대 피 한 장을 가져오고, 그 뒤 두 차례는 더미만 뒤집는다."),
                Item(id: "chongtong", title: "총통", value: "바로 10점",
                     detail: "처음 손패에 같은 월 넉 장이 있으면 첫 차례 전에 바로 10점으로 이기거나 계속 친다.",
                     cards: [.m01Gwang, .m01Hongdan, .m01Pi1, .m01Pi2]),
            ]),
            Section(id: "goStop", title: "고·스톱", items: [
                Item(id: "goStopRule", title: "고·스톱", value: "\(Matgo.goThreshold)점부터",
                     detail: "내 차례 끝에 \(Matgo.goThreshold)점 이상이면 고(계속)나 스톱(끝내기)을 고르고, 고를 부른 뒤에는 점수가 더 올라야 다시 고른다."),
                Item(id: "goAdd", title: "고 가산", value: "1고 +1 · 2고 +2 · 3고부터 ×2·×4·×8",
                     detail: "3고부터는 2점을 더한 뒤 고마다 두 배씩 곱한다."),
                Item(id: "autoStop", title: "마지막 차례", value: "자동 스톱",
                     detail: "더미가 다 떨어진 마지막 차례에 \(Matgo.goThreshold)점 이상이면 저절로 스톱하고, 고를 부른 뒤 점수가 더 오르지 않았으면 나가리다."),
            ]),
            Section(id: "multipliers", title: "배수", items: [
                Item(id: "piBak", title: "피박", value: "×2", detail: "내가 피로 점수를 냈고 상대 피가 7장 이하면 두 배다."),
                Item(id: "gwangBak", title: "광박", value: "×2", detail: "내가 광으로 점수를 냈고 상대 광이 한 장도 없으면 두 배다."),
                Item(id: "meongTta", title: "멍따", value: "×2", detail: "내 열끗이 7장 이상이면 두 배다."),
                Item(id: "shake", title: "흔들기", value: "한 번마다 ×2", detail: "흔든 번만큼 두 배씩 곱한다."),
                Item(id: "bomb", title: "폭탄", value: "한 번마다 ×2", detail: "폭탄을 낸 번만큼 두 배씩 곱한다."),
                Item(id: "goBak", title: "고박", value: "×2", detail: "고를 부르고 진 사람은 두 배를 낸다."),
                Item(id: "nagari", title: "나가리 뒤 판", value: "×2 · 최대 \(Matgo.maxNagari)배",
                     detail: "나가리 뒤 판은 두 배이고, 이어지면 \(Matgo.maxNagari)배까지 쌓인다."),
            ]),
            Section(id: "nagariRule", title: "나가리", items: [
                Item(id: "nagariHow", title: "나가리", value: "다시 나누기",
                     detail: "아무도 스톱하지 못하고 패가 다 떨어지면(고를 부르고 점수를 더 내지 못한 경우 포함) 같은 선이 다시 나누고, 다음 판 금액이 두 배가 된다."),
            ]),
        ]
        if online {
            let points = StakeRules.matgoPointValues
            let smallest = points[0]
            let seatRatio = StakeRules.minimumBalance(for: .matgo, stake: 1)
            let holdRatio = StakeRules.maxHold(for: .matgo, stake: 1) ?? 0
            sections.append(Section(id: "online", title: "온라인", items: [
                Item(id: "point", title: "점당", value: points.map(Won.text).joined(separator: " · "),
                     detail: "방장이 고르고, 이긴 사람이 받는 돈은 (먹은 패 점수 + 고 가산) × 모든 배수 × 점당이다."),
                Item(id: "seat", title: "앉기", value: "점당 × \(seatRatio)",
                     detail: "쓸 수 있는 돈이 한 판 최대 금액인 점당의 \(seatRatio)배 이상이어야 방을 만들고 앉고 준비할 수 있으며, 모자라면 대기실에서 나오게 된다."),
                Item(id: "hold", title: "한 판 최대", value: "점당 × \(holdRatio)",
                     detail: "시작할 때 각자 점당의 \(holdRatio)배를 묶고, 진 사람은 묶은 만큼까지만 내며, \(Won.text(smallest)) 방이면 최대 \(Won.text(StakeRules.maxHold(for: .matgo, stake: smallest) ?? 0))이다."),
                Item(id: "clock", title: "한 차례", value: "90초",
                     detail: "시간이 넘으면 서버가 가장 낮은 월의 패를 내는 식으로 대신 두고 고·스톱은 스톱하며, 세 번 이어 넘기면 점수와 상관없이 지고 나가기와 같은 돈을 낸다."),
                Item(id: "leave", title: "나가기", value: "점당 × \(holdRatio)",
                     detail: "패를 받은 뒤 나가거나 자리를 오래 비우면 지고 한 판 최대 금액인 점당의 \(holdRatio)배를 내며, 가위바위보 중에 나가면 무효로 모두 돌려받는다."),
            ]))
        }
        return sections
    }
}
