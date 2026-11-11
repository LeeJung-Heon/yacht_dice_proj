# 오늘의 미션 화면 구현 계획

**목표:** 기존 미션 로직을 허브·목록·여덟 메뉴·달성 알림·결과·지갑에 연결한다.
**구조:** `App/Views/Missions/`에 공통 뷰와 화면 수식어를 둔다. 저장소는 읽고 알림을 닫는 공개 API만 호출한다. 결과 기록은 현재 판 객체의 식별자를 기준으로 뷰에서 보관한다.
**기술:** SwiftUI, Observation, XCTest, XcodeGen이다.
**설계:** `docs/superpowers/specs/2026-11-10-p22-money-rules-emoji-missions-design.md` 7절과 사용자 지정 지시문을 따른다.

## 공통 제한

- 지정 워크트리와 가지에서만 일하며 push·merge·브라우저 접근을 하지 않는다.
- 로직과 지정된 충돌 금지 파일을 수정하지 않는다. 앱 뿌리와 지갑 화면에는 연결하는 한 줄씩만 더한다.
- 기존 Theme.felt·ConcentricCard를 쓰며 큰 글자에서는 금액을 아래로 내린다.
- iPhone 17 `6825FB94-F6BD-4908-AD71-94C0262C7190`, iPhone 17e `660AA84A-3116-4053-B859-C872A993CB70`, derivedData `/private/tmp/codex-p22-missions`만 쓴다.
- 커밋·보고·주석은 한국어로 작성한다. 판단 사항은 커밋 본문의 `정한 것:`에 남긴다.

## 구현 순서

1. 허브: `MissionHubCard.swift`, `HubScreen.swift`에 출석 아래의 요약과 경로를 추가한다. 고정 상태의 5/24·남은 56만 원을 시험한다.
2. 목록: `MissionsScreen.swift`, `MissionRow.swift`에 24개 목록·진행·게임 이동·로그인 경로를 구현한다. 24개 식별자와 받은 값·보상·로그인 이동을 시험한다.
3. 메뉴: `MissionMenuSection.swift`를 만들고 여덟 메뉴의 온라인 카드 아래에 넣는다. 각 메뉴의 세 줄과 목록 진입을 시험한다.
4. 달성: `MissionAwardsModifier.swift`, `MissionResultAwards.swift`를 만든다. 앱 뿌리에 `.missionAwards(container)` 한 줄로 환경과 알림을 연결하고 허용된 결과 뷰 세 곳에 기록을 넣는다. 자동 닫힘·수동 닫힘·연속 달성·결과 유지·새 판 초기화를 시험한다.
5. 지갑: `WalletMissionSummary.swift`에서 요약과 목록 연결을 구현하고 기존 요약 카드에 수식어 한 줄을 더한다. 받은 4만 원과 5/24·목록 이동을 시험한다.
6. 검증: 항목별 UI 시험을 실패부터 확인한 뒤 구현하고 통과시킨다. 두 기기 전체 시험을 실행하고 L·AX5의 허브·목록 위아래·메뉴·알림·로그인 전을 첨부 캡처로 남긴다. 결과와 제한은 보고서에 남긴다.

## 시험 명령

`xcodegen generate` 뒤 `xcodebuild -project YachtDice.xcodeproj -scheme YachtDice -destination id=6825FB94-F6BD-4908-AD71-94C0262C7190 -destination id=660AA84A-3116-4053-B859-C872A993CB70 -derivedDataPath /private/tmp/codex-p22-missions -collect-test-diagnostics never -parallel-testing-enabled NO test`를 실행한다. 항목 검증은 `-only-testing:YachtDiceUITests/MissionsUITests`로 제한한다.
