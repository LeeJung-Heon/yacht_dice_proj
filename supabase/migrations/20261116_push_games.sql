-- 미룬 작은 문제(11-09): 그 게임을 모르는 앱에도 초대 푸시가 가던 것을 앞으로 막는다. 앱은 푸시 토큰을 올릴 때 자기가 아는 게임
-- 목록(규칙 판의 열쇠)을 함께 올리고, notify-turn은 목록이 있는 기기에 그 목록에 없는 게임의 초대를 보내지 않는다.
-- 목록을 올리지 않는 옛 앱(빌드 30 이하)은 games가 비어 지금처럼 모든 초대 푸시를 받는다(진짜 초대를 놓치지 않게).
alter table public.device_tokens add column if not exists games text[];

drop function if exists public.register_device_token(text, text);
create or replace function public.register_device_token(p_token text, p_platform text, p_games text[] default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := public.require_account();
begin
  if p_token is null or char_length(p_token) not between 1 and 200 or p_platform is null or char_length(p_platform) > 20 then
    raise exception 'invalid token';
  end if;
  if p_games is not null and (coalesce(array_length(p_games, 1), 0) > 32
     or exists (select 1 from unnest(p_games) g where g is null or char_length(g) not between 1 and 20)) then
    raise exception 'invalid games';
  end if;
  insert into public.device_tokens(uid, token, platform, games, updated_at) values (v_uid, p_token, p_platform, p_games, now())
  on conflict (token) do update set uid = excluded.uid, platform = excluded.platform, games = excluded.games,
                                    updated_at = excluded.updated_at;
end;
$$;
revoke execute on function public.register_device_token(text, text, text[]) from public, anon;
grant execute on function public.register_device_token(text, text, text[]) to authenticated;
