-- 사과 게임 컴퓨터 대전: 컴퓨터 보상 표에 사과 게임을 추가한다. 표의 level은 다른 게임처럼 컴퓨터 단계(easy·normal·hard)이고
-- 컴퓨터 수(1–3명)는 금액에 들지 않는다. 혼자 하기는 표를 만들지 않는다.
-- claim_bot_reward(20261112)의 기본 분기가 이미 사과 게임에 맞는 값(최소 진행 시간 30초, 5,000·15,000·40,000원)을 내므로
-- 다시 정의하지 않는다. 예전 앱은 이 게임 이름을 보내지 않으므로 영향이 없다.

alter table public.bot_tickets drop constraint bot_tickets_game_check;
alter table public.bot_tickets add constraint bot_tickets_game_check
  check (game in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery', 'matgo', 'seotda', 'snakes', 'apple'));
