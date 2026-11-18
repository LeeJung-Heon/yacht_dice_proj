# 활쏘기 관전 반응 수정 계획

목표는 열기 전 결승에서도 사로를 표시하고 로딩 전후 반응 입력을 유지하는 것이다. SwiftUI 화면과 기존 XCTest UI 시험을 사용한다.

지시문은 `.superpowers/design-fix/CODEX-spectator-react.md`다. 지정한 두 Archery 시뮬레이터와 전용 derivedData만 사용하며 브라우저·운영 DB·push·merge는 사용하지 않는다.

- [x] 기존 실패 시험을 재현하고 `f3f8b67` 이후 사로 생성 조건과 로딩 차단 변경을 비교한다.
- [x] `TournamentFlowUITests.swift`에서 실제 사로 값과 로딩 중 반응 입력의 유지·전송을 검증한다. 기존 5초 키보드 검사는 유지한다.
- [x] `ArcheryScreen.swift`에서 관전 머리띠와 게임 로딩 영역을 분리하고 열기 전 관전 사로를 준비한다. 씨앗 확정 시 사로 변경도 반영한다.
- [x] 지정된 여섯 UI 시험 묶음과 원래 실패 시험 5회 반복을 두 기기에서 실행한다.
- [x] 두 기기 화면과 결과를 보고서에 기록하고 한국어 커밋을 남긴다.
