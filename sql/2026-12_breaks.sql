-- 외출 시간 빼고 실제 공부시간 계산 (2026-12-14)
-- study_logs.breaks: 하루 외출 구간 [{"out":"12:10","in":"13:05"}], 돌아오기 전이면 in=null.
-- 예전 기록은 빈 배열이라 공부시간이 그대로입니다. 위치 좌표는 여전히 저장하지 않습니다.

alter table public.study_logs add column if not exists breaks jsonb not null default '[]'::jsonb;
alter table public.study_logs drop constraint if exists study_logs_breaks_chk;
alter table public.study_logs add constraint study_logs_breaks_chk
  check (jsonb_typeof(breaks) = 'array' and jsonb_array_length(breaks) <= 20);

-- 자동화 신호: 외출 중 '도착'이면 복귀 확인, 외출 중 '출발'이면 알림 안 보냄,
-- 퇴실 후 '도착'이면 퇴실 이후를 외출로 두고 다시 공부 중으로 바꿀지 묻는다. 여전히 아무것도 기록하지 않는다.
create or replace function public.study_geo_ping(p_token text, p_kind text)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare
  mid uuid; d date := (now() at time zone 'Asia/Seoul')::date;
  tm text := to_char(now() at time zone 'Asia/Seoul', 'HH24:MI');
  cin text; cout text; stt text; brs jsonb; lastb jsonb; resume boolean := false; back text;
begin
  if p_kind not in ('in', 'out') or p_token is null or length(p_token) < 20 then return 'bad'; end if;
  select member_id into mid from study_geo_tokens where token_hash = encode(digest(p_token, 'sha256'), 'hex');
  if mid is null then return 'unknown'; end if;
  select check_in, check_out, status, breaks into cin, cout, stt, brs from study_logs where member_id = mid and date = d;
  if stt in ('결석', '휴무') then return 'off_day'; end if;
  if jsonb_typeof(brs) = 'array' and jsonb_array_length(brs) > 0 then
    lastb := brs -> (jsonb_array_length(brs) - 1);
    if cin is not null and cout is null and coalesce(lastb ->> 'in', '') = '' then back := lastb ->> 'out'; end if;
  end if;
  if p_kind = 'in' then
    if cin is not null and cout is null and back is null then return 'already_in'; end if;
    resume := cin is not null and cout is not null;
  else
    if cin is null or cout is not null then return 'not_in'; end if;
    if back is not null then return 'away_now'; end if;
  end if;
  perform public.push_send(jsonb_build_object('app', 'study', 'targets', jsonb_build_array(mid),
    'title', case when p_kind = 'in' then '📍 스터디 장소 도착 · ' || tm else '🚶 스터디 장소를 벗어남 · ' || tm end,
    'body', case when p_kind = 'out' then '퇴실로 기록할까요? 점심 등 잠깐 나온 거면 ‘잠깐 외출’을 눌러 주세요. 외출 시간은 공부시간에서 빠집니다.'
                 when back is not null then '외출(' || back || '~)에서 돌아온 걸로 기록할까요? 버튼을 눌러야 기록됩니다.'
                 when resume then '오늘 퇴실(' || cout || ') 이후를 외출로 두고 다시 공부 중으로 바꿀까요? 버튼을 눌러야 기록됩니다.'
                 else '입실로 기록할까요? 버튼을 눌러야 기록됩니다.' end,
    'url', './?geo=' || p_kind || '&d=' || d || '&t=' || tm || case when back is not null then '&b=1' else '' end, 'tag', 'geo'));
  return 'sent';
end $$;
revoke all on function public.study_geo_ping(text, text) from public, anon, authenticated;
grant execute on function public.study_geo_ping(text, text) to service_role;
