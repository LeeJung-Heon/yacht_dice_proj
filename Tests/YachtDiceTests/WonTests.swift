import Testing
@testable import YachtDice

@Suite("원 표기")
struct WonTests {
    @Test func 만_원_이상은_만_단위로_쓴다() {
        #expect(Won.text(1_000_000) == "100만 원")
        #expect(Won.text(165_000) == "16만 5천 원")
        #expect(Won.text(15_000) == "1만 5천 원")
        #expect(Won.text(1_234_500) == "123만 4,500원")
    }

    @Test func 억_원_이상은_억과_만_단위로_쓴다() {
        #expect(Won.text(100_000_000) == "1억 원")
        #expect(Won.text(123_450_000) == "1억 2345만 원")
        #expect(Won.text(100_005_000) == "1억 5천 원")
        #expect(Won.text(1_000_000_000) == "10억 원")
        #expect(Won.signed(-123_450_000) == "−1억 2345만 원")
    }

    @Test func 만_원_아래는_쉼표로_쓴다() {
        #expect(Won.text(5_000) == "5,000원")
        #expect(Won.text(0) == "0원")
    }

    @Test func 증감은_부호를_붙인다() {
        #expect(Won.signed(100_000) == "+10만 원")
        #expect(Won.signed(-100_000) == "−10만 원")
        #expect(Won.signed(15_000) == "+1만 5천 원")
    }
}
