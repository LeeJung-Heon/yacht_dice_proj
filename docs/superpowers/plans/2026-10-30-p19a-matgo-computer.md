# P19a 맞고 컴퓨터 대전 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 맞고를 기기 안에서 컴퓨터(쉬움·보통·어려움)와 끝까지 두고, 이기면 지금의 컴퓨터 보상을 받는다.

**Architecture:** 규칙은 `Packages/GameCore`의 `Matgo: Game`(값 상태·수·결말)이고, 섞기와 다시 나누기는 상태 안의 씨앗 난수로 해서 같은 씨앗·같은 수열이면 늘 같은 판이 된다. 컴퓨터는 `Packages/GameBots`의 `MatgoBot`이고 공개 정보만 본다. 앱은 지금의 `OnlineMatch<G>`(전송 없음 + `Computer`)와 로컬 판 저장으로 판을 돌리고, 엔진 상태를 `MatgoTableModel`(75669f6)로 옮겨 Codex의 판 화면에 넘긴다.

**Tech Stack:** Swift 6, Swift Testing, SwiftUI, XcodeGen, Supabase Postgres(plpgsql) 마이그레이션 하나.

**Spec:** `docs/superpowers/specs/2026-10-30-p19-matgo-design.md`

## Global Constraints

- 규칙 숫자는 설계 문서 "결정한 것 — 규칙"을 그대로 쓴다: 손패 10·바닥 8·더미 20, 7점 고/스톱, 고 가산 +1·+2·(3고부터 +2에 2^(n-2)배), 피박(진 사람 피 7장 이하, 쌍피 2장)·광박·멍따(열끗 7장 이상)·흔들기·폭탄·고박·나가리 각 2배, 총통 10점에 나가리 배수만 곱함, 나가리 배수 8배에서 멈춤.
- `Matgo.id = "matgo"`, `rulesVersion = 1`, `seatCount = 2`.
- 패 ID는 `HwatuCard`(6dc2885)의 `01-gwang` 꼴이고 19b 서버도 같은 ID를 쓴다.
- 컴퓨터 보상은 지금 값(5,000·15,000·40,000원, 하루 50만 원) 그대로이고 맞고 최소 진행 시간은 60초다.
- 화면 글자는 이름·돈·점수·초·장수·단추 이름만(사용자 의견).
- 온라인 맞고(19b)는 이 계획에 없다. 19a 빌드에서 맞고 메뉴에 온라인 카드를 두지 않고, 방 만들기 게임 목록에도 넣지 않는다.

## Review Focus

1. 같은 월 패가 한 차례에 낸 패·뒤집은 패·바닥 두세 장으로 겹칠 때(뻑·따닥·쪽, 뻑 먹기, 처음부터 석 장 깔린 월) 엔진이 패를 잃거나 두 번 세지 않는다 — 장수 합 48 불변식을 모든 수 뒤에 시험이 본다.
2. 폭탄 뒤 뒤집기만 하는 차례와 마지막 차례(더미가 빈 뒤)의 고/스톱·자동 스톱·나가리 판정.
3. 국진을 쌍피로 바꾼 뒤의 피 수·멍따·피박 판정과 상대 피 가져오기 순서.
4. 앱을 껐다 켠 뒤 물음(바닥 고르기·국진·고/스톱) 단계에서 판을 이어 할 때 화면이 같은 물음을 다시 보인다.
5. 컴퓨터 보상 청구: 이긴 판만, 60초 미만이면 거절, 나가리 뒤 이긴 판은 한 번만 청구.

---

### Task 1: 화투 패 타입 (끝, 6dc2885)

### Task 2: 점수 계산 `MatgoScore`

**Files:** Create `Packages/GameCore/Sources/GameCore/MatgoScore.swift`, Test `Packages/GameCore/Tests/GameCoreTests/MatgoScoreTests.swift`

