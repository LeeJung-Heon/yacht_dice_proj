# P16b 사진·신고·차단·관리·계정 삭제 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 프로필 사진과 기본 아바타를 이름 카드에 보이고, 신고·차단·관리자 처리와 앱 안 계정 삭제(Apple 토큰 철회 포함)를 App Store 1.2·5.1.1(v) 요구대로 만든다.

**Architecture:** P16a의 `accounts` 위에 가림 표시·사진·차단·신고·관리자 표를 새 마이그레이션에 두고, 세 사람 신고의 자동 가림과 관리자 푸시는 서버 트리거와 `notify-turn` 확장이 맡는다. 계정 삭제는 새 Edge Function `delete-account`가 Apple 토큰을 철회한 뒤 서버 함수로 좌석을 대리 계정으로 바꾸고 인증 사용자를 지운다. 앱은 프로필 캐시·아바타·신고/차단 메뉴·관리 화면·삭제 흐름을 더한다.

**Tech Stack:** Swift 6, SwiftUI, PhotosUI, AuthenticationServices, Supabase(PostgREST·Edge Functions·pg_net), Deno 2, PostgreSQL 17(로컬 시험).

**Spec:** `docs/superpowers/specs/2026-10-27-p16-accounts-design.md` · 앞선 계획: `docs/superpowers/plans/2026-10-27-p16a-accounts-core.md`(P16a가 끝난 뒤 같은 브랜치에서 한다)

## Global Constraints

- P16a의 Global Constraints를 그대로 따른다. 마이그레이션은 `supabase/migrations/20261031_profile_safety.sql`, Edge Function은 `supabase/functions/delete-account/`. 구현자는 `supabase` 명령을 실행하지 않는다.
- 사진: 가운데를 정사각형으로 자른 256×256 JPEG(품질 0.8), base64 64KB 이하, 로그인한 사람만 읽는다. 기본 아바타는 `avatar_style` 0–7의 여덟 가지다.
- 신고 종류는 `photo`·`nickname`·`cuppong`·`other`. 서로 다른 세 사람의 해결되지 않은 같은 종류 신고가 모이면 모두에게 가리고(사진·컵퐁 사진 → 기본 아바타·사진 없음, 닉네임 → `플레이어#번호`) 그 계정을 `moderation_hold`로 두어 새 사진·닉네임 변경을 막는다. `other`는 자동으로 가리지 않는다.
- 차단은 양쪽 방향 모두 방 입장을 막고(`room not found`), 차단한 사람에게 상대의 사진과 컵퐁 사진을 서버가 내주지 않는다.
- 관리자 푸시 제목은 "신고가 들어왔어요"(본문 없음). 관리 동작은 `restore`(가림 해제), `remove_photo`, `reset_nickname`(닉네임을 비워 다시 정하게 한다), `suspend`, `unsuspend`. 정지된 계정은 방을 만들거나 들어갈 수 없다(`account suspended`, 문구 "온라인 대전이 정지된 계정이다").
- 계정 삭제 확인 문구: "계정을 지우면 프로필과 사진이 사라지고 되돌릴 수 없다. 끝난 경기는 상대의 기록에 남는다." 마지막 확인은 Apple 재로그인이다.
- 삭제 때 진행 중 시간 경기는 지우는 사람의 패로 끝내되 `end_reason`은 기존 값 `away`를 쓴다(P15 빌드 16은 `MatchClock.Reason`을 엄격히 읽어 새 값이 오면 목록이 깨지므로). 남는 사람의 결과 문구는 기존 "상대가 돌아오지 않아 이겼다"다.
- 탈퇴 좌석: uid는 대리 계정의 uid, 이름 `탈퇴한 사용자`, `host_player`/`guest_player`는 비운다.

## Review Focus

