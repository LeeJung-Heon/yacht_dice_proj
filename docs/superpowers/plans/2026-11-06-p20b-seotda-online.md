# P20b 섯다 온라인 대전 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 로비·대기실에서 2–4인 섯다 방을 열고 서버가 섞고 나눠 쥔 패로 두며, 판마다 서버가 판정·정산하고, 사람과 서버 컴퓨터가 섞여 앉으며, 컴퓨터 대전에도 경기 시작 가위바위보를 붙인다.

**Architecture:** 판의 원본은 비밀 표 `seotda_secrets`(엔진 상태 JSON)에 두고 `matches.log.seotda`에는 공개 투영(view)만 둔다. 서버 판정은 20a Swift 엔진 `Seotda`를 plpgsql로 옮긴 함수 묶음이고, 두 엔진이 같은 답을 내는지는 Swift가 만든 기준 수열(`Tools/SQLTests/seotda_vectors.json`)을 SQL 시험이 수마다 재생해 맞춘다. 사람이 둘인 2인 방은 2좌석 행과 P15 가위바위보로, 사람이 둘 이상인 3–4인 방은 N좌석 행(18b)과 여럿 가위바위보로 열고, 사람이 하나인 방은 20a 판 세션으로 기기 안에서 돈 없이 둔다. 앱은 `seotda_move`·`seotda_hand` RPC와 행 방송만 쓰는 새 세션 `SeotdaOnlineMatch`로 20a 판 화면을 그린다.

**Tech Stack:** Swift 6, Swift Testing, SwiftUI, XcodeGen, Supabase Postgres(plpgsql, pgcrypto) 마이그레이션 둘, Deno(notify-turn).

**Spec:** `docs/superpowers/specs/2026-11-05-p20-seotda-design.md`("결정한 것 — 한 판의 흐름", "결정한 것 — 베팅", "결정한 것 — 온라인 대전 (20b)", "하면 안 되는 것", "완료 기준"의 20b). 사용자 결정 출처는 `.superpowers/design-drafts/account/DECISIONS.md`의 "섯다"·"돈"·"방·대기실"·"가위바위보 선공" 절이다.

## Global Constraints

- 규칙은 20a 엔진 그대로다: `Seotda.rulesVersion = 1`, 패 ID는 `HwatuCard` rawValue(`08-gwang` 꼴), 20장 순서는 `Seotda.deck`, 고르기 순서는 `Seotda.Move.allCases`(die·check·call·ttadang·half), 모든 금액은 만 원 올림이고 판 한도는 그 판을 시작할 때 앉은 좌석의 판 칩 최솟값이다.
- 판돈(앤티)은 1만·2만·5만·10만 원이다. 앉기·준비·시작에는 쓸 수 있는 돈이 판돈 × 10 이상이어야 하고, 시작할 때 사람마다 min(쓸 수 있는 돈, 판돈 × 50)에서 만 원 아래를 버린 금액을 묶어 그 금액이 그 사람의 판 칩이다.
- 컴퓨터 좌석: 사람이 둘 이상이면 서버가 두고 판 칩은 판돈 × 50(지갑과 무관)이다. 사람이 이기면 사람들이 낸 돈만 받고 컴퓨터가 낸 칩은 사라지며, 컴퓨터가 이기면 사람마다 그 판에 낸 돈을 돌려받는다. 사람끼리 오간 돈의 합은 늘 0이다. 사람이 하나인 방은 기기 안 판이고 돈도 보상도 없다.
- 시계: 고르기 한 번에 30,000ms다. 넘으면 서버가 체크(할 수 있으면) 아니면 다이로 대신 고르고, 세 번 이어 넘긴 사람은 그 판을 다이하고 일어난다. 자리 비움 25초·끊김은 P15·18b 규칙이고, 판 도중 나간 사람은 그 판을 다이하며 이미 낸 돈은 판돈에 남는다. 첫 판의 패를 나누기 전에 깨진 판은 무효로 모두 돌려받는다.
- 경기 도중 앉은 사람이 하나가 되면 컴퓨터가 남아도 경기가 끝난다. 일어난 사람은 그때의 판 칩을 곧바로 돌려받는다.
- 남의 패와 더미 순서는 `seotda_secrets`에만 있고 `matches` 행·`log`·방송(`realtime.sent`)·notify-turn 본문(`net.calls`)·`seotda_hand`의 다른 좌석 결과·오류 문구 어디에도 나오지 않는다. 다이한 패와 혼자 남아 이긴 패는 끝까지 공개하지 않는다. 섞기는 `extensions.gen_random_bytes`다.
- 앱은 섯다 판 행에 직접 쓰지 못한다. 수는 `seotda_move(p_match, p_revision, p_move)`로만 보낸다.
- 예전 앱(빌드 ≤26)을 깨지 않는다: 기존 RPC 시그니처는 그대로 두거나 기본값 있는 인자만 더하고, `seotda` 규칙 버전을 보내지 않는 앱은 섯다 방에 앉지 못하며, 인자 없는 `my_invites()`와 `my_invites(p_matgo => true)`에는 섯다 초대가 없다. 20a 저장(`SeotdaSave`)은 새 앱에서도 그대로 읽힌다.
- 서버 함수는 운영의 최신 정의(`20261107`·`20261108`·`20261109`) 위에서 고친다. 운영 반영 전에 바꿀 함수마다 운영 `md5(prosrc)`가 저장소 직전 정의와 같은지 확인한다.
- 화면은 Codex가 지시문 `.superpowers/design-fix/CODEX-seotda-online.md`로 받는다. 엔진·서버·연결·고정 장면은 Claude가 한다. 화면 글자는 이름·돈·남은 초·족보 이름·단추 이름만이다. Codex가 07101F69·357F3E9E로 시험하는 동안 Claude는 64A5E02A에서 시험한다.
- 운영 DB 반영, notify-turn 배포, Game Center 리더보드 `wins.seotda` 만들기, TestFlight 업로드는 사용자 승인 뒤에 한다. 업로드는 `DEVELOPER_DIR=/Applications/Xcode-27.1.app/Contents/Developer ASC_KEY_PATH="$PWD/Tools/Release/keys/AuthKey_P5KWZAUGDH.p8" ASC_KEY_ID=P5KWZAUGDH DEVELOPMENT_TEAM=9P8KX3RJRR Tools/Release/upload.sh`이고 비밀 키는 커밋하거나 출력하지 않는다.

