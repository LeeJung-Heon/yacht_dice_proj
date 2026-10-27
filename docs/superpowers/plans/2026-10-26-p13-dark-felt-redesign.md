# P13 어두운 펠트 리디자인 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 이 계획은 사용자 지시에 따라 **오른쪽 창의 Codex가 작업 순서대로 직접 수행**한다. 작업마다 끝의 검증 명령을 돌려 통과를 확인하고 커밋하며, 계획과 다르게 정한 것은 커밋 본문에 `판단:`으로 남긴다. 전체 검토는 Claude가 한다.

**Goal:** 모든 화면을 하나의 정지 어두운 와인 흑갈색 펠트 바탕과 굵고 둥근 캐주얼-고급 크롬(H2 플레이풀 나이트)으로 바꾼다.

**Architecture:** `Theme`를 한 벌의 펠트 팔레트로 바꿔 늘 어둡게 그리고, 게임별 강조색은 같은 화면 안의 `brass` 계열 토큰을 바꿔 끼우는 `Theme.accented(for:)`로 전달한다. 바탕은 한 번 합성하는 `FeltBackground`가 나무 바탕과 컵퐁 전용 바탕을 대신하고, 크롬 부품(`PaperCard`, `BrassButton`, 명패)은 토큰을 따라 바뀌므로 화면 코드는 글꼴·형태·강조 위치만 손본다. 3D 영역은 나무 테이블을 치우고 SwiftUI 바탕이 비치게 한다.

**Tech Stack:** Swift 6 엄격 동시성, SwiftUI(iOS 18+), RealityKit `RealityView`, XcodeGen, Swift Testing·XCTest UI.

**Spec:** `docs/superpowers/specs/2026-10-26-p13-dark-felt-redesign-design.md` (기준 시안 `docs/superpowers/specs/2026-10-26-p13-assets/`)

## Global Constraints

- 화면 배치는 그대로다: 요트 트레이 높이 비율(`GameScreen`의 0.37/0.41)과 3D 카메라, 한 줄 점수판과 스크롤, 액션 바 구조, 각 게임 머리글과 명패 높이, 판 크기를 바꾸지 않는다.
- 화면 문구는 그대로다. 예외는 허브 부제 `GAME TABLE`(자간 4) → `함께 즐기는 네 가지 게임` 하나다.
- 접근성 식별자와 접근성 라벨·값은 바꾸지 않는다(UI 테스트와 VoiceOver 경로).
- 늘 어두운 테마: 시스템 라이트 모드에서도 펠트 팔레트로 그린다.
- 바탕은 정지 화면이다. `TimelineView`·타이머로 바탕을 다시 그리지 않고, 질감 이미지는 한 번 만들어 캐시한다.
- 앱 코드에 `design: .serif`, `WoodBackground`, `.leatherPanel()`이 남지 않는다. 300 이하 굵기와 큰 자간 장식을 쓰지 않는다.
- 토큰 값(스펙 그대로):
  - 바탕 `#1d0a08`, 상부 조명 `#361511`(82%×46% 타원, 중심 50%·−13%, 80%에서 투명), 그늘 `#120605`(좌우 15%, 아래 54%), 질감 불투명도 0.06.
  - 카드 `#40211c`/아랫면 `#25100d`, 비활성 명패 `#3a1c18`, 기록 영역 `#351a16`, 점수판 `#2f1511`, 보조 면 `#48251d`.
  - 글자 `#f7f0e8`, 카드 보조 `#d8c0b4`, 낮은 글자 `#a89b96`, 점수판 낮은 숫자 `#b98e7e`.
  - 강조(채움/글자): 허브 `#d3b26d`/`#36281c`, 요트 `#e8c68a`/`#3b2517`(아랫면 `#ad8649`), 오목 `#82a4ed`/`#152643`, 컵퐁 `#65c49a`/`#12392a`, 알까기 `#bd91df`/`#34203f`.