- 신고자가 같은 사람을 여러 번 신고해도 한 번으로 세고, 자기 자신은 신고할 수 없다 → 작업 1 시험.
- 가려진 계정이 새 사진을 올리거나 닉네임을 바꾸려 하면 `moderation hold`로 거부된다 → 작업 1 시험.
- Apple 토큰 교환이나 철회가 실패하면 아무것도 지우지 않는다 → 작업 2 시험.
- 지운 사람이 방장이던 끝난 판이 상대 전적(`account_records`·`records`)에 그대로 남고, `updated_at`이 바뀌지 않는다 → 작업 1 시험.
- 차단을 푼 뒤에는 사진·입장이 다시 된다 → 작업 1 시험.

---

### Task 1: 서버 — 사진·차단·신고·관리·삭제 준비

**Files:**
- Create: `supabase/migrations/20261031_profile_safety.sql`, `Tools/SQLTests/test_safety.py`

**Interfaces:**
- Consumes: P16a의 `accounts`, `account_display_name`, `join_match`, `matches_account_seat`, `yacht.transfer` 우회, `account_records`.
- Produces: `accounts`에 `photo_hidden`·`nickname_hidden`·`cuppong_hidden`·`moderation_hold`·`suspended`(모두 boolean not null default false); 표 `account_photos(uid pk → accounts on delete cascade, image text, updated_at)`, `blocks(blocker, blocked, created_at, pk)`, `reports(id bigint identity pk, reporter, target, kind, note, created_at, resolved_at, unique(reporter, target, kind))`, `app_admins(uid pk)`, `app_config(key text pk, value text)`; RPC `set_photo(p_image text)`(null이면 지운다), `report_account(p_target uuid, p_kind text, p_note text)`, `am_i_admin() returns boolean`, `admin_reports() returns jsonb`, `admin_resolve(p_target uuid, p_action text)`; 서비스 역할 전용 `prepare_account_deletion(p_uid uuid, p_ghost uuid)`; 트리거 `reports_hide`·`reports_admin_webhook`. 오류 문자열: `'moderation hold'`, `'account suspended'`, `'not admin'`, `'invalid photo'`, `'invalid report'`. `account_display_name`은 `nickname_hidden`이면 `플레이어#번호`.

- [ ] **Step 1: 실패하는 시험을 쓴다.** `test_safety.py`:
  - 사진: 계정은 `set_photo`로 올리고 다른 계정이 읽으며, 익명·로그아웃(anon 역할)은 읽지 못한다. 64KB를 넘거나 JPEG가 아니면 `invalid photo`.
  - 신고: 세 사람이 `photo`를 신고하면 `photo_hidden`·`moderation_hold`가 켜지고 다른 계정이 그 사진을 읽지 못한다. 같은 사람의 두 번째 신고는 세지 않고, 자기 신고는 `invalid report`. `nickname` 셋이면 `account_display_name`이 `플레이어#0042`. `other`는 가리지 않는다. hold 중 `set_photo`·`set_nickname`은 `moderation hold`.
  - 신고가 들어가면 `net.http_post`가 `notify-turn`으로 `table: "reports"` 본문을 보낸다(대역의 `net.calls`로 확인).
  - 차단: A가 B를 차단하면 A는 B의 사진·컵퐁 디자인을 읽지 못하고, B는 A의 방에, A는 B의 방에 들어가지 못한다(`room not found`). 풀면 다시 된다.
  - 관리: `app_admins`에 없는 계정의 `admin_reports`·`admin_resolve`는 `not admin`. 관리자의 `restore`는 가림과 hold를 풀고 신고를 해결로 적으며, `remove_photo`는 사진을 지우고, `reset_nickname`은 닉네임을 비워 다음 방 만들기가 `nickname required`가 되게 하고, `suspend` 뒤 방 만들기·들어가기는 `account suspended`.
  - 삭제 준비: X가 방장인 끝난 판, X가 게스트인 끝난 판, X의 진행 중 시간 판, X의 대기 방이 있을 때 `prepare_account_deletion(X, 유령)` 뒤 끝난 판의 X 좌석은 유령 uid·`탈퇴한 사용자`·player 없음이고 `updated_at`은 그대로이며 상대의 `account_records` 숫자도 그대로다. 진행 중 판은 상대 승·`end_reason = 'away'`로 끝나고, 대기 방은 없어지며, X의 `profiles`·`cuppong_designs`·`device_tokens`·`blocks`·`account_photos`도 없다. 이어서 `auth.users`에서 X를 지워도 판은 남는다. `authenticated` 역할은 이 함수를 부를 수 없다.