## Review Focus

1. 사람이 컴퓨터를 이긴 판과 컴퓨터가 이긴 판, 재경기가 섞여 이어져도 사람끼리의 지갑 합이 0이고 누구도 묶음보다 많이 잃지 않으며, 일어난 사람이 그 판에 낸 돈은 판이 끝난 뒤 정확히 돌려받거나 잃는다 — Task 1 `집_좌석이_낀_무작위_판의_사람_칩_합`, Task 7 `house_money_zero_sum`, `leaver_bets_settle_after_hand`.
2. 내 차례가 아닐 때 나가면 그 판을 다이하고 일어나며, 내 차례였으면 다음 살아 있는 사람으로 넘어가고, 살아 있는 사람이 하나가 되면 공개 없이 끝난다 — Task 1 `차례_밖에서_나가면_다이하고_일어난다`, Task 8 `leave_mid_hand`.
3. 재경기가 연달아 나는 판은 매번 새로 섞은 더미로 나누고, 재경기 전 공개한 패와 다이한 사람의 패가 이후의 view·방송에 다시 나오지 않는다 — Task 2 기준 수열의 `double_rematch`, Task 7 `rematch_hides_old_hands`.
4. 같은 revision으로 두 번 보낸 수와 재접속 뒤 옛 revision의 수는 `'stale revision'`이고, 앱은 오류 없이 최신 view와 패를 다시 읽으며, 서버 컴퓨터가 이어 두어 revision이 여러 칸 뛰어도 앱은 그 사이 사건을 순서대로 재생한다 — Task 7 `stale_revision`, Task 10 `staleRevisionRefetches`·`botChainPlaysAllEvents`.
5. 시작 직전 잔액이 판돈 × 10 아래로 줄면 `'insufficient funds'`로 아무것도 묶지 않고, × 10과 × 50 사이면 만 원 아래를 버린 그 금액만 묶는다 — Task 6 `start_rechecks_balance`.

## 계획에서 정한 것 (사용자 확인용, 실행 때 Ruling으로 옮긴다)

1. 행 모양: 사람 둘·자리 둘인 방은 2좌석 행(host·guest, P15 가위바위보: 이긴 사람이 선·후를 고르고 방향은 시계 방향), 자리 셋·넷에 사람이 둘 이상인 방은 N좌석 행(18b, 여럿 가위바위보: 이긴 사람이 선이 되고 방향을 고른다)이다.
2. 엔진에 "집 좌석"(`State.house`)을 둔다. 집 좌석이 낀 판의 정산은 위 돈 규칙대로 하고 사건 `.vanished(amount:)`(사람이 이겨 컴퓨터 칩이 사라짐)·`.refunded(seat:amount:)`(컴퓨터가 이겨 사람이 돌려받음)를 낸다. 20a 컴퓨터 대전은 `house = nil`로 지금 그대로다.
3. 공개 직전에 엔진이 `.reveal(order:)`(그 판의 선부터 방향대로 살아 있는 좌석)를 낸다. 화면은 이 순서로 펴므로 이어 하기·온라인 모두 순서가 맞다(20a 미룬 문제 2).
4. 서버 컴퓨터는 Swift 봇의 승률 표(쌍 190개·첫 장 20개)를 마이그레이션의 상수 표로 넣고 같은 판단식을 plpgsql로 옮긴다. 난수는 `gen_random_bytes`, 시험은 `yacht.seotda_bot_rolls`(앱 요청에서는 무시)로 고정한다. Swift 봇과 수열이 같을 필요는 없고, 컴퓨터는 자기 패와 공개 정보만 읽는다.
5. 컴퓨터 차례는 사람의 수를 적용한 같은 쓰기 안에서 사람 차례가 오거나 판이 끝날 때까지 이어 두고, 사건을 이어 붙여 한 번에 쓴다.
6. 판 칩 = 지갑 묶음이다. 쓰기마다 사람 좌석의 묶음을 (판 칩 + 이번 판에 낸 돈 − 이미 돌려준 돈)에 맞추고, 그 차이를 `wallet_entries`의 `win`·`loss`로 남긴다(판마다의 손익). 일어난 좌석은 그때의 판 칩을 곧바로 돌려받고, 그 판에 낸 돈은 판이 끝나 정해진 뒤 돌려받거나 잃는다.
7. 둘째로 마지막인 사람이 판 도중 일어나면 그 판은 끝까지 치고(남은 사람이 이기면 나간 사람이 낸 돈을 받는다), 판이 끝나면 경기를 끝낸다.
8. 일어난 사람은 결과 카드(묶은 돈 대비 손익)를 본 뒤 대기실로 간다. 관전은 없다(설계의 비목표).
9. 전적은 새 표 `seotda_seats(match_id, seat, uid, held, released)`의 손익 부호로 매긴다(이김 > 0, 비김 = 0, 짐 < 0).
10. 컴퓨터 대전 가위바위보: 컴퓨터 하나면 지금의 `OpeningSession(mode: .computer(...))`(이긴 사람이 선·후), 둘·셋이면 기기 안 여럿 가위바위보 심판 `LocalGroupOpeningTransport`(서버 `group_rps_settle`를 옮김, 컴퓨터 손은 무작위, 컴퓨터가 고르면 시계 방향)로 `MultiOpeningSession`을 돌린다. 가위바위보 중에 나가면 저장 없이 끝난다(보상 표는 이미 받았으므로 그만둔 것과 같다).
11. 마이그레이션은 둘로 나눈다: `20261110_seotda_engine.sql`(순수 판정·봇), `20261111_seotda_online.sql`(표·방·RPC·시계·정산·전적).

---

### Task 1: 엔진 보강 — 집 좌석·나가기·대신 고르기·공개 순서