- 형태: 게임 카드 22pt, 명패 18pt, 점수판 20pt, 주요 단추 20pt 반경, 위 2–3pt 하이라이트와 아래 4–5pt 면·그림자, 테두리는 2pt 이상, 아이콘은 SF Symbols `.fill`.
- 글꼴: 루트에 `.fontDesign(.rounded)`, 제목 Heavy, 명패 숫자 Heavy와 `.monospacedDigit()`, 본문 Medium~SemiBold. 크기는 지금 자리에 들어가는 범위에서 시안(허브 제목 34, 게임 제목 23, 명패 숫자 26, 카드 제목·Roll 18, 명패 이름 13, 안내 13)에 가깝게 맞춘다.
- 새 파일을 더하면 `xcodegen generate`를 돌린다. 테스트는 시뮬레이터 `64A5E02A-510C-4E97-AFF0-5BB8AFA368EB`, `-derivedDataPath`는 저장소 밖(예: `/private/tmp/p13-build`), `-collect-test-diagnostics never`.
- 코드 주석과 커밋 본문은 한국어 평서문(~다)이며, 알까기 회전 커밋(`feat(alkkagi): 두 손가락으로 판을 90°씩 돌린다`)이 끝난 뒤에 시작한다.

## Review Focus

1. **가장 큰 글자(AX5)**: `ActionBarView`의 `ViewThatFits` 세로 쌓기, 명패·카드 글자가 잘리지 않아야 한다 — 작업 5에 AX5 UI 테스트 단계가 있다.
2. **VoiceOver 경로**: 주사위 면 줄(`action.die.N`)의 라벨·값·힌트, 명패의 "현재 차례" 라벨이 그대로여야 한다 — 기존 `AccessibilityUITests`가 지킨다.
3. **3D 이음새**: `RealityView`가 투명하지 않으면 요트·컵퐁 3D 영역에 사각형이 보인다 — 작업 5·7의 캡처 비교로 확인한다.
4. **남의 차례·컴퓨터 차례·온라인 2번 좌석**: 밝은 명패가 지금 차례인 좌석을 따라가야 한다(로컬 사용자 기준이 아니다) — 지금 로직(`current`)을 그대로 두고 색만 바꾸며, 작업 6에 컴퓨터 대전 캡처 단계가 있다.
5. **시스템 UI**: 설정 시트의 `Form`, 이모지 키보드, 알림이 늘 어두운 테마에서 읽혀야 한다 — 작업 4의 캡처 단계가 있다.

---

### Task 1: 펠트 팔레트, 늘 어두운 테마, 게임 강조색

**Files:**
- Modify: `App/Design/Theme.swift`
- Test: `Tests/YachtDiceTests/ThemeTests.swift`

**Interfaces:**
- Produces:
  - `ThemePalette.felt` — 지금의 `light`/`dark`를 대신하는 유일한 팔레트. 기존 필드(`table, paper, paperLine, leather, ink, inkSecondary, brass, brassInk, success, ivory, pip`)를 유지하고 `plate, scoreboard, raised, cardBottom, inkLow, scoreLow, feltLight, feltShade`를 더한다. 대응: `table`=바탕, `paper`=카드, `leather`=비활성 명패, `raised`=보조 면, `brass`/`brassInk`=허브 금색과 그 글자.
  - `struct GameAccent: Sendable { let fill, ink, deep: RGB }`와 `static let hub`, `static func of(_ game: GameID) -> GameAccent`(`deep`은 단추 아랫면, 요트 `#ad8649`, 나머지는 빌더가 같은 계열로 정한다).
  - `static let Theme.felt` — 펠트 팔레트를 담은 유일한 테마(`isDark == true`). `EnvironmentKey`의 기본값도 이것이다.
  - `Theme.accented(for game: GameID) -> Theme` — 같은 팔레트에서 `brass`·`brassInk`만 그 게임의 `fill`·`ink`로 바꾼 테마. 게임 화면과 게임 메뉴의 루트에서 `.environment(\.theme, theme.accented(for:))`로 건다.
  - `ThemedRoot`는 시스템 모드와 상관없이 펠트 테마를 넣고 `.preferredColorScheme(.dark)`와 `.fontDesign(.rounded)`를 건다. `Theme.forScheme`, `ThemePalette.light`/`.dark`, `cupPongBackdrop`/`cupPongPaper`는 없앤다(쓰는 곳은 작업 2·7에서 바꾼다 — 이 작업에서는 컴파일되도록 같은 이름이 펠트 토큰을 돌려주게 두어도 된다).

