# P16a 계정의 뼈대 구현 계획 — Apple 로그인, 닉네임#번호, 기록 옮기기

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Sign in with Apple로 오래 가는 계정을 만들고, `닉네임#번호`를 정하며, 익명 계정의 기록을 그 계정으로 옮기고, 온라인 방을 계정끼리·익명끼리로 가른다.

**Architecture:** 서버는 `accounts` 표와 닉네임·옮기기 RPC를 새 마이그레이션 하나에 두고, 기존 `join_match`·좌석 가드·`link_profile`을 계정 규칙에 맞게 고친다. 서버 규칙은 저장소에 새로 두는 로컬 PostgreSQL 시험대(`Tools/SQLTests`)로 검증한다. 앱은 `SupabaseService`가 세션 복원·Apple 로그인·옮기기를 맡고, 로그인·닉네임·프로필 화면과 허브의 프로필 단추를 더한다.

**Tech Stack:** Swift 6, SwiftUI, AuthenticationServices, supabase-swift 2.55.1(`auth.signInWithIdToken`), PostgreSQL 17(로컬 시험), Swift Testing, XCTest UI.

**Spec:** `docs/superpowers/specs/2026-10-27-p16-accounts-design.md`

## Global Constraints

- 브랜치 `feat/p16-accounts`(main a345e0b 위). 새 파일을 더하면 `xcodegen generate`. 테스트: 시뮬레이터 `64A5E02A-510C-4E97-AFF0-5BB8AFA368EB`, `-derivedDataPath /private/tmp/p16-build`, `-collect-test-diagnostics never`.
- 마이그레이션은 `supabase/migrations/20261030_accounts.sql` 하나에 쓰고 운영에는 Claude가 승인 뒤 반영한다. 구현자는 `supabase` 명령을 실행하지 않는다.
- 닉네임은 2–10자, `^[가-힣A-Za-z0-9]{2,10}$`, 금칙어 거부, 하루 한 번 변경(처음 정하기는 세지 않는다). 번호는 같은 닉네임 안에서 겹치지 않는 1–9999, 화면에는 네 자리(`#0042`). 번호는 바뀌지 않는다.
- 표시 이름은 `닉네임#번호`, 탈퇴 좌석 이름은 `탈퇴한 사용자`(P16b).
- 계정이 연 방에는 계정만, 익명이 연 방에는 익명만 들어온다. 계정이 방을 만들거나 들어오려면 닉네임이 있어야 한다. 서버가 좌석 이름을 계정의 표시 이름으로 덮어쓴다.
- 서버는 익명 로그인을 계속 받는다. 새 앱은 익명 세션을 새로 만들지 않고, 있던 익명 세션은 옮기기에 쓴다. 로그인하지 않으면 컴퓨터·같은 기기 대전은 지금처럼 하고 온라인 메뉴는 로그인을 요구한다.
- 문구: 로그인 제목 "로그인", 설명 "온라인 대전과 프로필은 로그인해야 쓸 수 있다", 닉네임 제목 "닉네임 정하기", 안내 "다른 사람에게 닉네임#번호로 보인다", 옮기기 완료 "이 기기의 기록을 계정으로 옮겼다".
- 오류 문구(`ServiceError`): accountRequired "로그인해야 온라인 대전을 할 수 있다", nicknameRequired "닉네임을 먼저 정해 주세요", invalidNickname "닉네임은 한글·영문·숫자 2–10자다", bannedNickname "쓸 수 없는 닉네임이다", nicknameCooldown "닉네임은 하루에 한 번 바꿀 수 있다", nicknameTaken "이 닉네임은 지금 번호로 쓸 수 없다", nicknameFull "이 닉네임은 더 만들 수 없다".
- 커밋 메시지는 `feat(p16): …` 한국어, 본문 ~다 문체, 마지막 줄 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