**Files:** Modify `Packages/GameCore/Sources/GameCore/Seotda.swift`, `SeotdaBetting.swift`, Create `Packages/GameCore/Tests/GameCoreTests/SeotdaOnlineRulesTests.swift`, Modify `Packages/GameCore/Tests/GameCoreTests/SeotdaFlowTests.swift`

**Interfaces:**
- Produces:
  - `Seotda.State.house: [Bool]?`(nil이면 20a 그대로, 저장 호환을 위해 옵셔널), `Seotda.start(chips:ante:dealer:clockwise:seed:house: [Bool]? = nil)`·`start(chips:ante:dealer:clockwise:deck:rng:house:)`.
  - `Seotda.Event`에 `.reveal(order: [Int])`, `.vanished(amount: Int)`, `.refunded(seat: Int, amount: Int)`를 더한다. 기존 사건의 모양은 바꾸지 않는다.
  - `Seotda.leave(_ seat: Int, from s: State) -> State`: 살아 있으면 `.bet(seat, .die, 0)`, 앉아 있으면 `.stoodUp(seat)`. 판 칩은 그대로 두고, 차례였으면 다음 사람에게, 바퀴가 끝났으면 다음 단계로, 살아 있는 사람이 하나면 `.uncontested`와 정산으로 간다.
  - `Seotda.defaultMove(_ s: State) -> Move`: 체크가 합법이면 체크, 아니면 다이.
  - 집 좌석 정산(`settle`): 이긴 사람이 집이 아니면 사람 좌석들이 낸 돈(`bets`)의 합만 받고 집 좌석이 낸 합은 `.vanished`로 사라진다. 이긴 사람이 집이면 사람 좌석마다 낸 돈을 `.refunded`로 돌려받고 집 좌석이 낸 합을 이긴 집 좌석이 받는다. `.won(seat:pot:)`의 `pot`은 이긴 사람이 실제로 받은 금액이다.

- [ ] `SeotdaOnlineRulesTests`를 쓴다:
  - `사람이_이기면_사람_몫만_받고_컴퓨터_칩은_사라진다`: 고정 더미, 사람 둘·집 하나, 이긴 사람 칩 증가 = 사람 `bets` 합, `.vanished(amount: 집 bets)`.
  - `컴퓨터가_이기면_사람마다_낸_돈을_돌려받는다`: 사람 좌석마다 `.refunded`이고 칩이 그 판 앞과 같다.
  - `집_좌석이_낀_무작위_판의_사람_칩_합`: 씨앗 300개·좌석 수 2–4·집 좌석 무작위·`SeotdaBot` 쉬움, 판이 시작할 때마다 사람 좌석의 (칩 + bets) 합이 처음과 같다.
  - `차례_밖에서_나가면_다이하고_일어난다`, `차례에_나가면_다음_살아_있는_사람에게_간다`, `둘이서_나가면_공개_없이_끝난다`, `나간_사람의_칩은_그대로이고_다음_판에_앉지_않는다`.
  - `대신_고르기는_체크_아니면_다이`.
  - `공개_직전에_선부터_방향대로_순서를_낸다`: 반시계 4인, 선이 다이한 판에서 `.reveal(order:)`가 `.showdown` 바로 앞이다.
  - `빌드26_저장을_읽는다`: 20a가 저장한 꼴의 JSON 문자열(`house` 키 없음)을 `State`로 읽는다.
- [ ] `SeotdaFlowTests`에 `연달은_재경기도_판돈과_한도가_이어진다`(고정 더미로 동점 → 재경기 → 동점 → 재경기 → 승: 앤티 한 번, `pot`·`bets`·`cap`이 이어지고 칩 합 보존)를 더한다(20a 미룬 문제 6의 둘째).
- [ ] 실패를 본다 → 구현 → 통과. 커밋.

Run: `swift test --package-path Packages/GameCore` → 모두 통과(20a의 160개 포함).

### Task 2: 전송 형식과 기준 수열 (Swift)

**Files:** Create `Packages/GameCore/Sources/GameCore/SeotdaWire.swift`, `Packages/GameCore/Tests/GameCoreTests/SeotdaWireTests.swift`, `Packages/GameBots/Tests/GameBotsTests/SeotdaVectorTests.swift`, `Tools/SQLTests/seotda_vectors.json`(생성물)

**Interfaces:**
- Produces(모두 `Codable, Equatable, Sendable`, 키 이름 고정, nil은 키를 뺀다 — Swift가 자동으로 만드는 Codable 모양에 서버가 묶이지 않게 한다):
  - `SeotdaWire.Move`는 `"die"|"check"|"call"|"ttadang"|"half"` 문자열.
  - `SeotdaWire.Event { type; seat?; seats?; amount?; move?; order?; hands?: [String: [String]]; result?; reason?; pot?; winner? }`, `init(_ e: Seotda.Event)`, `var event: Seotda.Event?`. `type`은 사건 이름 그대로(`ante`·`dealt`·`bet`·`secondRound`·`reveal`·`showdown`·`uncontested`·`rematch`·`won`·`vanished`·`refunded`·`stoodUp`·`matchOver`)이고, `dealt`에는 패가 없다.
  - `SeotdaWire.State`: 엔진 상태에서 `rng`를 뺀 모든 필드, `init(_ s: Seotda.State)`, `func state(rng: UInt64) -> Seotda.State`.
  - `SeotdaWire.View { players, ante, chips, seated, house?, dealer, clockwise, alive, cardCounts, pot, bets, roundBets, raised, cap, round, turn?, handNumber, rematch?, options: [{move, amount}], events }`, `static func view(_ s: Seotda.State) -> View`. `options`는 차례 좌석의 합법 수와 금액이고(차례가 없으면 빈 배열), 패는 `showdown` 사건 안에만 있다.
- 기준 수열 파일: `{ rulesVersion: 1, deck: [20], pairs: [{a, b, step, name, special?}], bot: { pairs: [{a, b, equity}], first: [{card, equity}] }, games: [{ name, players, chips, ante, dealer, clockwise, house?, deck: [20], initial, steps: [{ seat, move? , leave?, options, decks?: [[20]], state, view }] }] }`. `pairs`는 190쌍 전부의 판정, `bot`은 `SeotdaBot.pairEquity`·`firstCardEquity` 표 그대로이고, `decks`는 그 수가 낳은 새 섞기(다음 판·재경기)의 더미 순서를 차례대로 담는다.

