-- 로컬 시험 전용 Supabase 대역. 운영에는 쓰지 않는다.
-- roles exist cluster-wide
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
grant usage on schema public to anon, authenticated;
create schema auth; grant usage on schema auth to anon, authenticated;
-- 운영과 같게 요청의 JWT 내용(request.jwt.claims)에서 사용자와 익명 여부를 읽는다.
create function auth.jwt() returns jsonb language sql stable as $$select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb, '{}'::jsonb)$$;
create function auth.uid() returns uuid language sql stable as $$select nullif(auth.jwt() ->> 'sub', '')::uuid$$;
grant execute on function auth.jwt(), auth.uid() to anon, authenticated;
create table auth.users(id uuid primary key, is_anonymous boolean not null default false, aud text, role text);
-- 로그인 제공자. Sign in with Apple 계정은 provider = 'apple' 줄을 가진다.
create table auth.identities(id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete cascade, provider text not null,
  provider_id text, identity_data jsonb);
create schema realtime; grant usage on schema realtime to authenticated;
create table realtime.messages(id serial primary key, extension text, topic text, payload jsonb);
alter table realtime.messages enable row level security;
grant select, insert on realtime.messages to authenticated;
grant usage on sequence realtime.messages_id_seq to authenticated;
create function realtime.topic() returns text language sql stable as $$select current_setting('test.topic',true)$$;
create table realtime.sent(id serial primary key, topic text, op text, rec jsonb, at timestamptz default clock_timestamp());
create function realtime.broadcast_changes(topic_name text, event_name text, operation text, table_name text, table_schema text, new record, old record, level text default 'ROW')
returns void language plpgsql as $$ begin insert into realtime.sent(topic, op, rec) values (topic_name, operation, to_jsonb(new)); end $$;
create schema vault; create table vault.decrypted_secrets(name text, decrypted_secret text); insert into vault.decrypted_secrets values ('webhook_secret','s');
create schema net; create table net.calls(id serial primary key, body jsonb);
create function net.http_post(url text, headers jsonb, body jsonb, timeout_milliseconds int) returns bigint language plpgsql as $$ begin insert into net.calls(body) values (body); return 1; end $$;
create schema extensions;
-- 맞고 서버 섞기(20261106)가 extensions.gen_random_bytes를 쓴다. 운영 Supabase도 pgcrypto를 extensions에 둔다.
create extension if not exists pgcrypto with schema extensions;
create schema cron; create table cron.jobs(name text, sched text, cmd text);
create function cron.schedule(text,text,text) returns bigint language plpgsql as $$ begin insert into cron.jobs values ($1,$2,$3); return 1; end $$;
-- P5 기본 표. 2026-10-27 운영 정의(열·검사·외래 키·정책)를 따른다.
create table public.matches(
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code ~ '^[0-9]{6}$'),
  host_uid uuid not null references auth.users(id) on delete cascade,
  guest_uid uuid references auth.users(id) on delete set null,
  host_name text not null check (char_length(host_name) between 1 and 20),
  guest_name text check (char_length(guest_name) between 1 and 20),
  log jsonb not null,
  event_count integer not null default 0 check (event_count >= 0),
  status text not null default 'waiting' check (status in ('waiting','playing','finished')),
  totals integer[],
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now());
create unique index matches_one_waiting_per_host on public.matches (host_uid) where status = 'waiting';
alter table public.matches enable row level security;
grant select, insert, update, delete on public.matches to authenticated;
create policy matches_insert_host on public.matches for insert to authenticated
  with check ((select auth.uid()) = host_uid and guest_uid is null and status = 'waiting');
create policy matches_select_members on public.matches for select to authenticated
  using ((select auth.uid()) = host_uid or (select auth.uid()) = guest_uid);
create policy matches_update_members on public.matches for update to authenticated
  using ((select auth.uid()) = host_uid or (select auth.uid()) = guest_uid)
  with check ((select auth.uid()) = host_uid or (select auth.uid()) = guest_uid);
create policy "members delete" on public.matches for delete to authenticated
  using ((select auth.uid()) = host_uid or (select auth.uid()) = guest_uid);
-- 운영의 좌석 가드는 대시보드에서 만들어졌고 본문은 20260910_records_continuity가 바꾼다.
create or replace function public.matches_guard_seats() returns trigger language plpgsql set search_path='' as $$ begin new.updated_at := now(); return new; end $$;
create trigger matches_guard_seats before update on public.matches for each row execute function public.matches_guard_seats();