- [ ] **Step 1: `ThemeTests`를 펠트 팔레트로 바꾼 실패하는 테스트를 쓴다**

```swift
@Test("펠트 팔레트의 글자 조합이 모두 4.5:1 이상이다")
func 펠트_대비() {
    let p = ThemePalette.felt
    let pairs: [(String, RGB, RGB)] = [
        ("ink/table", p.ink, p.table), ("ink/feltLight", p.ink, p.feltLight),
        ("ink/paper", p.ink, p.paper), ("inkSecondary/paper", p.inkSecondary, p.paper),
        ("inkSecondary/plate", p.inkSecondary, p.plate), ("ink/scoreboard", p.ink, p.scoreboard),
        ("scoreLow/scoreboard", p.scoreLow, p.scoreboard), ("inkLow/feltLight", p.inkLow, p.feltLight),
        ("ink/raised", p.ink, p.raised), ("brassInk/brass", p.brassInk, p.brass), ("pip/ivory", p.pip, p.ivory),
    ]
    for (name, a, b) in pairs { #expect(contrastRatio(a, b) >= 4.5, "\(name) 대비 \(contrastRatio(a, b))") }
}

@Test("게임 강조색 위 글자가 4.5:1 이상이고 바탕과 구분된다", arguments: GameID.allCases)
func 강조_대비(game: GameID) {
    let a = GameAccent.of(game)
    #expect(contrastRatio(a.ink, a.fill) >= 4.5)
    #expect(contrastRatio(a.fill, ThemePalette.felt.table) >= 4.5)
}

@Test("강조 테마는 brass 계열만 바꾼다")
func 강조_테마() {
    let base = Theme.felt, omok = base.accented(for: .omok)
    #expect(omok.palette.brass == GameAccent.of(.omok).fill && omok.palette.brassInk == GameAccent.of(.omok).ink)
    #expect(omok.palette.table == base.palette.table && omok.palette.paper == base.palette.paper)
}
```

기존 `대비(palette:)`의 `light`/`dark` 인자 테스트는 지운다. `대비_공식`은 둔다.

- [ ] **Step 2: 실패를 확인한다**

Run: `xcodebuild -project YachtDice.xcodeproj -scheme YachtDice -destination 'id=64A5E02A-510C-4E97-AFF0-5BB8AFA368EB' -derivedDataPath /private/tmp/p13-build -collect-test-diagnostics never -only-testing:YachtDiceTests/ThemeTests test`
Expected: 컴파일 실패(`felt`, `GameAccent`, `accented` 없음)

- [ ] **Step 3: 위 Interfaces대로 `Theme.swift`를 바꾼다.** 스펙 토큰 값을 그대로 쓰고, `paperLine`(구분선)과 `success`는 펠트 위에서 보이는 값으로 빌더가 정한다.

- [ ] **Step 4: 단위 테스트 전체를 돌린다**

Run: 같은 명령에서 `-only-testing:YachtDiceTests`
Expected: 전부 통과(색이 바뀌어도 로직 테스트는 영향이 없다)

- [ ] **Step 5: 커밋** — `feat(design): 펠트 팔레트 한 벌과 게임 강조색으로 테마를 바꾼다`

### Task 2: 정지 펠트 바탕

**Files:**
- Create: `App/Design/FeltBackground.swift`
- Modify: `App/Design/SurfaceTextures.swift`, `App/Design/Surfaces.swift`(`WoodBackground` 삭제), `WoodBackground()`를 쓰는 12곳(`HubScreen`, `MenuScreen`, `HandoffOverlay`, `SettingsSheet`, `RecordsScreen`, `OnlineMenu`, `GameScreen`, `OmokScreen`, `OmokMenu`, `CupPongMenu`, `AlkkagiMenu`, `AlkkagiScreen`), `CupPongScreen.swift`(`theme.cupPongBackdrop` 바탕)
- Test: `Tests/YachtDiceTests/SurfaceTexturesTests.swift`