- [ ] **Step 2: 실패를 확인한다.** Run: `Tools/SQLTests/run.sh`
- [ ] **Step 3: 마이그레이션을 쓴다.** 읽기 정책에 가림 표시와 차단을 넣고(`account_photos`, `cuppong_designs`), `join_match`와 `matches_account_seat`에 정지·차단 확인을 더한다. 관리자 웹훅은 `matches_turn_webhook`과 같은 `vault` 비밀·주소·형식을 쓴다. `prepare_account_deletion`은 `yacht.transfer`를 켜 좌석 가드를 지나고, `end_reason`의 허용 값은 늘리지 않는다.
- [ ] **Step 4: 통과를 확인한다.** Run: `Tools/SQLTests/run.sh` — Expected: `SQL TESTS PASS`.
- [ ] **Step 5: 커밋** — `feat(p16): 사진·차단·신고·관리자 처리와 계정 삭제 준비를 서버에 둔다`

### Task 2: Edge Function — 계정 삭제와 관리자 푸시

**Files:**
- Create: `supabase/functions/delete-account/index.ts`, `supabase/functions/delete-account/apple.ts`, `supabase/functions/delete-account/delete_test.ts`
- Modify: `supabase/functions/notify-turn/index.ts`, `supabase/functions/notify-turn/notification.ts`, `supabase/functions/notify-turn/notify_test.ts`

**Interfaces:**
- Consumes: 작업 1의 `prepare_account_deletion`, `app_admins`, `app_config`.
- Produces: `POST /functions/v1/delete-account` — 헤더 `Authorization: Bearer <사용자 JWT>`, 본문 `{"authorizationCode": "<Apple 코드>"}`, 성공 `{"deleted": true}`, 익명·토큰 없음 401, Apple 실패 502(아무것도 지우지 않음). 시크릿: `APPLE_TEAM_ID`, `APPLE_CLIENT_ID`(번들 ID), `APPLE_SIWA_KEY_ID`, `APPLE_SIWA_PRIVATE_KEY`, 기존 `SUPABASE_URL`·`SUPABASE_SERVICE_ROLE_KEY`. `apple.ts`: `clientSecret(teamId, clientId, keyId, privateKey, now): Promise<string>`(ES256 JWT, `aud https://appleid.apple.com`, 만료 5분), `exchangeCode(...)`, `revoke(...)`. 대리 계정은 `app_config.deleted_user_uid`가 없으면 관리 API로 한 번 만들어 적는다.

- [ ] **Step 1: 실패하는 Deno 시험을 쓴다.** `delete_test.ts`(fetch와 관리 클라이언트를 주입한다): client secret의 머리·내용 값, 순서가 교환 → 철회 → `prepare_account_deletion` → 사용자 삭제인 것, 교환이나 철회가 실패하면 삭제 호출이 없는 것, 익명 사용자는 401. `notify_test.ts`: `table: "reports"` 웹훅은 관리자들의 토큰으로 제목 "신고가 들어왔어요"만 보내고 `admin: true`를 싣는다. 기존 차례 알림 시험은 그대로 통과한다.
- [ ] **Step 2: 실패를 확인한다.** Run: `deno test supabase/functions/delete-account supabase/functions/notify-turn`
- [ ] **Step 3: 구현한다.** APNs 보내기는 `notify-turn/apns.ts`를 그대로 쓴다.
- [ ] **Step 4: 통과를 확인한다.** 같은 명령 — Expected: 모두 통과.
- [ ] **Step 5: 커밋** — `feat(p16): 계정 삭제 함수와 신고 관리자 푸시를 만든다`