- 옮기기 표를 가로챈 다른 계정, 이미 쓴 표, 만료된 표, 계정 세션이 발급한 표는 모두 거부되어야 한다 → 작업 2 시험.
- 계정 A의 기기에서 옮기기를 두 번(두 기기) 하면 두 익명 uid의 판이 모두 A로 오고, 진행 중 시간 경기가 둘이 되어도 둘 다 이어 둘 수 있으며 새 방은 막힌다 → 작업 2 시험.
- 옮긴 끝난 판의 `updated_at`이 바뀌어 최근 결과 순서가 흐트러지면 안 된다 → 작업 2 시험.
- 계정에 이어진 `gamePlayerID`를 익명 세션(예전 앱)이나 다른 계정이 다시 이으려 하면 거부되고, 예전 앱은 `player` 없이 방을 만든다 → 작업 2 시험.
- 로그아웃 뒤 다시 Apple로 로그인하면(이 기기에 익명 세션이 없음) 옮기기 없이 같은 계정으로 돌아온다 → 작업 3 시험.

---

### Task 1: 로컬 SQL 시험대와 계정 표

**Files:**
- Create: `Tools/SQLTests/stub.sql`, `Tools/SQLTests/harness.py`, `Tools/SQLTests/run.sh`, `Tools/SQLTests/test_accounts.py`, `supabase/migrations/20261030_accounts.sql`
- 출발점: `.superpowers/p16/sql-harness-seed/`(P15 검토에 쓴 대역 `00_stub.sql`·`01_seed.sql`·`h.py`·`build.sh`)

**Interfaces:**
- Produces: `public.accounts(uid uuid pk → auth.users on delete cascade, nickname text, tag smallint check 1..9999, avatar_style smallint not null check 0..7 default 무작위, nickname_changed_at timestamptz, created_at timestamptz default now(), unique(nickname, tag))`; `public.banned_words(word text pk)`; `public.account_display_name(p_uid uuid) returns text`(닉네임 없으면 null); `public.is_account(p_uid uuid) returns boolean`(`auth.users.is_anonymous`가 거짓); RPC `ensure_account() returns public.accounts`, `set_nickname(p_nickname text) returns public.accounts`. 오류 메시지 문자열: `'account required'`, `'invalid nickname'`, `'banned nickname'`, `'nickname cooldown'`, `'nickname taken'`, `'nickname full'`.
- 시험대: `harness.py`의 `fresh(name)`, `sql(q)`, `as_user(uid, q, anonymous: bool)`(운영과 같게 `request.jwt.claims`에 `sub`·`role`·`is_anonymous`를 넣고 `set role authenticated`), `err(...)`.

- [ ] **Step 1: 대역을 운영 모양에 맞춘다.** `stub.sql`의 `auth.uid()`·`auth.jwt()`는 `request.jwt.claims`를 읽고, `auth.users`에 `is_anonymous boolean not null default false`를 둔다. `public.matches`는 2026-10-27 운영 정의(설계 문서의 계정 삭제 절)를 따른다: `host_uid … on delete cascade`, `guest_uid … on delete set null`, 이름 1–20자 검사, 정책 `matches_insert_host`·`matches_select_members`·`matches_select_linked_player`·`matches_update_members`·`members delete`. 고유 색인 `matches_one_waiting_per_host`도 둔다.
- [ ] **Step 2: `run.sh`를 쓴다.** 임시 데이터 폴더에 PostgreSQL 17(`/opt/homebrew/opt/postgresql@17/bin`)을 소켓으로만 띄우고, 역할 `anon`·`authenticated`·`service_role`을 만든 뒤 대역 → `supabase/migrations/*.sql`을 이름순(확장 만들기 줄은 대역이 대신한다) → 예전 행 씨앗 순으로 올려 템플릿 DB를 만들고, `Tools/SQLTests/test_*.py`를 차례로 돌린 다음 서버를 내리고 폴더를 지운다. 통과하면 마지막 줄에 `SQL TESTS PASS`.
- [ ] **Step 3: 실패하는 시험을 쓴다.** `test_accounts.py`:
  - 익명 세션의 `ensure_account()`는 `account required`, 계정 세션은 행을 만들고 두 번 불러도 하나다.
  - `set_nickname('가')`·`('가나다라마바사아자차카')`·`('a b')`는 `invalid nickname`, 금칙어를 품은 닉네임은 `banned nickname`.
  - 처음 `set_nickname('주사위')`는 번호를 1–9999로 주고 `account_display_name`은 `주사위#0042` 꼴이다.
  - 같은 날 두 번째 변경은 `nickname cooldown`, `nickname_changed_at`을 하루 전으로 돌리면 바뀌고 번호는 그대로다.
  - 새 닉네임에 같은 번호가 이미 있으면 `nickname taken`. 한 닉네임의 번호 9999개가 다 찼으면 `nickname full`(번호 열의 범위를 시험에서 좁혀 흉내 내도 된다).
  - 클라이언트가 `accounts`를 직접 insert·update하면 거부된다(쓰기 정책 없음). 모든 계정 세션은 남의 `accounts` 행을 읽을 수 있다.