**Interfaces:**
- Consumes: `ThemePalette.felt.table/feltLight/feltShade`
- Produces: `struct FeltBackground: View` — 스펙의 바탕 토큰대로 기본 천, 상부 조명 타원, 좌우·아래 그늘, 질감을 겹쳐 `.ignoresSafeArea()`로 깐다. `SurfaceTextures.Kind`에 `.felt`(회색 노이즈를 알파에 담은 질감, 시안 노이즈와 같은 결: 고운 프랙털)을 더하고 `.wood`는 지운다(3D의 `SceneMaterials.walnut`은 그대로).

- [ ] **Step 1: 실패하는 테스트를 쓴다** — `SurfaceTexturesTests.질감`의 인자를 `[.paper, .leather, .felt]`로 바꾸고, 펠트 질감은 반복 이음새가 없도록 `stitch`처럼 주기 경계가 맞는지 본다:

```swift
@Test("펠트 질감은 타일 경계에서 이어진다")
func 펠트_이음새() throws {
    let image = try #require(SurfaceTextures.makeGrain(kind: .felt, size: 64))
    let data = try #require(image.dataProvider?.data as Data?)
    func alpha(_ x: Int, _ y: Int) -> Int { Int(data[(y * 64 + x) * 4 + 3]) }
    // 왼쪽 끝과 오른쪽 끝(주기 노이즈) 알파 차가 이웃 픽셀 차의 평균 수준이어야 한다.
    let seam = (0..<64).map { abs(alpha(0, $0) - alpha(63, $0)) }.reduce(0, +) / 64
    let inner = (0..<64).map { abs(alpha(31, $0) - alpha(32, $0)) }.reduce(0, +) / 64
    #expect(seam <= inner * 2 + 4)
}
```

- [ ] **Step 2: 실패를 확인한다** — Run: `-only-testing:YachtDiceTests/SurfaceTexturesTests`, Expected: `.felt` 없음으로 컴파일 실패

- [ ] **Step 3: `FeltBackground`와 `.felt` 질감을 만들고, 12곳의 `WoodBackground()`와 컵퐁의 `theme.cupPongBackdrop.ignoresSafeArea()`를 `FeltBackground()`로 바꾼 뒤 `WoodBackground`를 지운다.** 노이즈는 기존 `Noise.fbm`(주기 인자 사용)·`PixelCanvas`로 만들고, 질감은 `SurfaceTextures` 캐시에 한 번만 만든다. `HandoffOverlay`의 `.opacity(0.96)`은 그대로 둔다. `xcodegen generate`.

- [ ] **Step 4: 단위 테스트 전체와 `grep -rn "WoodBackground\|cupPongBackdrop" App` 결과가 비었는지 확인한다** — Expected: 테스트 통과, grep 0줄

- [ ] **Step 5: 커밋** — `feat(design): 나무 결 바탕을 정지 펠트 바탕으로 바꾼다`

### Task 3: 공통 크롬과 글꼴

**Files:**
- Modify: `App/Design/Surfaces.swift`(`PaperCard`, `LeatherPanel`, `BrassButton`), `ModeCard.swift`, `TurnBanner.swift`, `ScoreToast.swift`, `TurnProgress.swift`, `App/Games/ComputerModeCard.swift`, `App/Views/GameOverBar.swift`, `App/Views/Reactions/ReactionButton.swift`, 그리고 `design: .serif`를 쓰는 16개 파일(`grep -rln "design: .serif" App`)

**Interfaces:**
- Consumes: Task 1 토큰, `Theme.accented(for:)`
- Produces:
  - `PaperCard`(`.paperCard(padding:)`) — 종이 질감을 빼고 카드 면 `paper`, 반경 20(호출부가 바꿀 수 있게 `cornerRadius` 인자 추가, 기본 20), 위 2–3pt 하이라이트와 아래 4–5pt `cardBottom` 면.
  - `LeatherPanel`은 지우고 쓰던 곳(`GameScreen.header`)은 바탕 위에 바로 둔다.
  - `BrassButton` — `prominent`면 `brass`로 채운 반경 20 둥근 사각과 `brassInk` 글자, 아래 4pt 짙은 면(강조색의 `deep`, 허브는 빌더가 정한다), 아니면 `raised` 면에 `ink` 글자. 글꼴은 Heavy.
  - 공통 글꼴: `design: .serif`를 모두 둥근 Heavy/Bold로 바꾼다. 화면 제목류는 Heavy, 카드 제목은 Heavy, 본문은 Medium~SemiBold.

