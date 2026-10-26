-- 활쏘기를 방과 기록에 허용한다. 기존 방의 로그와 규칙 버전은 바꾸지 않는다.
alter table public.matches drop constraint if exists matches_game_check;
alter table public.matches add constraint matches_game_check
  check (game in ('yacht', 'omok', 'cuppong', 'alkkagi', 'archery'));

notify pgrst, 'reload schema';