**Interfaces:**
- Produces: `public struct MatgoScore: Equatable, Sendable { gwang, yeol, tti, pi, godori, dan: Int; total: Int; piCount: Int; yeolCount: Int; gwangCount: Int; sets: [MatgoSetKind] }`, `public static func score(_ captured: [HwatuCard], gukjinAsPi: Bool) -> MatgoScore`, `public enum MatgoSetKind: String { hongdan, cheongdan, chodan, godori }`.

- [ ] 시험: 광 3장(비광 없음 3점·비광 2점)·4장 4점·5장 15점, 열끗·띠 4장 0점·5장 1점·7장 3점, 피 9장 0점·10장 1점·쌍피 2장 셈, 국진 열끗/쌍피 전환, 고도리 5점, 홍단·청단·초단 각 3점, 12월 띠는 단 아님. 실패를 본다.
- [ ] 구현하고 통과를 본다. 커밋.

### Task 3: 상태·나누기·수 처리 `Matgo`

**Files:** Create `Packages/GameCore/Sources/GameCore/Matgo.swift`(상태·수·Game 준수), `Packages/GameCore/Sources/GameCore/MatgoTurn.swift`(차례 처리), Test `MatgoDealTests.swift`, `MatgoTurnTests.swift`

**Interfaces:**
- Consumes: `HwatuCard`, `MatgoScore`.
- Produces:
  - `Matgo.State` 필드: `dealer`, `hands: [[HwatuCard]]`, `floor: [HwatuCard]`, `deck: [HwatuCard]`(앞에서 뒤집는다), `captured: [[HwatuCard]]`, `gukjinAsPi: [Bool]`, `turn`, `phase: Phase`, `goCount: [Int]`, `goScore: [Int]`, `shakes: [Int]`, `bombs: [Int]`, `drawOnly: [Int]`, `ppeok: [Int]`(뻑 월 목록), `shown: [[HwatuCard]]`, `nagari: Int`, `rng: UInt64`, `events: [Matgo.Event]`, `pending: Pending?`(차례 중간 값: 낸 패와 그 짝, 뒤집은 패).
  - `Matgo.Phase`: `.chongtong(seat:month:)`, `.play`, `.chooseFloor(seat:played:options:)`, `.gukjin(seat:)`, `.goStop(seat:)`, `.finished(winner: Int, chongtong: Bool)`.
  - `Matgo.Move`: `.play(HwatuCard, shake: Bool)`, `.bomb(month: Int)`, `.flip`, `.choose(HwatuCard)`, `.gukjin(asPi: Bool)`, `.go`, `.stop`, `.chongtong(win: Bool)`.
  - `Matgo.Event`: `.ppeok`, `.jjok`, `.ttadak`, `.sseul`, `.stolePi(from:card:)`, `.shake(cards:)`, `.bomb`, `.go(count:)`, `.nagari(multiplier:)` (모두 seat를 든다).
  - `Matgo.initial(_ opening: Opening) -> State`(씨앗으로 섞고 `opening.firstSeat`가 선), `Matgo.deal(deck: [HwatuCard], dealer: Int, nagari: Int, rng: UInt64) -> State`(시험·19b가 고정 더미를 넣는 길), `Matgo.legalMoves(_ state: State) -> [Move]`, `canApply`·`apply`·`currentSeat`·`outcome`.
