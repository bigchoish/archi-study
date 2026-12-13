-- 스터디 장소 도착·출발 입퇴실 확인 (2026-12-13)
-- 위치 좌표는 서버로 보내지도, 저장하지도 않는다. 서버는 "도착(in)/출발(out)" 신호와 개인 토큰만 받고,
-- 그 사람에게 확인 알림만 보낸다. 입실·퇴실 기록은 사용자가 알림/앱에서 버튼을 눌러야 생긴다.

-- 1) 공용 설정: 스터디 장소 (관리자가 앱에서 수정)
alter table public.study_settings
  add column if not exists place_name text default '한양빌딩 6층 (경인로 706)',
  add column if not exists place_lat double precision default 37.5109845,
  add column if not exists place_lng double precision default 126.8925905,
  add column if not exists place_radius integer default 150;
update public.study_settings set
  place_name = coalesce(place_name, '한양빌딩 6층 (경인로 706)'),
  place_lat = coalesce(place_lat, 37.5109845),
  place_lng = coalesce(place_lng, 126.8925905),
  place_radius = coalesce(place_radius, 150)
where id = 1;

-- 2) 개인 자동화 토큰 (해시만 저장, 직접 읽기 불가)
create table if not exists public.study_geo_tokens (
  member_id uuid primary key references public.study_members(id) on delete cascade,
  token_hash text not null unique,
  created timestamptz not null default now()
);
alter table public.study_geo_tokens enable row level security;
revoke all on public.study_geo_tokens from anon, authenticated;

create or replace function public.study_geo_token_issue(m uuid)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare t text;
begin
  if not (public.study_is_member() and public.study_owns_member(m)) then raise exception 'denied'; end if;
  t := translate(encode(gen_random_bytes(24), 'base64'), '+/=', '-_');
  insert into study_geo_tokens (member_id, token_hash) values (m, encode(digest(t, 'sha256'), 'hex'))
  on conflict (member_id) do update set token_hash = excluded.token_hash, created = now();
  return t;
end $$;

create or replace function public.study_geo_token_status(m uuid)
returns timestamptz language sql stable security definer set search_path = public as $$
  select created from study_geo_tokens
  where member_id = m and public.study_is_member() and public.study_owns_member(m);
$$;

create or replace function public.study_geo_token_revoke(m uuid)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if not (public.study_is_member() and public.study_owns_member(m)) then return false; end if;
  delete from study_geo_tokens where member_id = m;
  return true;
end $$;

revoke all on function public.study_geo_token_issue(uuid), public.study_geo_token_status(uuid), public.study_geo_token_revoke(uuid) from public, anon;
grant execute on function public.study_geo_token_issue(uuid), public.study_geo_token_status(uuid), public.study_geo_token_revoke(uuid) to authenticated;

-- 3) 자동화 신호 → 본인에게 확인 알림 (edge function 'geo'가 service_role로 호출)
--    아무 기록도 남기지 않는다. 이미 공부 중인데 '도착', 입실 전인데 '출발'이면 알림을 보내지 않는다.
create or replace function public.study_geo_ping(p_token text, p_kind text)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare
  mid uuid; d date := (now() at time zone 'Asia/Seoul')::date;
  tm text := to_char(now() at time zone 'Asia/Seoul', 'HH24:MI');
  cin text; cout text; stt text; resume boolean := false;
begin
  if p_kind not in ('in', 'out') or p_token is null or length(p_token) < 20 then return 'bad'; end if;
  select member_id into mid from study_geo_tokens where token_hash = encode(digest(p_token, 'sha256'), 'hex');
  if mid is null then return 'unknown'; end if;
  select check_in, check_out, status into cin, cout, stt from study_logs where member_id = mid and date = d;
  if stt in ('결석', '휴무') then return 'off_day'; end if;
  if p_kind = 'in' then
    if cin is not null and cout is null then return 'already_in'; end if;
    resume := cin is not null and cout is not null;
  else
    if cin is null or cout is not null then return 'not_in'; end if;
  end if;
  perform public.push_send(jsonb_build_object('app', 'study', 'targets', jsonb_build_array(mid),
    'title', case when p_kind = 'in' then '📍 스터디 장소 도착 · ' || tm else '🚶 스터디 장소를 벗어남 · ' || tm end,
    'body', case when p_kind = 'out' then '퇴실로 기록할까요? 점심 등 잠깐 나온 거면 ‘잠깐 외출’을 눌러 주세요. 버튼을 눌러야 기록됩니다.'
                 when resume then '오늘 퇴실(' || cout || ')을 지우고 다시 공부 중으로 바꿀까요? 버튼을 눌러야 기록됩니다.'
                 else '입실로 기록할까요? 버튼을 눌러야 기록됩니다.' end,
    'url', './?geo=' || p_kind || '&d=' || d || '&t=' || tm, 'tag', 'geo'));
  return 'sent';
end $$;
revoke all on function public.study_geo_ping(text, text) from public, anon, authenticated;
grant execute on function public.study_geo_ping(text, text) to service_role;