- [ ] `SeotdaWireTests`: 수 다섯과 사건 열셋의 왕복, `JSONEncoder(.sortedKeys)` 결과가 위 키와 같음(예: `{"amount":10000,"move":"call","seat":1,"type":"bet"}`), view에 패 ID가 `showdown` 사건 말고는 없음, view의 `options`가 `legalMoves`·`amount`와 같음, `State(wire).state(rng:)`가 원래 상태와 같음. 실패 → 구현 → 통과. 커밋.
- [ ] `SeotdaVectorTests`: 씨앗 1부터 좌석 수·방향·집 좌석을 씨앗으로 바꿔 가며 `SeotdaBot`(단계도 씨앗으로) 수와 가끔의 `leave`·`defaultMove`로 판을 끝까지 두되, 섞을 때마다 쓴 더미를 그 수의 `decks`에 남긴다. 특징 `two_seats·four_seats·counterclockwise·gusa_rematch·meongteongguri_rematch·tie_rematch·double_rematch·amhaeng_catch·ttaengjabi_catch·uncontested_round1·uncontested_round2·cap_clamp·stood_up·match_over·house_human_win·house_bot_win·leave_on_turn·leave_off_turn·default_check·default_die`를 모두 덮을 때까지 모으고(최대 20,000판, 고르는 판 24판 이하) 못 덮으면 빠진 이름으로 실패한다. 결과가 저장소 파일과 같아야 통과하고 `SEOTDA_WRITE_VECTORS=1`이면 파일을 쓴다(한 줄 JSON, sortedKeys). 실패 → 구현 → 파일 생성 → 통과. 커밋.

Run: `swift test --package-path Packages/GameCore && swift test --package-path Packages/GameBots` → 모두 통과.

### Task 3: 앱 규칙·화면 모형 계약·고정 장면 → Codex

**Files:** Modify `App/Online/StakeRules.swift`, `App/Games/Seotda/SeotdaTableModel.swift`, `App/Games/Seotda/SeotdaSession.swift`, `App/Games/Seotda/SeotdaTableModel+Fixtures.swift`, Test `Tests/YachtDiceTests/StakeRulesTests.swift`, `Tests/YachtDiceTests/SeotdaSessionTests.swift`, `Tests/YachtDiceTests/SeotdaFixtureTests.swift`, Create `.superpowers/design-fix/CODEX-seotda-online.md`(초안 있음)

**Interfaces:**
- Produces:
  - `StakeRules.seotdaStakes = [10_000, 20_000, 50_000, 100_000]`, `options(for: .seotda)`, `minimumBalance(for: .seotda, stake:) = stake × 10`, `maxHold(for: .seotda, stake:) = stake × 50`, `defaultStake(for: .seotda, available:)`는 `minimumBalance ≤ 쓸 수 있는 돈`인 가장 큰 판돈(없으면 nil).
  - `SeotdaTableModel.online: Online?`, `struct Online: Equatable, Sendable { var stake: Int; var present: [Int: Bool]; var held: Int }`(held = 내가 묶은 돈), `SeotdaTableModel.Result.net: Int?`(온라인만, 돌려받은 돈 − 묶은 돈), `SeotdaTableModel.revealOrder: [Int]?`(마지막 `.reveal` 사건), `struct SeotdaClockReading { let turn: (Int) -> OpeningSession.Countdown?; let away: (Int) -> OpeningSession.Countdown? }`.
  - `SeotdaSession.model(view: SeotdaWire.View, hand: [HwatuCard], mySeat: Int, players: [Seat], result: Result?, online: Online?) -> SeotdaTableModel`: 같은 상태에서 `model(_ state:mySeat:players:result:)`와 같은 모형(online 제외)이다.
  - `SeotdaFixtureScene`에 `online-my-turn`(4인, 사람 둘·컴퓨터 둘, 내 차례, 두 시계), `online-away`(상대 자리 비움), `online-leave`(나가기 확인), `online-house-win`(사람이 이겨 `.vanished`), `online-house-refund`(컴퓨터가 이겨 `.refunded`), `online-result`(일어나 결과, net −3만 원)을 엔진 상태로 만든다. 고정 장면 안에서 `OpeningSession.Countdown`을 만들어 넣는다.

- [ ] 시험: `StakeRulesTests`의 섯다 선택지·최소 잔액·최대 묶음·기본값(쓸 수 있는 돈 25만이면 2만, 9만 9천이면 nil), `SeotdaSessionTests`의 `view로_만든_모형이_상태로_만든_모형과_같다`(기준 수열의 수마다·좌석마다, 내 패만 넣어), `revealOrder`가 사건에서 옴, `SeotdaFixtureTests`의 새 장면 여섯. 실패 → 구현 → 통과. 커밋.
- [ ] Codex 지시문(`CODEX-seotda-online.md`)의 작업 공간을 채우고, 이 커밋에서 가른 워크트리 `p20b-seotda-ui`(가지 `feat/p20b-seotda-ui`)의 Codex 터미널에 보낸다. 감시를 띄운다.

Run: `xcodebuild … -destination id=64A5E02A… -only-testing:YachtDiceTests test` → 모두 통과.

### Task 4: 컴퓨터 대전 가위바위보·방 컴퓨터 판·20a 세션 문제

**Files:** Create `App/Game/Opening/LocalGroupOpeningTransport.swift`, Modify `App/Games/Seotda/SeotdaLocalMatch.swift`, `App/Games/Seotda/SeotdaScreen.swift`, `App/AppContainer.swift`(`startRoomBotGame(.seotda)`, 섯다 이어 하기 상태), `App/Online/WalletStore.swift`(`finishComputerGame`이 이번 청구 결과를 돌려줌), Test `Tests/YachtDiceTests/LocalGroupOpeningTests.swift`, `Tests/YachtDiceTests/SeotdaLocalMatchTests.swift`, `Tests/YachtDiceTests/AppContainerTests.swift`