- [ ] **Step 1: 부품을 바꾸고 `.serif`를 모두 걷어 낸다.** 이 작업은 시각 변화라 실패하는 단위 테스트 대신 아래 grep과 기존 테스트로 확인한다.
- [ ] **Step 2: 확인한다**
  - Run: `grep -rn "design: .serif\|leatherPanel\|LeatherPanel" App` — Expected: 0줄
  - Run: 단위 테스트 전체와 `-only-testing:YachtDiceUITests` — Expected: 전부 통과
- [ ] **Step 3: 커밋** — `feat(design): 카드·단추·글꼴을 굵고 둥근 펠트 크롬으로 바꾼다`

### Task 4: 허브와 메뉴·기록·설정·온라인 화면

**Files:**
- Modify: `App/Views/HubScreen.swift`(`HubScreen`, `RecordsCard`, `RecentRow`), `App/Views/MenuScreen.swift`, `App/Games/Omok/OmokMenu.swift`, `App/Games/CupPong/CupPongMenu.swift`, `App/Games/Alkkagi/AlkkagiMenu.swift`, `App/Views/RecordsScreen.swift`, `App/Views/SettingsSheet.swift`, `App/Views/OnlineMenu.swift`, `App/Views/HandoffOverlay.swift`, `App/Games/GameCatalog.swift`

**Interfaces:**
- Consumes: Task 1–3
- Produces: `GameID.filledIcon: String`(`dice.fill`, `circle.grid.3x3.fill`, `cup.and.saucer.fill`, `circle.circle.fill` — SF Symbols에 없는 이름이면 가장 가까운 `.fill`로 빌더가 정한다)

- [ ] **Step 1: 허브를 시안처럼 바꾼다** — 제목 `게임 테이블` 34pt Heavy 왼쪽 정렬, 부제 `함께 즐기는 네 가지 게임`, 이어하기 카드는 허브 금색으로 채운 카드(`ModeCard`의 강조 변형), 2×2 게임 카드는 카드 면 위에 그 게임 강조색 받침의 `filledIcon`과 Heavy 제목·보조 부제와 오른쪽 위 화살표, 기록 카드는 `#351a16` 면. 식별자(`hub.*`, `menu.settings`)는 그대로다.
- [ ] **Step 2: 메뉴 네 개의 루트에 `.environment(\.theme, theme.accented(for: <게임>))`를 건다.** 모드 카드와 단추가 그 게임 강조색을 쓰게 된다. `RecordsScreen`, `SettingsSheet`, `OnlineMenu`, `HandoffOverlay`는 허브 금색 그대로 펠트 크롬을 따른다.
- [ ] **Step 3: 확인한다** — 단위·UI 테스트 전체 통과. 시뮬레이터에서 허브, 요트 메뉴, 설정 시트, 온라인 메뉴를 캡처해 `.superpowers/p13-screens/`에 저장하고 설정 `Form`과 키보드가 어두운 테마에서 읽히는지 본다.
- [ ] **Step 4: 커밋** — `feat(design): 허브와 메뉴 화면을 펠트 디자인으로 바꾼다`

### Task 5: 요트 화면

**Files:**
- Modify: `App/Views/GameScreen.swift`, `App/Views/PlayerStrip.swift`, `App/Views/ActionBarView.swift`, `App/Views/ScoreboardView.swift`, `App/Design/DieFaceView.swift`, `App/Scene3D/DiceSceneBuilder.swift`, `App/Scene3D/DiceStageView.swift`
- Test: `Tests/YachtDiceTests/DiceSceneBuilderTests.swift`, `Tests/YachtDiceUITests/AccessibilityUITests.swift`

**Interfaces:**
- Consumes: Task 1–3

