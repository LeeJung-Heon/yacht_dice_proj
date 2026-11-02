# 맞고 족보·규칙 안내 토글 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 맞고 판과 맞고 메뉴에서 "족보"·"규칙"을 펼치고 접는 안내를 열어, 처음 하는 사람도 점수가 나는 패와 판의 진행·배수·온라인 규칙을 판을 떠나지 않고 확인한다.

**Architecture:** 안내의 내용은 Claude가 쓰는 순수 자료 `MatgoGuide`(절·줄·예시 패·점수)이고, 점수와 고 가산·배수 숫자는 단위 시험이 엔진(`MatgoScore`·`Matgo.stopPreview`·`StakeRules`)에 견주어 어긋나지 않게 묶는다. 화면(판 위의 토글 단추, 반쯤 올라오는 시트, 두 칸 "족보·규칙", 절마다 펼치고 접기, 패 그림)은 Codex가 지시문으로 만든다.

**Tech Stack:** Swift 6, Swift Testing, SwiftUI, XcodeGen.

**Spec:** `docs/superpowers/specs/2026-10-30-p19-matgo-design.md`("결정한 것 — 규칙", "결정한 것 — 온라인 대전 (19b)", 10-31 나가기 결정)와 사용자 요청(2026-11-02 "맞고에 대한 족보 설명 및 룰 설명 등을 적어놓은 토글을 추가")

## Global Constraints

- 안내의 숫자는 엔진과 설계 그대로다: 손패 10·바닥 8·더미 20, 광 3장 3점(비광 끼면 2점)·4장 4점·5장 15점, 열끗·띠 5장 1점에 한 장마다 +1, 피 10장 1점에 한 장마다 +1(쌍피 2장), 고도리 5점, 홍단·청단·초단 각 3점(12월 띠는 단 아님), 7점 고·스톱, 1고 +1·2고 +2·3고부터 +2에 2배·4배·8배, 배수 각 2배(피박 상대 피 7장 이하·광박·멍따 열끗 7장 이상·흔들기·폭탄·고박·나가리), 나가리 최대 8배, 총통 10점.
- 온라인 절: 점당 1천·5천·1만·5만 원, 앉으려면 점당 × 20, 한 판 최대 점당 × 100 묶임, 진 사람은 점수 × 점당(묶음 한도 안), 한 차례 90초, 넘기면 서버가 대신 두고 세 번 연속이면 진다, 패를 받은 뒤 나가면 점당 × 7 × 나가리 배수, 가위바위보 중 나가면 무효.
- 판 화면의 글자 최소 원칙은 그대로다. 안내 글은 사용자가 단추로 연 시트 안에만 있고, 줄마다 이름·짧은 값·한 문장·패 그림이다. 문장은 앱의 다른 문구처럼 ~다 체다.
- 화면은 Codex가 지시문 문서로 만들고 Claude는 내용·연결·검증을 한다. 화투 그림은 다듬은 위키미디어 패(`HwatuCardView`)만 쓴다.
- 안내를 열어도 온라인 판의 시계는 멈추지 않는다.

## Review Focus

1. 온라인 판에서 내 차례에 시트를 연 채 시간이 흐르는 경우: 시트 머리에 남은 초가 보이고, 시트를 닫으면 들어 올린 패와 물음이 그대로라 바로 낼 수 있다 — Task 2 UI 시험 `test_온라인_내_차례에_안내를_열면_남은_초가_보이고_닫으면_그대로다`.
2. 고·스톱·바닥 고르기 같은 물음 창이 떠 있을 때도 족보 단추를 누를 수 있고, 시트를 닫으면 물음 창이 그대로다 — Task 2 UI 시험 `test_물음_창이_떠_있어도_안내를_열고_닫을_수_있다`.
3. 가장 큰 글자(AX5)와 iPhone 17e에서 족보 줄의 패 그림·값·문장이 잘리지 않고 시트 안에서 스크롤된다 — Task 2 캡처와 `test_가장_큰_글자에서_안내의_모든_줄에_닿는다`.
4. VoiceOver가 줄 하나를 "광 3장, 3점, 비광이 끼면 2점"처럼 한 번에 읽고 패 그림은 따로 읽지 않는다 — Task 2 UI 시험의 접근성 라벨 확인.
5. 엔진 규칙(점수·고 가산·배수·점당 한도)이 바뀌면 안내 숫자가 어긋나는 것 — Task 1의 엔진 견줌 시험.

## 계획에서 정한 것 (사용자 확인용)

1. 토글은 두 곳이다: 판 위 줄의 "족보" 단추(판 안 어디서든 연다)와 맞고 메뉴의 "족보와 규칙" 카드. 둘 다 같은 시트를 연다.
2. 시트는 반쯤 올라와 판 위쪽이 보이고 끌어 올려 크게 볼 수 있다. 위에 두 칸 "족보"·"규칙", 그 아래 절마다 제목을 눌러 펼치고 접는다(토너먼트 대기실의 "규칙 보기·규칙 접기"와 같은 손맛). 처음에는 첫 절만 펼친다.
3. 온라인 절은 온라인 판과 메뉴에서만 보이고 컴퓨터 대전 판에서는 뺀다.
4. 결과 창의 배수 배지를 누르면 그 배수 설명으로 바로 가는 기능은 이번에 넣지 않는다.

---

### Task 1: 안내 내용 `MatgoGuide` (Claude)