**Interfaces:**
- Produces:
  - `final class LocalGroupOpeningTransport: TurnTransport`(가위바위보 부분만 쓰고 나머지는 빈 구현): `init(seats: Int, bots: Set<Int>, hands: (_ round: Int, _ seat: Int) -> Hand = 무작위)`, `openingStatus`, `throwHand(_:)`, `chooseDirection(_:)`. 판정은 `group_rps_settle`(20261103:377-432)과 같다: 모두 같거나 셋이 다 나오면 다시(`allSame`·`allThree`), 이긴 손이 여럿이면 그들만 다시, 하나 남으면 고를 사람, 컴퓨터가 고르면 시계 방향. 결정되면 `firstSeat`·`direction`·`seed`가 붙는다.
  - `SeotdaLocalMatch`: 새 경기는 가위바위보로 시작한다. `opening: OpeningSession?`(컴퓨터 하나)·`multiOpening: MultiOpeningSession?`(둘·셋), 결정되면 `Seotda.start(chips:ante:dealer:clockwise:seed:)`로 판을 열고 그때부터 저장한다. `init(computers:seed:store:rewards:hands: ((_ round: Int, _ seat: Int) -> Hand)? = nil)`(시험이 컴퓨터 손을 정한다, 컴퓨터 하나일 때는 `OpeningSession`의 `forcedHand`로 넘긴다). 방 컴퓨터 판은 `rewards: NoSeotdaRewards`(보상 없음)와 좌석마다의 단계로 연다.
  - `WalletStore.finishComputerGame(won:) -> BotReward?`(이번 청구로 받은 것), `WalletSeotdaRewards`가 이것을 쓴다(20a 미룬 문제 5).
  - `AppContainer.savedSeotda`를 관찰되는 저장 값으로 바꿔, 이어 하기가 실패하면 메뉴 카드가 바로 사라진다(20a 미룬 문제 1).

- [ ] 시험:
  - `LocalGroupOpeningTests`: 셋이 모두 같으면 `allSame` 다시, 셋이 다 나오면 `allThree`, 이긴 손 둘이면 둘만 다시, 사람이 마지막이면 `chooser`가 사람이고 고른 방향이 붙음, 컴퓨터가 마지막이면 시계 방향으로 바로 결정.
  - `SeotdaLocalMatchTests`: `컴퓨터_하나면_가위바위보_뒤_이긴_사람이_선을_고른다`, `컴퓨터_셋이면_여럿_가위바위보로_선과_방향을_정한다`(고른 반시계가 `state.clockwise == false`), `가위바위보_전에는_저장하지_않는다`, `이어_받은_판을_끝까지_두면_한_번만_청구한다`(20a 미룬 문제 6의 첫째: `resumed`로 끝까지 두어 `begin`이 없고 `finished == [true]`), `한_판_더_직후_옛_보상을_보이지_않는다`.
  - `AppContainerTests`: `쓸_수_없는_섯다_저장은_이어하기가_사라진다`, `섯다_방_컴퓨터_판은_좌석마다_단계로_보상_없이_연다`.
- [ ] 실패 → 구현(`SeotdaPlayScreen`에 `.openingLayer(...)`와 `MultiOpeningView`를 붙인다) → 통과. 커밋.

Run: `xcodebuild … -destination id=64A5E02A… -only-testing:YachtDiceTests test` → 모두 통과.

### Task 5: 서버 순수 판정·컴퓨터 `20261110_seotda_engine.sql`

**Files:** Create `supabase/migrations/20261110_seotda_engine.sql`, `Tools/SQLTests/test_seotda_engine.py`

**Interfaces:**(모두 `set search_path = ''`, 앱 실행 권한 없음, JSON은 Task 2의 `SeotdaWire`)
- `seotda_card_ord(p_id text) returns integer`(`Seotda.deck` 순서 0–19, 모르면 null), `seotda_evaluate(p_a text, p_b text) returns jsonb`(`{step, name, special?}`), `seotda_resolve(p_hands jsonb) returns jsonb`(`SeotdaShowdown`과 같은 모양).
- `seotda_shuffle() returns jsonb`: `yacht.seotda_decks`가 있고 `session_user <> 'authenticator'`이면 첫 순서를 꺼내고 나머지를 세션 설정으로 되쓰며, 아니면 `gen_random_bytes` 거절 표본의 치우침 없는 Fisher–Yates.
- `seotda_start(p_chips jsonb, p_ante integer, p_dealer integer, p_clockwise boolean, p_house jsonb) returns jsonb`, `seotda_options(p_state jsonb) returns jsonb`, `seotda_apply(p_state jsonb, p_seat integer, p_move text) returns jsonb`(차례가 아니거나 합법이 아니면 `'illegal move'`), `seotda_leave(p_state jsonb, p_seat integer) returns jsonb`, `seotda_default_move(p_state jsonb) returns text`, `seotda_view(p_state jsonb) returns jsonb`, `seotda_current_seat(p_state jsonb) returns integer`.
- 판정·베팅·정산은 `SeotdaHand.swift`·`SeotdaShowdown.swift`·`SeotdaBetting.swift`·`Seotda.swift`를 줄 단위로 옮기고, 배열 순서와 사건 순서도 Swift와 같게 둔다.
- 컴퓨터: 표 `seotda_bot_pairs(a text, b text, equity double precision)`·`seotda_bot_first(card text, equity double precision)`(상수, 앱 권한 없음, 값은 `SeotdaBot`의 표 그대로), `seotda_bot_move(p_state jsonb, p_seat integer, p_level text) returns text`(그 좌석의 패와 공개 정보만 읽는다; 난수는 `seotda_bot_roll()` — `yacht.seotda_bot_rolls`가 있고 앱 요청이 아니면 거기서, 아니면 `gen_random_bytes`).