- [ ] **Step 1: 실패하는 테스트를 쓴다** — 장면에 보이는 나무 테이블이 없어야 한다:

```swift
@Test("요트 장면에는 보이는 나무 테이블 평면이 없다")
func 테이블_없음() {
    let root = DiceSceneBuilder.makeRoot()
    let table = root.findEntity(named: "table")
    #expect(table == nil || table?.isEnabled == false)
}
```

- [ ] **Step 2: 실패를 확인한다** — Expected: 테이블이 있어 실패
- [ ] **Step 3: 장면과 화면을 바꾼다**
  - `DiceSceneBuilder.makeTable`의 평면을 장면에서 빼거나 끈다. 트레이가 펠트 위에 놓여 보이도록 트레이 아래에 부드러운 접지 그림자를 둔다(그림자만 받는 투명 평면 등, 방법은 빌더가 정한다).
  - `DiceStageView`의 `RealityView`가 SwiftUI의 `FeltBackground`를 비치게 한다. 기본 환경이 불투명하면 장면 안에서 펠트 색과 조명으로 맞춰 이음새를 없앤다. `GameScreen.edgeShadow` 띠가 펠트 위에서 띠로 보이면 없앤다.
  - 머리글은 `.leatherPanel()` 없이 바탕 위에, 요소(뒤로, `Turn n/12`, `TurnProgress`, 상태, 이모지 단추)는 그대로 둔다.
  - `GameScreen`·메뉴(`MenuScreen`) 루트에 `theme.accented(for: .yacht)`를 건다. `PlayerStrip`은 `current` 좌석을 강조색(크림 골드)으로, 나머지를 `leather`(비활성 명패) 면으로, 반경 18과 Heavy 숫자로.
  - `ActionBarView`의 주사위 면 줄은 다섯 개의 어두운 알약 우물(`scoreboard` 계열 면) 안에 지금의 `DieFaceView`와 고정 캡션을 앉힌다. `Assist`는 보조 단추, `Roll`은 주요 단추와 남은 횟수 배지. 식별자·라벨·값·힌트는 그대로.
  - `ScoreboardView`는 한 줄 목록과 스크롤을 두고 면을 `scoreboard`로, 빈 칸·낮은 숫자를 `scoreLow`로, `Total`은 Heavy로.
- [ ] **Step 4: 확인한다**
  - 단위 테스트 전체(특히 `StageProjectionTests`, `DiceStageTests`), UI 테스트 전체 통과.
  - 가장 큰 글자에서 액션 바가 세로로 쌓이고 잘리지 않는지 보는 UI 테스트를 `AccessibilityUITests`에 더한다(실행 인자 `-UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXXXL`로 요트 화면을 열어 `action.roll`과 `action.die.0`이 화면 안에 있고 hittable한지 본다).
  - 요트 화면을 캡처해 `h2-screens.jpg`의 요트와 나란히 놓고 3D 둘레에 사각형이 없는지 본다.
- [ ] **Step 5: 커밋** — `feat(design): 요트 화면을 펠트 위 트레이와 강조 명패로 바꾼다`

### Task 6: 오목과 알까기 화면

**Files:**
- Modify: `App/Games/Omok/OmokScreen.swift`, `App/Games/Omok/OmokBoardView.swift`, `App/Games/Alkkagi/AlkkagiScreen.swift`, `App/Games/Alkkagi/AlkkagiBoardView.swift`

**Interfaces:**
- Consumes: Task 1–3

- [ ] **Step 1: 두 화면의 루트에 `theme.accented(for: .omok / .alkkagi)`를 걸고 `seats`의 명패를 Task 5의 규칙(지금 차례 좌석만 강조색, 반경 18, Heavy 숫자)으로 바꾼다.** 머리글·명패 높이와 알까기의 한 줄 머리글은 그대로다.
- [ ] **Step 2: 두 판 바깥에 정적 그림자를 둬 펠트와 분리한다.** 판 그림과 판 크기는 그대로다.
- [ ] **Step 3: 오목 놓기 단추(`omok.place`)를 두 상태로 그린다** — 자리를 고르기 전(비활성): `raised` 면에 강조색(하늘) 글자, 자리를 고른 뒤(활성): 하늘로 채운 주요 단추. 문구와 식별자는 그대로.
- [ ] **Step 4: 확인한다** — 단위·UI 테스트 전체 통과(알까기 회전 UI 테스트 포함). 오목·알까기를 컴퓨터 대전으로 열어 내 차례와 컴퓨터 차례에서 밝은 명패가 따라가는지 캡처로 본다.
- [ ] **Step 5: 커밋** — `feat(design): 오목과 알까기 화면을 펠트 디자인으로 바꾼다`

