import Testing
@testable import GameCore

@Suite("화투 패 48장")
struct HwatuCardTests {
    @Test("48장이고 달마다 넉 장이며 ID가 겹치지 않는다")
    func 장수() {
        #expect(HwatuCard.allCases.count == 48)
        for month in 1...12 {
            #expect(HwatuCard.allCases.filter { $0.month == month }.count == 4, "\(month)월")
        }
        #expect(Set(HwatuCard.allCases.map(\.id)).count == 48)
    }

    @Test("ID는 시안 그림 파일 이름과 같다")
    func 아이디() {
        #expect(HwatuCard.m01Gwang.id == "01-gwang")
        #expect(HwatuCard.m11Ssangpi.id == "11-ssangpi")
        #expect(HwatuCard.m12Tti.id == "12-tti")
        #expect(HwatuCard(id: "09-yeol") == .m09Yeol)
        #expect(HwatuCard(id: "13-gwang") == nil)
    }

    @Test("종류: 광 다섯, 열끗 아홉, 띠 열, 쌍피 둘, 피 스물둘")
    func 종류() {
        let kinds = HwatuCard.allCases.map(\.kind)
        #expect(kinds.filter { $0 == .gwang }.count == 5)
        #expect(kinds.filter { $0 == .yeol }.count == 9)
        #expect(kinds.filter { $0 == .tti }.count == 10)
        #expect(kinds.filter { $0 == .ssangpi }.count == 2)
        #expect(kinds.filter { $0 == .pi }.count == 22)
        #expect(HwatuCard.m12Gwang.isBiGwang && !HwatuCard.m11Gwang.isBiGwang)
    }

    @Test("띠는 홍단·청단·초단으로 나뉘고 12월 띠는 단에 들지 않는다")
    func 단() {
        #expect([HwatuCard.m01Hongdan, .m02Hongdan, .m03Hongdan].allSatisfy { $0.dan == .hong })
        #expect([HwatuCard.m06Cheongdan, .m09Cheongdan, .m10Cheongdan].allSatisfy { $0.dan == .cheong })
        #expect([HwatuCard.m04Chodan, .m05Chodan, .m07Chodan].allSatisfy { $0.dan == .cho })
        #expect(HwatuCard.m12Tti.dan == nil && HwatuCard.m12Tti.kind == .tti)
    }

    @Test("고도리 새는 2·4·8월 열끗이고 국진은 9월 열끗이다")
    func 고도리와_국진() {
        #expect(HwatuCard.allCases.filter(\.isGodoriBird) == [.m02Yeol, .m04Yeol, .m08Yeol])
        #expect(HwatuCard.m09Yeol.isGukjin && HwatuCard.allCases.filter(\.isGukjin).count == 1)
    }

    @Test("VoiceOver 이름은 월과 종류를 읽는다")
    func 이름() {
        #expect(HwatuCard.m03Gwang.spokenName == "3월 광")
        #expect(HwatuCard.m12Gwang.spokenName == "12월 비광")
        #expect(HwatuCard.m06Cheongdan.spokenName == "6월 청단")
        #expect(HwatuCard.m11Ssangpi.spokenName == "11월 쌍피")
        #expect(HwatuCard.m01Pi2.spokenName == "1월 피")
    }
}
