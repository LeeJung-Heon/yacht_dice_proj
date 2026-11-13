# 뱀주사위 로딩 화면 구현 계획

목표는 파일 읽기부터 판의 첫 장면 갱신까지 전체 게임 화면을 덮고 최신 온라인 상태를 보이는 것이다.
지시문은 `/Users/leejungheon/Library/Mobile Documents/com~apple~CloudDocs/yacht_dice_proj/.superpowers/design-fix/CODEX-snakes-loading.md`다.
SwiftUI 공용 덮개와 뱀주사위 로딩 상태를 분리하며 기존 RealityKit 장면과 Blender 모델을 재사용한다.

- [x] 지정한 두 기기에서 기존 판 진입을 녹화하고 기준값을 남긴다.
- [x] `Tools/Blender/keyart.py`와 `build.sh keyart`로 다섯 JPEG와 네 PNG를 만든다. 예산과 구도를 확인하고 커밋한다.
- [x] 로딩 시간 경계·실패 재시도·중복 읽기·온라인 즉시 반영 시험을 먼저 작성한다.
- [x] `SceneLoadingCover`, 로딩 상태, `SnakesBoardView` 첫 프레임 신호와 `SnakesTableView` 연결을 구현한다.
- [x] 메뉴와 방의 미리 읽기, 원본 보관 상한을 구현하고 검증 후 커밋한다.
- [x] 접근성·동작 줄이기·나가기·실패 UI를 검증한다.
- [x] 두 기기의 뱀주사위 전체 시험, 캡처와 전환 프레임 띠를 확인하고 보고서를 커밋한다.

시뮬레이터는 iPhone 17과 17e의 지정 UUID만 쓰고 Xcode 27.1과 전용 derivedData를 사용한다. push와 merge, 사용자 브라우저 접근은 하지 않는다. 긴 작업은 caffeinate로 실행한다.