- [ ] **Step 4: 실패를 확인한다.** Run: `Tools/SQLTests/run.sh` — Expected: 함수가 없어 실패.
- [ ] **Step 5: 마이그레이션에 표·함수를 만든다.** RPC는 `security definer`·`set search_path = ''`, `public`·`anon`에서 실행 권한을 거두고 `authenticated`에만 준다. 금칙어 씨앗은 대소문자 무시 부분 일치로 쓰며 적어도 `씨발 시발 병신 좆 개새 새끼 존나 지랄 섹스 보지 자지 fuck shit bitch sex admin 관리자 운영자 탈퇴한`을 넣는다. 번호는 그 닉네임에서 비어 있는 값 가운데 무작위로 고른다.
- [ ] **Step 6: 통과를 확인한다.** Run: `Tools/SQLTests/run.sh` — Expected: `SQL TESTS PASS`.
- [ ] **Step 7: 커밋** — `feat(p16): 계정 표와 닉네임·번호 규칙을 만들고 로컬 SQL 시험대를 둔다`

### Task 2: 방 규칙, 계정 전적, 기록 옮기기, Game Center 연결

**Files:**
- Modify: `supabase/migrations/20261030_accounts.sql`
- Create: `Tools/SQLTests/test_rooms.py`, `Tools/SQLTests/test_transfer.py`

**Interfaces:**
- Consumes: 작업 1의 `accounts`, `account_display_name`, `is_account`.
- Produces: 새 `join_match`(인자는 20261029와 같다); 삽입 트리거 `matches_account_seat`; 보기 `public.account_records(uid uuid, game text, wins bigint, losses bigint, draws bigint)`(`security_invoker`); 표 `public.account_transfers(token uuid pk, anon_uid uuid, expires_at timestamptz, used_at timestamptz)`; RPC `begin_account_transfer() returns uuid`, `complete_account_transfer(p_token uuid) returns jsonb`(`{"matches":n,"profiles":n,"designs":n,"tokens":n}`); 새 `link_profile(p_player text, p_name text)`. 오류 문자열: `'nickname required'`, `'transfer invalid'`, `'player is linked to another account'`. 세션 설정 `yacht.transfer = 'on'`.

- [ ] **Step 1: 실패하는 방 시험을 쓴다.** `test_rooms.py`:
  - 계정 방장이 방을 만들면 `host_name`이 앱이 보낸 값과 상관없이 `account_display_name`이 되고, 닉네임이 없으면 `nickname required`.
  - 계정 방에 익명이 들어오면 `room not found`, 익명 방에 계정이 들어와도 `room not found`, 익명끼리는 지금처럼 들어온다(P15 운영 E2E가 쓰는 길).
  - 계정 게스트의 `guest_name`도 표시 이름이 된다.
  - `account_records`: 좌석 uid가 나인 판과, 좌석의 `gamePlayerID`가 `profiles`로 나에게 이어진 판을 한 번씩만 세며, 끝난 판만 센다.
