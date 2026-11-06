# 섯다·뱀주사위 메뉴 정렬 보고

`feat/menu-layout`의 지정 워크트리에서 두 메뉴를 공용 `ModeCard` 틀로 맞췄다. 가운데 제목과 이어하기 우선 카드 순서, 간격 14·좌우 16·아래 24를 적용했다. 섯다는 난이도를 누르면 시작하고, 뱀주사위는 펼친 카드 안에서 인원·맵을 고른 뒤 시작한다.

## 커밋

| 커밋 | 내용 |
|---|---|
| `364b8f3` | 섯다 메뉴를 공용 카드 틀로 맞춘다. |
| `6ff11da` | 뱀주사위의 인원·맵 선택을 공용 카드 안에 둔다. |
| `b7ce30a` | AX5에서 무작위 그림의 겹침을 없앤다. |
| `657cd07` | 새 메뉴 배치와 시작 흐름을 검증한다. |
| `9b94bf5` | 지연 생성되는 맵을 스크롤한 뒤 찾도록 시험을 고친다. |

## 정한 것

- 뱀주사위 메뉴는 기존 세이지 강조색을 입힌 펠트 테마를 쓴다. `onOnline`이 있을 때만 온라인 카드를 보이며, 앱 연결 파일은 바꾸지 않았다.
- AX5에서는 인원·난이도를 세로로, 맵은 한 열로 둔다. 선택은 체크 표시와 접근성 선택 특성으로도 구분한다. 장식용 무작위 그림은 고정 크기로 둔다.
- 동작 줄이기는 시스템 설정과 기존 게임별 시험 인자를 따른다. L은 기본 설정으로, AX5는 동작 줄이기 인자를 넣어 검증했다.
- 캡처와 원시 결과는 기존 관례대로 git이 무시하는 `.superpowers/menu-layout/`에 정리했다. 아래 상대 경로는 워크트리 루트 기준이다.

## 시험

처음 `xcodegen generate`를 실행했다. 지정한 전체 시험 명령에 결과 저장 경로만 추가했다. iPhone 17(`6825FB94-F6BD-4908-AD71-94C0262C7190`)과 iPhone 17e(`660AA84A-3116-4053-B859-C872A993CB70`)만 사용했으며 두 기기 모두 iOS 26.5다.

새 메뉴 시험 2개의 실패를 먼저 확인한 뒤 구현했다. 전체 실행에서는 기기마다 983사례가 통과하고 AX5 메뉴 시험 1개가 실패했다. 화면 밖의 맵이 지연 생성되는데 시험이 스크롤 전에 존재를 요구한 문제였다. 앱 코드는 그대로 두고 시험 도우미를 고친 뒤, 이를 사용하는 9개 시험·두 기기 18사례를 다시 실행해 모두 통과했다.

**최종 숫자는 전체 실행과 수정 후 선별 재시험을 합친 결과이며 중복 재실행을 제외했다.** 두 기기 합계 1,968사례가 통과했다. 기존 `YACHT_SUPABASE_E2E=1` 조건이 꺼진 외부 통합 시험은 기기마다 26개, 합계 52개가 생략되었다.

| 대상 | 기기별 최종 통과 사례 |
|---|---:|
| `YachtDiceTests` | 895 |
| `LobbyUITests` | 46 |
| `MenuUITests` | 16 |
| `SeotdaUITests` | 15 |
| `SnakesFlowUITests` | 3 |
| `SnakesUITests` | 9 |
| 합계 | 984 |

전체 결과는 `/private/tmp/codex-menu-layout-final.xcresult`, 수정 후 재시험은 `/private/tmp/codex-menu-layout-recheck.xcresult`다. 기기별 집계는 `.superpowers/menu-layout/{full,recheck}-summary.json`에 남겼다. `git diff --check`도 통과했다.

## 캡처

최종 캡처 72개는 `.superpowers/menu-layout/captures/final/`의 `17/`과 `17e/`에 각각 36개씩 있다. L·AX5의 접힘·펼침과 비교용 맞고·요트를 직접 확인했다.

| 장면 | 파일 이름 |
|---|---|
| 두 메뉴 접힘 | `{seotda,snakes}-collapsed-{L,AX5}-{top,bottom}.png` |
| 두 메뉴 펼침 | `{seotda,snakes}-expanded-{L,AX5}-{top,bottom}.png` |
| AX5 개별 단추 | `{seotda,snakes}-expanded-AX5-<단추 식별자>.png` |
| 비교용 맞고·요트 | `{matgo,yacht}-reference-{L,AX5}.png` |

같은 폴더의 `index.json`에 원본 첨부 파일·기기 ID·시험 이름·시각을 기록했다. 읽기 전용 경로는 수정하지 않았고 브라우저 탭에 접근하지 않았다. push·merge는 하지 않았다.
