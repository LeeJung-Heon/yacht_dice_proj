-- 사과 게임 온라인 서버 판정. Swift 엔진(Packages/GameCore의 AppleGame)의 지우기 판정을 그대로 옮긴 함수 둘이다.
-- 판은 행 우선 칸 배열(0은 빈 칸, 1–9는 사과)의 jsonb이고, 두 엔진이 같은 결과를 내는지는 Tools/SQLTests/apple_vectors.json
-- (Swift가 만든 기준 벡터)의 걸음마다 확인한다. 판은 시작할 때 서버가 gen_random_bytes로 만들고 씨앗을 두지 않는다.
-- 테이블과 기존 함수는 건드리지 않으며, 두 함수 모두 서버 안에서만 쓴다.
-- 설계: docs/superpowers/specs/2026-12-17-apple-online-design.md 2.4.

create extension if not exists pgcrypto with schema extensions;

-- 1–9를 고르게 뽑은 columns × rows 칸 배열(Swift AppleGame.initial과 같은 분포). 바이트가 252 미만일 때만 % 9를 써서 치우침이 없다.
-- 테스트(앱 요청이 아닌 세션)는 yacht.apple_cells에 칸 배열을 두면 크기가 맞을 때 그 판을 쓴다(snakes_dice와 같은 장치).
create or replace function public.apple_cells(p_columns integer, p_rows integer)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare v text := current_setting('yacht.apple_cells', true); n integer := p_columns * p_rows; fixed jsonb; bytes bytea;
  i integer; b integer; cells integer[] := '{}';
begin
  if coalesce(v, '') <> '' and session_user <> 'authenticator' then
    fixed := v::jsonb;
    if jsonb_typeof(fixed) = 'array' and jsonb_array_length(fixed) = n then return fixed; end if;
  end if;
  while coalesce(array_length(cells, 1), 0) < n loop
    bytes := extensions.gen_random_bytes(least(n, 1024));
    for i in 0..length(bytes) - 1 loop
      b := get_byte(bytes, i);
      continue when b >= 252;
      cells := cells || (1 + b % 9);
      exit when array_length(cells, 1) = n;
    end loop;
  end loop;
  return to_jsonb(cells);
end;
$$;

-- 사각형(양 끝 포함)이 판 안이고(0 ≤ min ≤ max < 크기) 안에 남은 사과의 합이 정확히 10이면 {cells: 지운 뒤 칸, removed: 지운 사과 수},
-- 아니면 null이다. Swift AppleGame.canApply·apply와 같은 판정이다. 판을 바꾸지 않으므로 거절과 재전송이 안전하다.
create or replace function public.apple_apply(p_cells jsonb, p_columns integer, p_rows integer, p_min_column integer, p_min_row integer,
                                              p_max_column integer, p_max_row integer)
returns jsonb language plpgsql immutable set search_path = '' as $$
declare total integer; removed integer; cells jsonb;
begin
  if not coalesce(0 <= p_min_column and p_min_column <= p_max_column and p_max_column < p_columns
                  and 0 <= p_min_row and p_min_row <= p_max_row and p_max_row < p_rows
                  and jsonb_typeof(p_cells) = 'array' and jsonb_array_length(p_cells) = p_columns * p_rows, false) then
    return null;
  end if;
  select coalesce(sum(x.v), 0), count(*) filter (where x.v > 0) into total, removed
    from (select (e #>> '{}')::integer as v, (o - 1)::integer as i from jsonb_array_elements(p_cells) with ordinality t(e, o)) x
   where x.i / p_columns between p_min_row and p_max_row and x.i % p_columns between p_min_column and p_max_column;
  if total <> 10 then return null; end if;
  select jsonb_agg(case when x.i / p_columns between p_min_row and p_max_row and x.i % p_columns between p_min_column and p_max_column
                        then to_jsonb(0) else x.e end order by x.i)
    into cells
    from (select e, (o - 1)::integer as i from jsonb_array_elements(p_cells) with ordinality t(e, o)) x;
  return jsonb_build_object('cells', cells, 'removed', removed);
end;
$$;

revoke execute on function public.apple_cells(integer, integer) from public, anon, authenticated;
revoke execute on function public.apple_apply(jsonb, integer, integer, integer, integer, integer, integer) from public, anon, authenticated;