**Files:** Create `App/Games/Matgo/MatgoGuide.swift`, Test `Tests/YachtDiceTests/MatgoGuideTests.swift`

**Interfaces:**
- Produces: `enum MatgoGuide` (메인 액터 밖에서도 읽는 순수 자료)
  - `struct Item: Identifiable, Equatable, Sendable { let id: String; let title: String; let value: String; let detail: String; let cards: [HwatuCard]; let points: Int?; let gukjinAsPi: Bool }` — `points`는 `cards`를 먹었을 때의 점수(족보 줄만), 규칙 줄은 nil.
  - `struct Section: Identifiable, Equatable, Sendable { let id: String; let title: String; let items: [Item] }`
  - `static let jokbo: [Section]` — 절 `gwang`(광), `yeol`(열끗), `tti`(띠·단), `pi`(피), `sets`(고도리·홍단·청단·초단).
  - `static func rules(online: Bool) -> [Section]` — 절 `deal`(나누기와 차례), `special`(뻑·쪽·따닥·쓸·흔들기·폭탄·총통), `goStop`(고·스톱), `multipliers`(배수), `nagari`(나가리), `online`(온라인, `online`일 때만).
  - `static let goExamples: [(count: Int, add: Int, multiplier: Int)]` = `[(1, 1, 1), (2, 2, 1), (3, 2, 2), (4, 2, 4), (5, 2, 8)]` — 고 절의 표.
- 줄의 문구는 Global Constraints의 숫자를 그대로 쓰고, 온라인 절의 금액은 `StakeRules.matgoPointValues`·`minimumBalance`·`maxHold`로 만든다(예: "앉으려면 점당 × 20", "1,000원 방이면 최대 10만 원").

- [ ] 시험 `MatgoGuideTests`: 족보 줄마다 `MatgoScore.score(item.cards, gukjinAsPi: item.gukjinAsPi).total == item.points`(광 3장·비광 3장·4장·5장, 열끗 5장, 띠 5장(단 없이), 피 10장(쌍피 포함)·국진 쌍피, 고도리, 홍단·청단·초단), `goExamples`마다 `goCount`를 넣은 상태의 `Matgo.stopPreview`가 같은 `goAdd`·`goMultiplier`, 배수 절의 줄 id가 `MatgoMultiplier`의 여섯과 나가리를 모두 덮음, `rules(online: false)`에 온라인 절이 없고 `rules(online: true)`에는 점당 넷과 "× 20"·"× 100"·"× 7"이 있음, 모든 줄의 `title`·`value`가 비지 않고 `detail`이 "다."로 끝남, id가 겹치지 않음. 실패를 본다 → 구현 → 통과. 커밋.

Run: 앱 단위 시험 전체(`xcodebuild … test -only-testing:YachtDiceTests`) → 통과.

### Task 2: 안내 화면 (Codex 지시문)

**Files:** Create `.superpowers/design-fix/CODEX-matgo-guide.md`(지시문), Codex가 만드는 `App/Games/Matgo/MatgoGuideView.swift`와 `MatgoTableView`·`MatgoMenu`·`MatgoMenuScreen`·`MatgoOnlineScreen`의 연결, `Tests/YachtDiceUITests/MatgoUITests.swift`(또는 새 `MatgoGuideUITests.swift`)

**Interfaces:**
- Consumes: `MatgoGuide.jokbo`, `MatgoGuide.rules(online:)`, `MatgoGuide.goExamples`(Task 1), 온라인 판의 남은 초(`MatgoClockReading.turn(mySeat)`).
- Produces(계약): `struct MatgoGuideView: View { init(online: Bool, secondsLeft: (() -> OpeningSession.Countdown?)? = nil) }`, 판 위 단추 식별자 `matgo.guide`, 메뉴 카드 `menu.matgo.guide`, 두 칸 `matgo.guide.tab.jokbo`·`matgo.guide.tab.rules`, 절 머리 `matgo.guide.section.<id>`(펼침 상태를 `accessibilityValue` "펼침"/"접힘"으로), 줄 `matgo.guide.item.<id>`.

- [ ] 지시문을 쓰고 Codex에 보낸다(가지 `feat/matgo-guide-ui`, 화면만, Task 1 커밋에서 가른다). 지시문에 "계획에서 정한 것" 1–4, 계약, Review Focus 1–4의 UI 시험 이름과 확인할 것(시트 머리의 남은 초, 물음 창 위에서 열고 닫기, AX5에서 마지막 줄까지 스크롤해 닿기, 줄 접근성 라벨 "제목, 값, 문장"), 캡처(L·AX5·17e의 족보·규칙 두 칸, 판 위에서 연 시트)를 적는다.
- [ ] Codex 가지를 합치고 `xcodegen generate` 뒤 단위 시험 전체와 `MatgoUITests`·`MatgoOnlineUITests`·안내 UI 시험을 17 Pro와 17e에서 돌린다. 커밋.

### Task 3: 검토와 출시

- [ ] 가지 전체 검토(가장 좋은 모델, 이 계획의 Review Focus와 안내 문구의 규칙 정확성 포함) → Critical·Important 고침(RED→GREEN) → 미룬 Minor 목록.
- [ ] 로컬 main에 합치고, 다음 출시 빌드(서버 변경이 없으므로 앱만)로 묶는다. 업로드는 사용자 확인 뒤 Xcode 27.1로 한다.