- [ ] `test_seotda_engine.py`(null 키를 재귀로 지운 뒤 비교):
  - 패 20장의 ord, 190쌍의 `seotda_evaluate`가 `pairs`와 같다.
  - 판마다 `seotda_start(..)`가 `initial`과 같다. 수마다(`decks`가 있으면 `yacht.seotda_decks`를 먼저 넣고) `seotda_apply`/`seotda_leave`가 `state`와, `seotda_view`가 `view`와, `seotda_options(이전)`이 `options`와 같다.
  - 차례 아닌 좌석·없는 수는 `'illegal move'`이고 오류 문구에 패 ID가 없다.
  - 설정 없이 섞은 2,000번에서 20장 모두가 맨 앞에 한 번 이상 나오고 두 번 연속 같은 순서가 없다. 설정이 있어도 authenticator 흉내 세션은 무시한다.
  - `seotda_bot_move`는 단계 셋 모두 늘 합법이고, 남의 패와 더미만 바꾼 두 상태에서 같은 굴림이면 같은 수이며, `seotda_bot_pairs`가 기준 파일의 봇 표(Task 2가 파일에 함께 쓴다)와 같다.
- [ ] 실패 → 구현 → 통과. 커밋.

Run: `PG_PORT=55471 Tools/SQLTests/run.sh test_seotda_engine.py` → 통과.

### Task 6: 방·판돈·예전 앱 막기·시작 (`20261111_seotda_online.sql` 1부)

**Files:** Create `supabase/migrations/20261111_seotda_online.sql`, `Tools/SQLTests/test_seotda_rooms.py`

**Interfaces:**
- `stake_allowed('seotda', s)`는 (10000, 20000, 50000, 100000), `stake_minimum('seotda', s) = s × 10`. 게임 제약 `matches_game_check`·`rooms_game_check`에 `seotda`를 더한다(이름은 운영 반영 전에 `pg_constraint`로 확인).
- `create_room`·`room_take_seat`: 섯다 방은 `room_rules_version(p_rules_versions, 'seotda') = 1`이 아니면 `'rules version mismatch'`. `lobby_rooms`의 `p_max_stake` 거르기는 섯다에서 `stake × 10`으로 본다.
- `my_invites(p_matgo boolean default false, p_seotda boolean default false)`로 다시 만들고 `p_seotda`가 거짓이면 섯다 초대를 뺀다(기존 한 인자 함수는 지운다).
- `start_room`의 섯다 갈래: 사람이 하나면 지금처럼 `{kind:'bot', levels}`. 사람이 둘 이상이면 `seotda_start_room(r public.rooms) returns jsonb`로 간다: 사람마다 쓸 수 있는 돈 ≥ 판돈 × 10을 다시 보고(아니면 `'insufficient funds'`, 아무것도 묶지 않음), 자리 둘은 2좌석 행(`opening_initial(2)`), 셋·넷은 N좌석 행(`seat_uids`·`seats`·`clock_initial(bots)`·`opening_initial(n)`)으로 만들고, `log = {"rulesVersion":1}`(앱의 `p_log`는 쓰지 않음)·`stake = 판돈`, 사람마다 `stake_take(.., floor(min(쓸 수 있는 돈, 판돈 × 50) / 10000) × 10000)`과 `seotda_seats` 행을 넣는다. `matches_stake_hold`는 섯다를 건너뛴다.
- 표 `seotda_seats(match_id uuid references matches on delete cascade, seat smallint, uid uuid, held bigint, released bigint not null default 0, primary key (match_id, seat))`, RLS를 켜고 앱 권한 없음.

- [ ] `test_seotda_rooms.py`: 섯다 방은 판돈 1·2·5·10만 원만 되고 50만 원은 기존 판돈 오류, 인원 2–4, 다른 게임 방에 2만 원은 안 됨, 잔액 99,999원은 판돈 1만 원 방에 앉기·준비 `'insufficient funds'`이고 10만 원은 됨, `lobby_rooms('seotda', p_max_stake => 100000)`에 1만 원 방만, 섯다 규칙 버전 없는 `join_room`·`respond_invite`(빌드 26 꼴)는 `'rules version mismatch'`, `my_invites()`·`my_invites(p_matgo => true)`에 섯다 초대 없음·`my_invites(p_seotda => true)`에 있음, `start_rechecks_balance`(준비 뒤 잔액을 9만 9천으로 줄이면 `'insufficient funds'`이고 `held` 모두 0, 잔액 23만 5천이면 23만 원 묶음, 잔액 100만·판돈 1만이면 50만 원 묶음), 사람 둘·자리 둘은 2좌석 행, 사람 둘·컴퓨터 둘은 N좌석 행이고 컴퓨터 좌석은 묶지 않음, 사람 하나·컴퓨터 셋은 `{kind:'bot'}`, 기존 `test_lobby.py`·`test_stakes.py`·`test_matgo_rooms.py` 그대로 통과. 실패 → 구현 → 통과. 커밋.

Run: `PG_PORT=55471 Tools/SQLTests/run.sh test_seotda_rooms.py test_lobby.py test_stakes.py test_matgo_rooms.py` → 통과.

### Task 7: 서버가 쥐는 판·컴퓨터·판마다 정산 (`20261111` 2부)

**Files:** Modify `supabase/migrations/20261111_seotda_online.sql`, Create `Tools/SQLTests/test_seotda_online.py`

