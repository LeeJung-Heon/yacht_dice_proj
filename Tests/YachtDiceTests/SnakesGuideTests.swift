import Testing
import GameCore
@testable import YachtDice

@Suite("뱀주사위 안내 문구")
struct SnakesGuideTests {
    @Test("공통 규칙 문구")
    func 공통_규칙() {
        #expect(SnakesGuide.common == "주사위 두 개의 합만큼 간다. 두 눈이 같으면 한 번 더 굴린다. 100칸에 정확히 닿아야 이기고, 넘치면 남은 눈만큼 되돌아온다.")
    }

    @Test("다섯 맵의 이름·규칙·길 이름은 정한 문구이고 서로 다르다")
    func 다섯_맵() {
        let expected: [Snakes.MapID: (String, String, String, String)] = [
            .gym: ("구름 정글짐", "오르기와 내리기만 있는 기본 판이다.", "구름사다리", "굴곡 미끄럼틀"),
            .ice: ("얼음 골짜기", "빙판 칸에 멈추면 이어진 빙판의 끝까지 앞으로 미끄러지고, 끝에 길이 있으면 그 길을 탄다.", "얼음 리프트", "빙하 미끄럼길"),
            .pool: ("햇살 물놀이장", "모두가 세 바퀴를 마칠 때마다 파도가 쳐 물 구역의 말이 모두 한 칸씩 뒤로 밀린다.", "다이빙대 사다리", "워터슬라이드"),
            .workshop: ("황동 공방", "두 눈의 합이 짝수일 때 컨베이어 칸에 멈추면 두 칸 더 간다.", "톱니 승강기", "목재 슈트"),
            .moon: ("달빛 분화구", "두 눈의 합이 홀수일 때 분화구 칸에 멈추면 한 칸 뒤로 간다.", "추진 레일", "중력 골짜기"),
        ]
        for map in Snakes.MapID.allCases {
            let want = expected[map]!
            #expect(SnakesGuide.title(map) == want.0 && SnakesGuide.rule(map) == want.1, "\(map)")
            #expect(SnakesGuide.upName(map) == want.2 && SnakesGuide.downName(map) == want.3, "\(map)")
        }
        let all = Snakes.MapID.allCases
        for text in [SnakesGuide.title, SnakesGuide.rule, SnakesGuide.upName, SnakesGuide.downName] {
            #expect(Set(all.map(text)).count == all.count)
        }
    }
}
