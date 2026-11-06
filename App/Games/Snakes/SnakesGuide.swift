import Foundation
import GameCore

/// 뱀주사위의 규칙 안내와 시작 팝업 문구. 화면은 이 문구만 쓴다.
enum SnakesGuide {
    static let common = "주사위 두 개의 합만큼 간다. 두 눈이 같으면 한 번 더 굴린다. 100칸에 정확히 닿아야 이기고, 넘치면 남은 눈만큼 되돌아온다."

    static func title(_ map: Snakes.MapID) -> String {
        switch map {
        case .gym: "구름 정글짐"
        case .ice: "얼음 골짜기"
        case .pool: "햇살 물놀이장"
        case .workshop: "황동 공방"
        case .moon: "달빛 분화구"
        }
    }

    static func rule(_ map: Snakes.MapID) -> String {
        switch map {
        case .gym: "오르기와 내리기만 있는 기본 판이다."
        case .ice: "빙판 칸에 멈추면 이어진 빙판의 끝까지 앞으로 미끄러지고, 끝에 길이 있으면 그 길을 탄다."
        case .pool: "모두가 세 바퀴를 마칠 때마다 파도가 쳐 물 구역의 말이 모두 한 칸씩 뒤로 밀린다."
        case .workshop: "두 눈의 합이 짝수일 때 컨베이어 칸에 멈추면 두 칸 더 간다."
        case .moon: "두 눈의 합이 홀수일 때 분화구 칸에 멈추면 한 칸 뒤로 간다."
        }
    }

    static func upName(_ map: Snakes.MapID) -> String {
        switch map {
        case .gym: "구름사다리"
        case .ice: "얼음 리프트"
        case .pool: "다이빙대 사다리"
        case .workshop: "톱니 승강기"
        case .moon: "추진 레일"
        }
    }

    static func downName(_ map: Snakes.MapID) -> String {
        switch map {
        case .gym: "굴곡 미끄럼틀"
        case .ice: "빙하 미끄럼길"
        case .pool: "워터슬라이드"
        case .workshop: "목재 슈트"
        case .moon: "중력 골짜기"
        }
    }
}