- [ ] **Step 2: 실패하는 옮기기 시험을 쓴다.** `test_transfer.py`:
  - 익명 A가 끝난 판·진행 중 시간 판·대기 방·`profiles`·`cuppong_designs`·`device_tokens`를 가진 뒤, `begin_account_transfer()` 표를 계정 X가 `complete_account_transfer`로 내면 모두 X의 uid로 옮겨지고 결과 숫자가 맞다. 상대 좌석과 `host_player`·`guest_player`·`updated_at`은 그대로다.
  - 계정 세션이 `begin_account_transfer()`를 부르면 `transfer invalid`. 이미 쓴 표, 10분이 지난 표, 존재하지 않는 표, 표를 낸 익명 자신의 세션은 모두 `transfer invalid`.
  - X가 이미 진행 중 시간 판을 가진 상태에서 A의 진행 중 시간 판도 옮겨지면 둘 다 X의 판이 되고, X는 두 판 모두에 수를 둘 수 있으며 새 방 만들기는 `match in progress`다.
  - X에게 이미 `cuppong_designs`가 있으면 X의 것을 남기고 A의 것은 지운다(앱이 다음에 로컬 디자인을 다시 올린다).
  - `link_profile`: 계정 X에 이어진 `gamePlayerID`를 익명 세션이나 다른 계정 Y가 이으면 `player is linked to another account`. 익명에 이어진 식별자를 계정이 이어도 같은 오류(옮기기만 옮긴다). 아무에게도 이어지지 않은 식별자는 계정이 이을 수 있고, 익명끼리의 다시 잇기는 지금처럼 된다.
- [ ] **Step 3: 실패를 확인한다.** Run: `Tools/SQLTests/run.sh` — Expected: 새 시험이 실패한다.
- [ ] **Step 4: 마이그레이션을 고친다.** `join_match`는 20261029 본문을 그대로 두고 잠근 방의 방장과 들어오는 사람의 계정 여부가 다르면 `room not found`, 계정이면 닉네임 확인과 `guest_name` 덮어쓰기를 더한다. `matches_account_seat`(before insert)는 계정 방장의 닉네임을 확인하고 `host_name`을 덮어쓴다. `matches_guard_seats`와 `matches_guard_active`는 `current_setting('yacht.transfer', true) = 'on'`이면 아무것도 바꾸지 않고(`updated_at`도) 통과시킨다. `complete_account_transfer`는 표 행을 잠그고 검사한 뒤 그 설정을 켜고 옮기며, 끝나면 끄고 `used_at`을 적는다. `account_records`는 각 좌석의 주인을 `coalesce(profiles.uid(좌석 player), 좌석 uid)`로 정해 묶는다.
- [ ] **Step 5: 통과를 확인한다.** Run: `Tools/SQLTests/run.sh` — Expected: `SQL TESTS PASS`. P15의 기존 확인(동시 입장·교착 없음)을 `test_rooms.py`에 옮겨 함께 통과시킨다.
- [ ] **Step 6: 커밋** — `feat(p16): 방을 계정끼리·익명끼리 가르고 익명 기록을 계정으로 옮긴다`

### Task 3: 앱의 세션과 Apple 로그인

**Files:**
- Create: `App/Online/AppleSignIn.swift`, `App/Online/Account.swift`
- Modify: `App/Online/SupabaseService.swift`, `App/AppContainer.swift`, `App/Online/PushRegistration.swift`, `App/Online/RecordsStore.swift`, `App/YachtDice.entitlements`, `project.yml`(필요하면)
- Test: `Tests/YachtDiceTests/AccountTests.swift`, `Tests/YachtDiceTests/AppleSignInTests.swift`