**Interfaces:**
- 표 `seotda_secrets(match_id uuid primary key references matches on delete cascade, state jsonb not null, updated_at timestamptz not null default now())`, RLS를 켜고 정책 없이 `revoke all … from public, anon, authenticated`.
- 트리거 `matches_guard_seotda`(BEFORE INSERT OR UPDATE): `current_user = 'authenticated'`이고 섯다 판이면 insert와 `log·event_count·turn_seat·status·winner_seat·totals·throws` 바꾸기를 `'server owned match'`로 막는다. `turn_limit_ms('seotda') = 30000`.
- `rps_choose_as`(2좌석)와 `group_rps_choose`(N좌석)가 선을 정한 뒤 섯다면 `seotda_begin(p_match uuid, p_dealer integer, p_clockwise boolean, p_now timestamptz)`를 부른다: 칩은 사람 좌석 `seotda_seats.held`·컴퓨터 좌석 판돈 × 50, `house` = 컴퓨터 좌석, 2좌석 행은 시계 방향. `seotda_start` → 컴퓨터 사슬 → 쓰기.
- `seotda_write(p_match uuid, p_state jsonb, p_mover integer, p_now timestamptz)`(내부): 비밀 표, `log.seotda = view`(그 쓰기의 사건을 모두 담는다), `event_count + 1`, `turn_seat`, 시계 step(차례 좌석이 바뀌면 30초를 새로 채움), 사람 좌석의 돈 맞추기(계획에서 정한 것 6: 새 묶음 = 칩 + bets − released, 차이를 `wallet_entries` `win`·`loss`와 `stake_holds`·`wallets.held`에 반영, 일어난 좌석은 칩을 곧바로 풀고 `released`에 더하며 N좌석 시계에서는 빠짐(`clock_drop`, 까닭 `'stood'`)으로 둔다), 앉은 사람이 하나가 되고 진행 중인 판이 없으면 `status='finished'`와 남은 묶음 모두 풀기.
- `seotda_move(p_match uuid, p_revision integer, p_move text) returns jsonb`(security definer, authenticated): 참가자가 아니면 `'not a participant'`, 먼저 `clock_tick_as(p_match, now())`, 진행 중이 아니면 `'match not playing'`, `p_revision <> event_count`면 `'stale revision'`, 차례 좌석이 아니면 `'not your turn'`, `seotda_apply` 뒤 컴퓨터 차례면 `seotda_bot_move`로 이어 두고(계획에서 정한 것 5) `seotda_write`. 돌려주는 값은 `{seat, revision, view, hand}`다.
- `seotda_hand(p_match uuid) returns jsonb`: `{seat, revision, view, hand}`(부른 사람 좌석의 이번 판 패만, 나누기 전이면 `hand: []`·`view: null`).

- [ ] `test_seotda_online.py`:
  - 사람 둘(2좌석)과 사람 셋·컴퓨터 하나(N좌석) 방에서 가위바위보로 선을 정할 때 `yacht.seotda_decks`·`yacht.seotda_bot_rolls`를 넣고, 기준 수열 셋을 사람들이 `seotda_move`로 끝까지 두면 수마다 `log->'seotda'`가 `view`와 같다(컴퓨터 판은 컴퓨터 수가 사슬로 붙은 view).
  - 숨김: 모든 쓰기 뒤 그 시점 비밀 표의 패와 더미 ID가 공개된 `showdown` 밖에서는 `matches` 행 전체·`realtime.sent` 모든 레코드·`net.calls` 본문에 없다. 다이한 패·혼자 남아 이긴 패는 끝까지 없다. `rematch_hides_old_hands`. `seotda_hand`는 부른 좌석 패만, 비참가자 `'not a participant'`, `seotda_secrets`·`seotda_seats`는 authenticated에 권한 없음.
  - `stale_revision`, `'not your turn'`, `'illegal move'`(문구에 패 ID 없음), 앱의 직접 쓰기 `'server owned match'`.
  - `house_money_zero_sum`: 컴퓨터가 낀 판에서 판마다 사람 지갑 변화의 합이 0이고 `wallet_entries`가 판마다 남으며, 사람이 이긴 판은 컴퓨터 칩만큼 받지 않고, 컴퓨터가 이긴 판은 사람 손익이 0이다.
  - 경기가 끝나면 사람마다 `held − released = 0`, 지갑 합이 시작과 같다.
- [ ] 실패 → 구현 → 통과. 커밋.

Run: `PG_PORT=55471 Tools/SQLTests/run.sh test_seotda_online.py test_seotda_rooms.py test_p15_clock.py test_group.py` → 통과.

### Task 8: 시계·대신 고르기·나가기·무효·전적 (`20261111` 3부)

**Files:** Modify `supabase/migrations/20261111_seotda_online.sql`, Create `Tools/SQLTests/test_seotda_settle.py`

**Interfaces:**
- `clock_tick_as`: 섯다 판에서 마감을 새로 놓쳤으면 `seotda_substitute(p_match uuid, p_now timestamptz)`가 `seotda_default_move`를 적용하고 컴퓨터 사슬 뒤 쓴다. 세 번째 초과(2좌석은 `timeout` 끝, N좌석은 `clock_drop`)와 자리 비움 소진은 `seotda_leave`로 그 좌석을 다이시키고 일어나게 한다.
- `leave_match`: 섯다는 가위바위보 중(패를 나누기 전)이면 `end {reason:'void'}`와 모두 환불, 그 뒤면 `seotda_leave` → `seotda_write`(N좌석은 그 좌석을 빠짐으로).
- 판 끝 처리(`matches_stake_settle`의 섯다 갈래): 남은 묶음을 모두 풀고 `match_settlements`에 `'settled'`(무효는 `'refunded'`). 계획에서 정한 것 7대로 둘째로 마지막인 사람이 판 도중 일어나면 그 판이 끝난 뒤 끝낸다.
- `match_money`의 섯다 갈래: 부른 사람의 `held`·`released`와 상태(일어났거나 끝났으면 `settled`). 전적 `account_game_record(uid, 'seotda')`와 대기실 좌석 승률은 `seotda_seats`의 `released − held` 부호로 센다.

- [ ] `test_seotda_settle.py`: 마감을 지나 `match_tick`하면 체크 가능할 때 체크·아니면 다이로 대신 고르고 `misses = 1`, 세 번 이어 넘긴 사람은 다이하고 일어나 판 칩을 돌려받음, 제때 고르면 `misses = 0`, 내 차례 밖의 `leave_match`(`leave_mid_hand`: 그 판 다이·남은 판 칩 즉시 반환·그 판에 낸 돈은 판 끝 뒤 처리), `leaver_bets_settle_after_hand`(컴퓨터가 이기면 나간 사람도 돌려받고 사람이 이기면 잃음), 둘째로 마지막인 사람이 나가면 그 판 뒤 경기 끝, 가위바위보 중 나가기는 무효·환불·`'refunded'`, 자리 비움 300초 소진은 일어남, 판이 끝나면 방이 대기로, 전적의 이김·비김·짐, `match_money`, 기존 SQL 시험 전체 그대로 통과. 실패 → 구현 → 통과. 커밋.