### Task 3: 앱 — 프로필 캐시, 아바타, 사진 올리기

**Files:**
- Create: `App/Online/ProfileStore.swift`, `App/Views/Account/AvatarView.swift`, `App/Views/Account/PhotoCropper.swift`
- Modify: `App/Views/Account/ProfileScreen.swift`, 이름 카드 다섯 곳(`App/Views/PlayerStrip.swift`, `App/Games/CupPong/CupPongScreen.swift`, `App/Games/Alkkagi/AlkkagiScreen.swift`, `App/Games/Omok/OmokScreen.swift`, `App/Games/Archery/ArcheryScreen.swift`의 명패), `App/Online/AccountFixture.swift`
- Test: `Tests/YachtDiceTests/ProfileStoreTests.swift`, `Tests/YachtDiceTests/PhotoCropperTests.swift`, `Tests/YachtDiceUITests/AccountUITests.swift`

**Interfaces:**
- Consumes: P16a `Account`, `SupabaseService`; 작업 1의 `account_photos`, `set_photo`, `blocks`, `reports`.
- Produces: `@MainActor @Observable final class ProfileStore { func profile(for uid: UUID) -> PublicProfile?; func load(_ uids: [UUID]) async; func setPhoto(_ image: UIImage?) async throws; private(set) var blocked: Set<UUID>; private(set) var reported: Set<ReportKey> }`, `struct PublicProfile: Equatable { let uid: UUID; let displayName: String; let avatarStyle: Int; let photo: UIImage? }`, `struct AvatarView: View { init(style: Int, photo: UIImage?, size: CGFloat) }`, `enum PhotoCropper { static func square256JPEG(_ image: UIImage) -> Data? }`. 고정 화면 인자 `-fakeAccountPhoto`(사진 있는 상대), `-fakeOpponentHidden`.

- [ ] **Step 1: 실패하는 시험을 쓴다.** `PhotoCropperTests`: 가로·세로 사진 모두 256×256이고 64KB 이하. `ProfileStoreTests`: 내가 신고한 상대의 사진과 차단한 상대의 사진은 nil, 같은 uid를 두 번 읽지 않는다. `AccountUITests`: 온라인 판(`-fakeOnlineClock omok` + `-fakeAccountPhoto`)에서 두 명패에 아바타가 보이고 차례 고리·접속 점과 겹치지 않는다(사각형이 겹치지 않음을 프레임으로 확인), AX5에서도 같다.
- [ ] **Step 2: 실패를 확인한다.** Run: 위 시험들.
- [ ] **Step 3: 구현한다.** 기본 아바타 여덟 가지는 `Theme.felt`의 네 색과 두 무늬(주사위 눈·별)로 만들고, 프로필 화면에 `PhotosPicker`로 사진 바꾸기·지우기를 둔다. hold 중이면 사진 단추를 잠그고 "확인 중이라 지금은 바꿀 수 없다"를 보인다.
- [ ] **Step 4: 통과를 확인한다.** 위 시험과 다섯 게임 UI 시험 — Expected: 통과. 다섯 게임의 아바타 명패 캡처(기본·AX5)를 `.superpowers/p16-screens/`에 남긴다.
- [ ] **Step 5: 커밋** — `feat(p16): 명패에 아바타를 보이고 프로필 사진을 올린다`

### Task 4: 앱 — 신고·차단, 관리 화면, 계정 삭제

