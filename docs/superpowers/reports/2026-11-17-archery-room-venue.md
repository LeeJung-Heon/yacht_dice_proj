# 활쏘기 온라인 방 사로 선택 결과

방을 만들 때 해 질 녘·한낮 숲속·눈 덮인 아침·바닷가 절벽·무작위 중 하나를 고른다. 처음 선택은 메뉴의 `archery.venue`이며 저장값이 없으면 무작위다. 방 카드와 대기실에서 사로 이름을 읽는다. 뱀주사위 방과 같이 생성 후에는 사로를 바꾸지 않는다.

## 서버와 앱

새 마이그레이션은 `supabase/migrations/20261120_archery_room_venue.sql`이다. `rooms.archery_venue`와 `matches.archery_venue`를 추가했다. 두 열 모두 null 또는 활쏘기의 다섯 선택값만 허용한다. 다른 게임은 null이다. 방 목록·상태·초대 JSON에 `archeryVenue`를 보낸다.

`create_room`에 기본값 null인 마지막 인자 `p_archery_venue`를 추가했다. 기존 7인자 함수를 제거하고 8인자 함수에 기존 권한을 명시해 구형 인자 생략 호출이 모호해지지 않게 했다. 나머지 RPC는 최신 정의를 복사해 필요한 부분만 바꾸었다.

2인 판은 사로를 판 행에 저장한다. 수를 둔 뒤 로그가 교체되어도 사로가 사라지지 않는다. 앱에서는 읽기만 하며 서버 보호 트리거가 클라이언트의 변경을 거부한다. 관전·이어하기도 같은 행을 읽는다. 토너먼트는 시작 로그에 사로를 고정하고 준결승·결승의 판 행에 전달한다. 컴퓨터 응답은 `archeryVenue`를 포함한다. 앱은 메뉴 설정 대신 이 값을 사용한다.

`random`과 null은 서버에서 추첨하지 않는다. 앱의 기존 `seed % 4` 규칙을 사용한다. 토너먼트의 고정 사로는 모든 대진에 같고, 무작위는 각 판의 씨앗으로 정한다.

## 호환과 배포 순서

빌드 34는 새 JSON 키를 무시하므로 방 참가와 시작을 유지한다. 다만 같은 방에서 새 앱은 선택 사로를, 옛 앱은 씨앗 사로를 표시할 수 있다. 이번 기능은 물리 규칙 버전을 올리거나 구형 앱 참가를 막지 않는다. 새 앱은 사로 없는 기존 방·판에서도 씨앗 규칙을 유지한다.

운영 Supabase DB에는 변경을 적용하지 않았다. push·merge도 하지 않았다. Claude가 변경과 로컬 검증 결과를 검토한 뒤 기존 마이그레이션 다음에 이 파일을 트랜잭션으로 적용하고, PostgREST 스키마 캐시를 갱신한 후 새 앱을 배포한다. 새 앱의 사로 인자를 받으려면 서버 적용이 먼저 필요하다.

적용 전에는 다음 읽기 SQL로 기존 서명과 열 유무를 확인한다.

```sql
select p.oid::regprocedure, pg_get_function_arguments(p.oid)
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and p.proname = 'create_room';
select table_name, column_name, data_type, is_nullable
from information_schema.columns
where table_schema = 'public' and table_name in ('rooms','matches')
  and column_name = 'archery_venue';
select game, count(*) from public.rooms group by game;
```

적용 후에는 같은 서명 조회에서 기본 인자를 포함한 함수가 하나인지 확인하고 아래 SQL을 확인한다. 실제 적용과 `notify pgrst, 'reload schema'` 실행은 Claude가 담당한다.

```sql
select conrelid::regclass, conname, pg_get_constraintdef(oid)
from pg_constraint
where conname in ('rooms_archery_venue_check','matches_archery_venue_check');
select tgname, pg_get_triggerdef(oid)
from pg_trigger where tgname = 'matches_guard_archery_venue';
select has_function_privilege('authenticated',
  'public.create_room(text,text,integer,smallint,text,jsonb,text,text)', 'EXECUTE') as account_allowed,
  has_function_privilege('anon',
  'public.create_room(text,text,integer,smallint,text,jsonb,text,text)', 'EXECUTE') as anonymous_allowed;
select id, game, archery_venue from public.rooms
where archery_venue is not null;
select id, room_id, tournament_id, bracket_game, archery_venue
from public.matches where game = 'archery'
order by created_at desc limit 20;
select id, room_id, log->>'archeryVenue' as archery_venue
from public.tournaments where game = 'archery'
order by created_at desc limit 10;
```

## 검증

`xcodegen generate`를 처음 실행했다. Xcode는 `/Applications/Xcode-27.1.app/Contents/Developer`, derivedData는 `~/Library/Developer/Xcode/DerivedData/codex-archery-room-venue`를 사용했다. 긴 시험은 `caffeinate -dimsu`로 실행했다. 사용자 브라우저와 지정 외 시뮬레이터를 사용하지 않았고 시스템 설정을 변경하지 않았다.

임시 로컬 PostgreSQL 17의 Unix 소켓에서 마이그레이션을 모두 적용해 실행했다. 새 사로 시험은 RPC 부재로 먼저 실패했으며 구현 후 통과했다. `test_archery_venue.py`, `test_rooms.py`, `test_tournament.py`, `test_snakes_rooms.py`, `test_funds_rules.py`를 검증했다. 기존 토너먼트 시험에서 발견한 불필요한 null 메타데이터 추가를 수정한 뒤 새 사로·토너먼트 묶음을 재실행해 통과했다. 최종적으로 사로 3개·방 6개·토너먼트 61개·뱀주사위 방 9개·보유금 규칙 28개, 총 107개가 통과했다.