**Interfaces:**
- Consumes: 작업 1·2의 RPC 이름과 오류 문자열.
- Produces:
  - `struct Account: Codable, Equatable, Sendable { let uid: UUID; let nickname: String?; let tag: Int?; let avatarStyle: Int; var displayName: String? }`(`displayName`은 `"\(nickname)#\(String(format: "%04d", tag))"`).
  - `SupabaseService`: `func restoreSession() async`(세션이 없으면 `authState = .signedOut`, 익명 세션은 만들지 않는다), `var isAccount: Bool`, `private(set) var account: Account?`, `func signInWithApple(idToken: String, rawNonce: String) async throws -> TransferSummary?`, `func setNickname(_ nickname: String) async throws`, `func signOut() async`. `AuthState`에 `.signedOut`을 더한다. 기존 `signIn()`(익명)은 E2E 시험용으로 남긴다.
  - `struct TransferSummary: Decodable, Equatable { let matches: Int; let profiles: Int; let designs: Int; let tokens: Int; var isEmpty: Bool }`.
  - `enum AppleNonce { static func make() -> (raw: String, hashed: String) }`(raw는 32바이트 무작위 16진, hashed는 SHA-256 16진).
  - `ServiceError`에 Global Constraints의 일곱 경우와 서버 문자열 대응을 더한다.

- [ ] **Step 1: 실패하는 단위 시험을 쓴다.**
  - `AppleNonce.make()`의 hashed가 raw의 SHA-256 16진이고 두 번 만들면 다르다.
  - `Account.displayName`: `nickname "주사위", tag 42` → `"주사위#0042"`, 닉네임이 없으면 nil.
  - 서버 오류 문자열 일곱 개가 `ServiceError`로 바뀌고 `errorDescription`이 Global Constraints 문구와 같다.
  - `RecordsStore`: 계정이면 `account_records`를 uid로 읽고, 익명 세션이면 지금 `records` 키를 쓰며, 로그아웃이면 빈 전적이다(가짜 읽기 함수를 주입해 시험한다).
  - Review Focus 5: 익명 세션이 없는 상태에서 `signInWithApple`은 `begin_account_transfer`를 부르지 않고 nil을 돌려준다(전송 호출을 기록하는 가짜 클라이언트 또는 URLProtocol로 시험한다 — `SupabaseClockTransportTests`의 `ClockHTTP` 방식).
- [ ] **Step 2: 실패를 확인한다.** Run: `xcodebuild … -only-testing:YachtDiceTests/AccountTests -only-testing:YachtDiceTests/AppleSignInTests test`
- [ ] **Step 3: 구현한다.** `signInWithApple`은 지금 세션이 익명이면 먼저 `begin_account_transfer` 표를 받고, `auth.signInWithIdToken(credentials: .init(provider: .apple, idToken:, nonce: rawNonce))`로 바꾼 뒤 `ensure_account`, 표가 있으면 `complete_account_transfer`, 그다음 `reloadMatches`와 계정 읽기를 한다. `AppContainer.bootstrap`은 `signIn()` 대신 `restoreSession()`을 부르고, Game Center 잇기는 계정일 때만 한다. `PushRegistration`은 uid가 바뀌면 토큰을 다시 올린다. 엔타이틀먼트에 `com.apple.developer.applesignin = [Default]`를 더한다. 방 만들기·들어가기는 계정이 아니면 `accountRequired`를 던진다.
- [ ] **Step 4: 통과를 확인한다.** Run: 앱 단위 시험 전체 — Expected: 모두 통과(E2E는 건너뜀).
- [ ] **Step 5: 커밋** — `feat(p16): 앱이 세션을 복원하고 Apple로 로그인하며 익명 기록을 옮긴다`

### Task 4: 로그인·닉네임·프로필 화면

**Files:**
- Create: `App/Views/Account/LoginSheet.swift`, `App/Views/Account/NicknameSheet.swift`, `App/Views/Account/ProfileScreen.swift`, `App/Views/Account/ProfileButton.swift`, `App/Online/AccountFixture.swift`
- Modify: `App/Views/HubScreen.swift`, `App/Views/OnlineMenu.swift`, `App/AppContainer.swift`
- Test: `Tests/YachtDiceUITests/AccountUITests.swift`