**Files:**
- Create: `App/Views/Account/ReportMenu.swift`, `App/Views/Account/AdminScreen.swift`, `App/Views/Account/DeleteAccountFlow.swift`
- Modify: `App/Views/Account/ProfileScreen.swift`, 다섯 명패, 컵퐁 공유 사진을 보이는 곳, `App/Online/PushRegistration.swift`, `App/Online/SupabaseService.swift`
- Test: `Tests/YachtDiceTests/DeleteAccountTests.swift`, `Tests/YachtDiceUITests/AccountUITests.swift`

**Interfaces:**
- Consumes: 작업 1의 RPC, 작업 2의 `delete-account`, 작업 3의 `ProfileStore`.
- Produces: `SupabaseService.report(_ target: UUID, kind: String, note: String?) async throws`, `block(_:)`, `unblock(_:)`, `deleteAccount(authorizationCode: String) async throws`(성공하면 로컬 세션을 지우고 `.signedOut`), `isAdmin: Bool`. 푸시 `admin: true`를 누르면 관리 화면을 연다. 식별자 `nameplate.menu`, `report.photo`, `report.nickname`, `report.other`, `block.confirm`, `profile.blocked`, `profile.delete`, `admin.reports`.

- [ ] **Step 1: 실패하는 시험을 쓴다.** `DeleteAccountTests`(URLProtocol 가짜): `deleteAccount`가 JWT와 코드를 함께 보내고 성공 뒤 `.signedOut`, 502면 세션이 남고 오류를 보인다. `AccountUITests`: 상대 명패를 길게 눌러 신고(사진)를 고르면 그 명패가 기본 아바타가 되고, 차단하면 확인 뒤 사진이 사라지며 프로필의 차단 목록(`profile.blocked`)에서 풀 수 있다. `profile.delete`는 확인 문구를 보인 뒤 Apple 재로그인 단계로 간다(고정 화면 인자로 재로그인을 흉내). 관리자 고정 화면(`-fakeAdmin`)에서 `admin.reports` 목록과 다섯 동작 단추가 보인다.
- [ ] **Step 2: 실패를 확인한다.** Run: 위 시험들.
- [ ] **Step 3: 구현한다.** 재로그인은 `ASAuthorizationAppleIDProvider` 요청으로 받은 `authorizationCode`를 함수에 보낸다. 앱 정보(설정 시트)에 문의 이메일 줄을 두되 주소는 `SupportContact.email` 상수에서 읽는다(값은 작업 5에서 사용자 확인 뒤 넣는다 — 그때까지 줄을 숨긴다).
- [ ] **Step 4: 통과를 확인한다.** 앱 단위·UI 시험 전체, 패키지 시험, `Tools/SQLTests/run.sh`, `deno test supabase/functions` — Expected: 모두 통과.
- [ ] **Step 5: 커밋** — `feat(p16): 신고·차단 메뉴, 관리 화면, 앱 안 계정 삭제를 더한다`

### Task 5 (Claude만): 키·시크릿·배포·운영 확인

- [ ] **Step 1:** 사용자가 Apple Developer → Keys에서 Sign in with Apple 키(.p8)를 만들도록 안내하고, 키 ID와 파일을 받아 `APPLE_*` 시크릿으로 넣는다. 앱 정보에 보일 문의 이메일을 사용자에게 묻는다.
- [ ] **Step 2:** 사용자 승인 뒤 `20261031_profile_safety.sql`을 `begin; … commit;`으로 운영에 적용하고 `delete-account`·`notify-turn`을 배포한다. 사용자의 계정 uid를 `app_admins`에 넣는다.
- [ ] **Step 3:** 운영에서 되돌리는 트랜잭션으로 신고 세 번 가림·차단·관리 동작·삭제 준비를 흉내 내 확인하고, 관리자 기기에 신고 푸시가 오는지 실제로 본다.
- [ ] **Step 4:** TestFlight에 올리고, 버려도 되는 두 번째 Apple ID로 실제 계정 삭제(Apple 철회 포함)와 상대 전적 보존을 확인한다.