Run: `PG_PORT=55471 Tools/SQLTests/run.sh` → 모든 SQL 시험 통과.

### Task 9: 차례 알림

**Files:** Modify `supabase/functions/notify-turn/notification.ts`(`gameNames`에 `seotda: "섯다"`), `supabase/functions/notify-turn/notify_test.ts`

- [ ] 시험: 섯다 차례 알림 제목 `[섯다] 차례가 돌아왔어요!`, 섯다 초대 본문의 게임 이름 `섯다`, 본문에 `log`·패 ID가 없음. 실패 → 고침 → `deno test supabase/functions/notify-turn` 통과. 커밋. 배포는 Task 11에서 사용자 승인 뒤에 한다.

### Task 10: 앱 연결 — 온라인 세션과 라우팅

**Files:** Create `App/Games/Seotda/SeotdaOnlineMatch.swift`, `App/Online/SeotdaBackend.swift`(`SeotdaBackend`·`SupabaseSeotdaBackend`·`InMemorySeotdaBackend`), Modify `App/Online/SupabaseService.swift`(`rulesVersions`에 `"seotda": Seotda.rulesVersion`), `App/Online/RoomStore.swift`(`my_invites`에 `p_seotda: true`), `App/AppContainer.swift`(`Status.playingSeotdaOnline`, `startRoom`의 섯다, `launchSupabaseMatch`·`openOnlineMatchID`, 일어난 뒤 대기실로), `App/YachtDiceApp.swift`, `App/Games/Seotda/SeotdaScreen.swift`(`SeotdaOnlineScreen`), `App/Online/GameCenterService.swift`(섯다 이김 = 손익 > 0), Test `Tests/YachtDiceTests/SeotdaOnlineMatchTests.swift`, `Tests/YachtDiceUITests/SeotdaOnlineUITests.swift`

**Interfaces:**
- Consumes: `SeotdaWire`(Task 2), `seotda_move`·`seotda_hand`(Task 7), Task 3 모형 계약, Codex 가지(합친 뒤).
- Produces:
  - `protocol SeotdaBackend: Sendable { func move(match: UUID, revision: Int, move: Seotda.Move) async throws -> SeotdaSnapshot; func hand(match: UUID) async throws -> SeotdaSnapshot }`, `struct SeotdaSnapshot: Decodable, Equatable, Sendable { seat: Int; revision: Int; view: SeotdaWire.View?; hand: [HwatuCard] }`. `InMemorySeotdaBackend`은 Swift 엔진·`SeotdaBot`으로 서버를 흉내 낸다(시험·UI 시험, 고정 씨앗).
  - `@MainActor @Observable final class SeotdaOnlineMatch { init(matchID: UUID, mySeat: Int, players: [SeotdaSession.Seat], stake: Int, held: Int, transport: any TurnTransport, backend: any SeotdaBackend, groupSeats: [GroupSeat]?, openingTiming: OpeningTiming = .standard, clockTiming: ClockTiming = .init()); var model: SeotdaTableModel?; var opening: OpeningSession?; var multiOpening: MultiOpeningSession?; var serverEnd: ServerEnd?; func perform(_ action: SeotdaTableAction) async; func didFinishPresenting(); var clock: SeotdaClockReading; var onFinished: (@MainActor () -> Void)? }` — 선이 정해지거나 방송의 `event_count`가 내 revision보다 크면 `hand`를 다시 읽고, `'stale revision'`은 오류 없이 다시 읽으며, 모형은 `SeotdaSession.model(view:hand:…)`와 `online`이고 결과 `net`은 `wallet.track(…, serverEnded: true)`의 정산 금액이다. 나가기는 `leave_match`다.

- [ ] `SeotdaOnlineMatchTests`(`InMemorySeotdaBackend` + 메모리 전송): 선이 정해진 뒤 내 패만 보이고 남은 장수만, 수를 보내면 revision과 모형 갱신, `staleRevisionRefetches`, `botChainPlaysAllEvents`(revision이 한 칸 올라도 사건 여럿이 순서대로 모형에 있음), 내가 일어나면 결과 `net`, 서버 시간 초과 끝은 `serverEnd`, `leave`는 `leave_match`. 실패 → 구현 → 통과.
- [ ] Codex 가지를 합친다(`xcodegen generate` 후 빌드). `SeotdaOnlineUITests`(`-fakeSeotdaOnline`: 고정 4인 방 시작 → 여럿 가위바위보 → 판 → 내 수 → 컴퓨터 사슬 → 공개 → 일어나 결과와 돈, 시계 배지 `clock.turn.<seat>`), 로비 UI 시험의 섯다 방 만들기(판돈 넷과 최대 금액). 단위 전체·`SeotdaUITests`·`SeotdaOnlineUITests`·`LobbyUITests`·`MatgoUITests`가 17 Pro(07101F69)·17e(357F3E9E)에서 통과. 커밋.

### Task 11: 합치기·검토·출시 준비

- [ ] 패키지·SQL 전체·Deno·단위·UI 전체 시험을 돌린다.
- [ ] 가지 전체 최종 검토(가장 좋은 모델, 이 계획의 Review Focus와 "계획에서 정한 것" 포함) → Critical·Important 고침(RED→GREEN) → 미룬 Minor 목록.
- [ ] 운영 확인 SQL `Tools/SQLTests/prodcheck/seotda_online.sql`(계정 셋을 만들고 `yacht.seotda_decks`로 기준 수열 한 판을 서버 함수로 끝까지 두어 정산·숨김·예전 앱 막기를 확인한 뒤 맨 끝 예외로 모두 되돌림, 결과를 `RESULT…` 한 줄로)과 로컬 대역판·실행기(`test_prodcheck_seotda.py`)를 두고 로컬에서 통과를 본다.
- [ ] 사용자 확인 뒤: 바꿀 함수의 운영 md5와 제약 이름 확인 → `20261110`·`20261111` 적용 → 운영 확인 SQL → notify-turn 배포(`--use-docker`) → Game Center `wins.seotda` 리더보드 → `CURRENT_PROJECT_VERSION` 27 → Xcode 27.1로 TestFlight 업로드.