**Interfaces:**
- Consumes: 작업 3의 `SupabaseService` 표면과 `Account`.
- Produces: 실행 인자 `-fakeAccount <닉네임#번호>`(계정 로그인 상태를 네트워크 없이 흉내), `-fakeSignedOut`, `-fakeTransfer`(로그인 직후 옮기기 완료 안내를 띄운다). 식별자 `hub.profile`, `login.apple`, `nickname.field`, `nickname.save`, `profile.name`, `profile.rename`, `profile.signOut`, `online.account`.

- [ ] **Step 1: 실패하는 UI 시험을 쓴다.** `AccountUITests`:
  - `-fakeSignedOut`: 허브의 `hub.profile` 이름이 "로그인"이고, 요트 온라인 메뉴에 들어가면 로그인 시트(`login.apple`)가 뜨며, 닫으면 메뉴로 돌아간다. 컴퓨터 대전은 로그인 없이 시작된다.
  - `-fakeAccount 주사위#0042`: `hub.profile`이 "주사위#0042"로 읽히고, 온라인 메뉴에 이름 입력 칸 대신 `online.account`가 "주사위#0042"를 보인다. 프로필 화면에서 `profile.rename` → `nickname.field`에 새 이름 → `nickname.save`가 동작하고, `profile.signOut` 뒤 허브가 "로그인"으로 돌아간다.
  - `-fakeTransfer`: 로그인 직후 "이 기기의 기록을 계정으로 옮겼다"가 보인다.
  - 큰 글자(AX5)에서 `닉네임#번호`가 잘릴 때 번호가 남는다.
- [ ] **Step 2: 실패를 확인한다.** Run: `xcodebuild … -only-testing:YachtDiceUITests/AccountUITests test`
- [ ] **Step 3: 화면을 만든다.** 로그인 시트는 `SignInWithAppleButton`(요청에 `AppleNonce`의 hashed, 범위 `.fullName`)과 Global Constraints 문구를 쓰고, 처음 로그인이면 Apple 이름을 미리 채운 닉네임 시트를 이어 띄운다. 프로필 단추는 허브 제목 줄 오른쪽에 두고, 기존 펠트·종이 카드 크롬과 `Theme.felt`를 따른다. 온라인 메뉴는 이름 입력 카드를 계정 카드로 바꾸고, 계정이 아니면 로그인 시트를 띄운다.
- [ ] **Step 4: 통과를 확인한다.** Run: `AccountUITests`와 `MenuUITests`·`OnlineClockUITests` — Expected: 통과. 화면 캡처(로그인 시트, 닉네임 시트, 프로필, 계정 카드, AX5)를 `.superpowers/p16-screens/`에 남긴다.
- [ ] **Step 5: 커밋** — `feat(p16): 로그인·닉네임·프로필 화면과 허브 프로필 단추를 더한다`

### Task 5 (Claude만): Apple 기능 켜기, 운영 반영, 운영 확인

- [ ] **Step 1:** App Store Connect API로 번들 ID에 Sign In with Apple 기능을 켜고(`Tools/Release/asc.swift`), Supabase 운영 인증 설정에서 Apple 제공자를 켜 Client ID에 번들 ID를 넣는다(대시보드 또는 Management API, 사용자 승인 뒤).
- [ ] **Step 2:** 사용자 승인 뒤 `20261030_accounts.sql`을 `begin; … commit;`으로 감싸 운영에 적용하고, 표·함수·정책·트리거를 읽어 확인한다.
- [ ] **Step 3:** 운영에서 `begin; set local request.jwt.claims …; … rollback;`으로 가상의 계정·익명 사용자를 흉내 내 닉네임·방 가르기·옮기기 거부 경로를 확인하고 아무것도 남기지 않는다. 기존 `SupabaseE2ETests`(익명 길)를 다시 돌린다.
- [ ] **Step 4:** 빌드 번호를 올려 TestFlight에 올리고, 실제 기기에서 Apple 로그인 → 닉네임 → 기존 전적이 그대로인지 사용자와 확인한다.