### Task 7: 컵퐁 화면

**Files:**
- Modify: `App/Games/CupPong/CupPongScreen.swift`, `App/Games/CupPong/CupPongTableView.swift`, `App/Games/CupPong/CupPongCustomizationView.swift`, `App/Design/Theme.swift`(남은 `cupPongBackdrop`·`cupPongPaper` 정리)

- [ ] **Step 1: 루트에 `theme.accented(for: .cuppong)`, 명패는 Task 5 규칙.**
- [ ] **Step 2: 3D 테이블 둘레의 사각 바탕을 없앤다** — `CupPongTableView`의 `RealityView`가 펠트를 비치게 하고, 테이블을 감싸는 사각 컨테이너 면이나 그림자가 있으면 뺀다. 테이블 아래 그림자만 남긴다.
- [ ] **Step 3: `CupPongCustomizationView`의 `green`/`cream`을 펠트 토큰(바탕·카드·강조 민트)으로 바꾸고 `cupPongBackdrop`·`cupPongPaper`를 `Theme`에서 지운다.**
- [ ] **Step 4: 확인한다** — 단위·UI 테스트 전체 통과, `grep -rn "cupPongBackdrop\|cupPongPaper" App` 0줄, 컵퐁 화면 캡처에서 테이블이 사각형 없이 펠트 위에 있는지 본다.
- [ ] **Step 5: 커밋** — `feat(design): 컵퐁 화면을 사각 바탕 없는 펠트 테이블로 바꾼다`

### Task 8: 검증과 기록

**Files:**
- Modify: `README.md`, `docs/superpowers/specs/2026-10-26-p13-dark-felt-redesign-design.md`(상태)

- [ ] **Step 1: 금지 항목을 확인한다** — Run: `grep -rn "design: .serif\|WoodBackground\|leatherPanel\|LeatherPanel\|cupPongBackdrop\|\.tracking(4)" App`, Expected: 0줄
- [ ] **Step 2: 다섯 화면을 캡처한다** — 허브, 요트(컴퓨터 대전 첫 굴림 뒤), 오목, 컵퐁, 알까기를 시뮬레이터에서 캡처해 `.superpowers/p13-screens/after-<화면>.png`로 저장한다.
- [ ] **Step 3: 쉬는 화면 CPU를 잰다** — 측정용 임시 실행 인자(예: `-measureScreen hub|yacht|omok|cuppong|alkkagi`, 각 화면을 로컬 판으로 바로 연다)를 `AppContainer`에 잠시 붙여 Release 빌드를 시뮬레이터에 설치하고, 화면마다 5초 뒤 15초 동안 `ps -o %cpu= -p <pid>`를 1초 간격으로 평균한다. Expected: 허브·오목·알까기 1% 안팎, 요트 18.8% 이하, 컵퐁 22% 이하(측정 오차 ±2%p). 측정용 인자는 커밋하지 않는다.
- [ ] **Step 4: README의 디자인 설명(현재 나무·가죽·종이 질감을 말하는 문단)을 새 펠트 디자인으로 고치고, 스펙 상태를 `구현됨`으로 바꾼다.** 측정 결과를 README 한 문장과 커밋 본문에 남긴다.
- [ ] **Step 5: 단위·UI 테스트 전체를 마지막으로 돌린다** — Expected: 전부 통과
- [ ] **Step 6: 커밋** — `docs: P13 펠트 디자인을 README에 적고 측정 결과를 남긴다`. 끝나면 `P13 DONE:` 다음에 커밋 범위, 테스트 수, CPU 측정 결과, 캡처 경로를 출력한다.