- 차례 처리 순서(빌더가 정할 수 없는 것): 낸 패의 같은 월 바닥 장수 k가 0이면 바닥에 놓고, 1이면 짝으로 잡아 두고, 2면 `chooseFloor`로 고른 것을 잡아 두고, 3이면 넉 장을 바로 가져온다(그 월이 `ppeok`이면 상대 피 1장). 이어서 더미 맨 위를 뒤집어, 낸 패와 같은 월이면 k=0 쪽(둘 다 가져오고 피 1장)·k=1 뻑(셋 다 바닥, `ppeok`에 월 추가)·k=2 따닥(넉 장과 피 1장)이고, 다른 월이면 같은 규칙(0 놓기, 1 짝, 2 고르기, 3 넉 장)으로 처리한 뒤 잡아 둔 짝을 가져온다. 그 뒤 쓸(바닥이 비고 더미가 남았으면 피 1장)을 보고, 국진을 가져왔으면 `gukjin` 물음, 점수가 7점 이상이고 (고가 없거나 점수가 `goScore`보다 크면) 더미가 남았으면 `goStop` 물음, 더미가 비었으면 자동 스톱이다. 마지막 차례 뒤 아무도 스톱하지 못했으면 나가리로 같은 선이 다시 나누고 `nagari = min(nagari * 2, 8)`.
  - 흔들기는 `.play(card, shake: true)`로 `shown`에 석 장을 올리고 `shakes += 1`, 폭탄은 석 장을 내 바닥 한 장과 넉 장을 가져오고 피 1장, `bombs += 1`, `drawOnly[seat] += 2`. `drawOnly[seat] > 0`이면 그 차례의 수는 `.flip`뿐이다.
  - 상대 피 가져오기 순서: 일반 피 → 쌍피 → 쌍피로 쓴 국진, 없으면 가져오지 않는다.
  - 처음 바닥에 같은 월 넉 장이면 같은 선으로 다시 섞는다(`rng`로). 처음 손패에 같은 월 넉 장이면 첫 차례 전에 `chongtong` 물음(선부터).

- [ ] `MatgoDealTests`: 같은 씨앗이면 같은 판, 장수 10·10·8·20, 바닥 넉 장 다시 나누기, 총통 물음과 "바로 이긴다" 10점·"계속". 실패를 본다 → 구현 → 통과. 커밋.
- [ ] `MatgoTurnTests`(고정 더미를 `Matgo.deal`로 넣어 한 차례씩): 짝 0~3장, 바닥 두 장 고르기, 쪽, 뻑, 뻑 먹기 피, 따닥, 쓸(마지막 차례 제외), 피 가져오기 순서와 상대 피 없음, 흔들기, 폭탄과 뒤집기만 두 차례, 국진 물음, 고/스톱 물음 조건(7점, 고 뒤 점수 증가), 자동 스톱, 나가리 다시 나누기와 배수 8배 멈춤, 모든 수 뒤 장수 합 48, `legalMoves`가 물음마다 맞는 수만 낸다. 실패 → 구현 → 통과. 커밋.

### Task 4: 결과와 배수 `Matgo.result`

**Files:** Modify `Matgo.swift`, Test `MatgoResultTests.swift`

**Interfaces:** Produces `public struct MatgoResult: Equatable, Sendable { winner: Int; base: Int; goAdd: Int; goMultiplier: Int; multipliers: [MatgoMultiplier]; points: Int; chongtong: Bool }`, `public enum MatgoMultiplier: String { piBak, gwangBak, meongTta, shake, bomb, goBak, nagari }`, `Matgo.result(_ state: State) -> MatgoResult?`, `Matgo.stopPreview(_ state: State, seat: Int) -> MatgoResult`(고·스톱 시트의 "지금 스톱하면").

- [ ] 시험: 고 0~5의 가산·배수, 피박(이긴 사람 피 점수 있음·진 사람 피 7 이하, 0 포함)·광박·멍따·흔들기 두 번·폭탄·고박·나가리 4배, 배수의 곱, 총통 10점에 나가리 배수만. 실패 → 구현 → 통과. 커밋.

### Task 5: 컴퓨터 `MatgoBot`

**Files:** Create `Packages/GameBots/Sources/GameBots/MatgoBot.swift`, Test `Packages/GameBots/Tests/GameBotsTests/MatgoBotTests.swift`

**Interfaces:** Produces `public enum MatgoBot { public static func choose(_ state: Matgo.State, seat: Int, level: BotLevel, rng: inout SplitMix) -> Matgo.Move }`. 봇은 `hands[상대]`와 `deck`을 읽지 않는다(시험이 상대 손패·더미를 바꿔도 같은 수를 고르는지 본다).