앱은 서버 사로를 무시하는 실패를 재현한 후 고쳤다. iPhone 17의 사로·방 저장소 단위 35개와 추가 UI 2개가 통과했다. 추가 UI는 메뉴 저장값과 다른 방 사로를 골라 실제 `archery.field`가 방 선택을 쓰는지, 온라인 양쪽·관전에서 서버의 눈 사로를 표시하는지 확인한다.

두 기기에서 다음 14개 단위 묶음(135개)과 4개 UI 묶음(80개)을 실행했다.

- 단위 묶음은 `ArcheryAimSessionTests`, `ArcheryBlenderTests`, `ArcheryDrawingTests`, `ArcheryLoadingTests`, `ArcherySceneTests`, `ArcheryVenueTests`, `OnlineMatchArcheryTests`, `RoomStoreTests`, `RoomNoticeTests`, `TournamentDecodingTests`, `TournamentServiceTests`, `TournamentSessionTests`, `TournamentCompletionTests`, `SnakesOnlineMatchTests`다.
- UI 묶음은 `ArcheryUITests`, `ArcheryLoadingUITests`, `LobbyUITests`, `SnakesOnlineUITests`다.
- iPhone 17(`67F240F0-E547-4C7F-82DB-2031E90F9D12`)은 첫 묶음 실행에서 단위 135/135개, UI 79/80개가 통과했다.
- iPhone 17e(`6617A6F9-ED4C-477E-9509-340FA5ABE71E`)는 첫 묶음 실행에서 단위 135/135개, UI 77/80개가 통과했다.

두 기기의 동일한 토너먼트 실패는 기존 시험이 선공을 결정하기 전에 `archery.field`를 요구한 데서 발생했다. 기반 커밋 `591b10a`의 `ArcheryScreen`도 `!needsOpening`과 씨앗을 확인한 뒤 들판을 만든다. 이 시험의 목적은 판돈 확인 후 대진 판으로 진입하는 것이므로, 진입 직후 실제로 열리는 `opening.hand.rock`을 확인하도록 바로잡았다. 검사나 대기 제한을 끄지 않았다.

17e의 뱀주사위 두 실패는 `No matches found for Descendants matching type Alert`라는 XCTest 스냅샷 조회 오류였다. 같은 시험은 17에서 통과했다. 앱 코드를 변경하지 않고 다시 실행한 뱀주사위 UI 4개가 모두 통과해 스냅샷 오류는 재현되지 않았다.

재검증 결과는 17에서 토너먼트 시작·실제 방장/손님/관전 사로 UI 2/2개, 17e에서 같은 2개와 뱀주사위 UI 4개를 합친 6/6개 통과다. 최종적으로 선택한 단위 135개와 UI 80개의 모든 항목에 대해 두 기기에서 통과를 확인했다. 전체 묶음을 수정 후 통째로 반복한 결과가 아니라, 최초 묶음과 실패·보강 항목 재실행을 합한 결과다. 제품 코드에 남은 실패는 없다.

결과 번들은 로컬 `/tmp/archery-17.xcresult`, `/tmp/archery-17e.xcresult`, `/tmp/archery-recheck17.xcresult`, `/tmp/archery-recheck17e.xcresult`에 남겼다. 최초 핵심 경로 확인은 `/tmp/archery-first.xcresult`다.

전체 앱 시험은 지시대로 수행하지 않았으며 Claude의 병합 후 검증 범위다. 기존 Supabase 초기 인증 세션 관련 런타임 경고가 있었으며 이번 변경에서는 수정하지 않았다.

## 화면

아래 캡처는 자동 UI 시험의 실제 시뮬레이터 화면이다.

| 화면 | iPhone 17 | iPhone 17e |
|---|---|---|
| 로비 | ![로비](2026-11-17-archery-room-venue/iphone17-archery-room-lobby.png) | ![로비](2026-11-17-archery-room-venue/iphone17e-archery-room-lobby.png) |
| 방 만들기 | ![방 만들기](2026-11-17-archery-room-venue/iphone17-archery-room-create.png) | ![방 만들기](2026-11-17-archery-room-venue/iphone17e-archery-room-create.png) |
| 대기실 | ![대기실](2026-11-17-archery-room-venue/iphone17-archery-room-waiting.png) | ![대기실](2026-11-17-archery-room-venue/iphone17e-archery-room-waiting.png) |
| 컴퓨터 판 | ![컴퓨터 판](2026-11-17-archery-room-venue/iphone17-archery-room-field.png) | ![컴퓨터 판](2026-11-17-archery-room-venue/iphone17e-archery-room-field.png) |
| 온라인 관전 | ![관전](2026-11-17-archery-room-venue/iphone17-archery-online-spectator.png) | ![관전](2026-11-17-archery-room-venue/iphone17e-archery-online-spectator.png) |

온라인 방장·손님 화면도 함께 남겼다.

| 좌석 | iPhone 17 | iPhone 17e |
|---|---|---|
| 방장 | ![방장](2026-11-17-archery-room-venue/iphone17-archery-online-mine.png) | ![방장](2026-11-17-archery-room-venue/iphone17e-archery-online-mine.png) |
| 손님 | ![손님](2026-11-17-archery-room-venue/iphone17-archery-online-guest.png) | ![손님](2026-11-17-archery-room-venue/iphone17e-archery-online-guest.png) |

## 커밋

- `b0e7abc`는 서버 사로 저장·전달과 로컬 SQL 시험을 추가한다.
- `3c7e503`은 앱 사로 선택·표시·시작 연결과 회귀 시험을 추가한다.
- 마지막 검증 커밋은 실제 손님 좌석 UI, 토너먼트 시작 시험의 시점 수정, 두 기기 캡처와 이 보고서를 담는다.
