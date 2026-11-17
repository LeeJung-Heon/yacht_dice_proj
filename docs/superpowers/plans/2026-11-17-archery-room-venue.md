# 활쏘기 온라인 방 사로 구현 계획

목표는 방에서 고른 사로를 온라인 두 사람·관전·컴퓨터·토너먼트에서 유지하는 것이다.
지시문은 `.superpowers/design-fix/CODEX-archery-room-venue.md`다.
SwiftUI와 기존 RoomBackend, PostgreSQL 마이그레이션 구조를 재사용한다.
운영 DB 적용·push·merge와 사용자 브라우저 접근은 하지 않는다.

- [ ] 서버: 임시 PostgreSQL에 사로 값·구형 호출·bot·토너먼트 회귀 시험을 먼저 추가하고 실패를 확인한다. 새 마이그레이션으로 rooms와 matches에 선택을 저장하고 최신 RPC 정의를 복사해 수정한다. 시험 후 커밋한다.
- [ ] 앱: 서버 판의 사로가 실제 match에 연결되는 실패 시험을 추가한다. Room·RoomStore·Fixture·MatchRow·AppContainer와 방 만들기·카드·대기실을 수정한다. null은 씨앗 규칙으로 처리한다. 시험 후 커밋한다.
- [ ] 검증: 지정된 iPhone 17과 17e에서 활쏘기·로비·뱀주사위 관련 단위 및 UI 시험을 돌리고 화면 첨부를 추출한다. 보고서에 SQL 적용 전후 확인 절차와 구형 앱 한계를 적고 커밋한다.