- [ ] 시험: 세 단계가 늘 `legalMoves` 안의 수를 고른다, 씨앗 300판을 모두 끝낸다(나가리 포함), 상대 손패·더미만 바꾼 상태에서 같은 수, 어려움이 쉬움을 200판 중 65% 이상 이긴다, 보통이 쉬움을 55% 이상 이긴다. 실패 → 구현(쉬움: 무작위 합법 수·고는 무작위, 보통: 이번 차례에 얻는 점수·피·족보 가치를 탐욕으로, 어려움: 보통 + 상대 족보를 완성시킬 패를 바닥에 남기지 않기·흔들기·폭탄·고/스톱을 남은 더미와 상대 점수로 판단) → 통과. 커밋.

### Task 6: 앱 연결

**Files:** Modify `App/Games/GameCatalog.swift`(`GameID.matgo`), `App/AppContainer.swift`(맞고 상태·컴퓨터 판 열기·이어하기·보상 표), `App/YachtDiceApp.swift`(라우팅), `App/Design/Theme.swift`(`GameAccent` 맞고 장밋빛 `#F38DA8`/`#46192B`), 그 밖에 `GameID` switch가 있는 곳(`AvatarView`·`SupabaseService` 규칙 버전·`Room.swift` 정원·`TournamentMatchPreviewScreen` — 맞고는 온라인·토너먼트에서 빠짐), Create `App/Games/Matgo/MatgoSession.swift`(엔진 상태 → `MatgoTableModel`, 화면 선택 → `Matgo.Move`), Test `Tests/YachtDiceTests/MatgoSessionTests.swift`

**Interfaces:**
- Consumes: `MatgoTableModel`·`MatgoTableActions`(75669f6), Codex의 `MatgoTableView`·`MatgoMenu`(합친 뒤), `Matgo`, `MatgoBot`.
- Produces: `MatgoSession.model(from state: Matgo.State, mySeat: Int, names:) -> MatgoTableModel`, `MatgoSession.move(for action) -> Matgo.Move`.

- [ ] `MatgoSessionTests`: 내 차례 손패 강조(바닥 같은 월)·흔들기·폭탄 표시, 상대 손패는 장수만, 물음 옮기기 넷, 결과·배수 배지 옮기기, 나가리 배수, 화면 선택 → 수. 실패 → 구현 → 통과.
- [ ] 허브에서 맞고 → 메뉴 → 컴퓨터 단계 → 가위바위보 → 판, 이기면 `claim_bot_reward`. 앱 재시작 뒤 이어 하기. 단위 시험 전체·`MatgoUITests` 통과. 커밋.

### Task 7: 서버 — 컴퓨터 보상에 맞고 더하기

**Files:** Create `supabase/migrations/20261105_matgo_bot.sql`, Test `Tools/SQLTests/test_matgo_bot.py`

- [ ] 시험: `start_bot_game('matgo', 'hard')`가 표를 주고, 60초 전 청구는 'too early', 뒤에는 40,000원, 예전 게임은 그대로. 실패 → `bot_tickets` 게임 check와 `claim_bot_reward`의 최소 시간 case에 맞고 60초 → 통과. `matches`·`rooms` 게임 목록은 19b에서 바꾼다. 커밋.

### Task 8: 합치기·검토·출시 준비

- [ ] Codex B(`feat/p19a-matgo-cards`)·C(`feat/p19a-matgo-ui`)를 합치고 `MatgoTableView`의 패 보기를 `HwatuCardView`로 바꿔 끼운다. 단위·패키지·SQL·UI 전체 시험.
- [ ] 가지 전체 최종 검토(가장 좋은 모델) → Critical·Important 고침(RED→GREEN) → 미룬 Minor 목록.
- [ ] 출시 전 사용자 확인: 다듬은 화투 그림의 CC BY-SA 공개 장소, 운영 반영(20261105 적용), 빌드 올리기.
