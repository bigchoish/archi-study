-- 출석부 기능 추가: 가채점·오답노트, 12주 플래너, 시험 주요 일정 + 일정 푸시 알림
-- 이미 있는 테이블·데이터는 건드리지 않습니다. 새 테이블 5개, 함수 2개, pg_cron 작업 1개를 만듭니다.

-- ---------- 가채점 ----------
create table if not exists public.study_scores(
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.study_members(id) on delete cascade,
  date date not null default ((now() at time zone 'Asia/Seoul')::date),
  period smallint not null check (period in (1,2,3)),
  task_type text not null default '' check (char_length(task_type) <= 30),
  title text not null default '' check (char_length(title) <= 100),
  max_points numeric not null default 100 check (max_points > 0 and max_points <= 100),
  items jsonb not null default '[]'::jsonb,
  faults jsonb not null default '{}'::jsonb,
  pct numeric not null default 0 check (pct >= 0 and pct <= 100),
  minutes integer check (minutes >= 0 and minutes <= 600),
  over_time boolean not null default false,
  note text not null default '' check (char_length(note) <= 1000),
  created_at timestamptz not null default now(),
  updated timestamptz not null default now()
);
create index if not exists study_scores_member_date on public.study_scores(member_id, date);
alter table public.study_scores enable row level security;
create policy sco_select on public.study_scores for select to authenticated using (public.study_is_member());
create policy sco_insert on public.study_scores for insert to authenticated with check (public.study_is_member() and public.study_owns_member(member_id));
create policy sco_update on public.study_scores for update to authenticated using (public.study_is_member() and public.study_owns_member(member_id)) with check (public.study_is_member() and public.study_owns_member(member_id));
create policy sco_delete on public.study_scores for delete to authenticated using (public.study_is_member() and public.study_owns_member(member_id));

-- ---------- 오답노트 ----------
create table if not exists public.study_wrongs(
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.study_members(id) on delete cascade,
  score_id uuid references public.study_scores(id) on delete set null,
  date date not null default ((now() at time zone 'Asia/Seoul')::date),
  period smallint not null check (period in (1,2,3)),
  task_type text not null default '' check (char_length(task_type) <= 30),
  cond text not null default '' check (char_length(cond) <= 500),
  mine text not null default '' check (char_length(mine) <= 500),
  reason text not null default '기타' check (reason in ('조건 오독','법규 미적용','시간 부족','표현 누락','기타')),
  reason_note text not null default '' check (char_length(reason_note) <= 300),
  basis text not null default '' check (char_length(basis) <= 200),
  fix text not null default '' check (char_length(fix) <= 500),
  next_check text not null default '' check (char_length(next_check) <= 200),
  repeat integer not null default 1 check (repeat >= 1 and repeat <= 99),
  resolved boolean not null default false,
  created_at timestamptz not null default now(),
  updated timestamptz not null default now()
);
create index if not exists study_wrongs_member on public.study_wrongs(member_id, date);
alter table public.study_wrongs enable row level security;
create policy wr_select on public.study_wrongs for select to authenticated using (public.study_is_member());
create policy wr_insert on public.study_wrongs for insert to authenticated with check (public.study_is_member() and public.study_owns_member(member_id));
create policy wr_update on public.study_wrongs for update to authenticated using (public.study_is_member() and public.study_owns_member(member_id)) with check (public.study_is_member() and public.study_owns_member(member_id));
create policy wr_delete on public.study_wrongs for delete to authenticated using (public.study_is_member() and public.study_owns_member(member_id));

-- ---------- 12주 플래너 (공용, 관리자만 수정) ----------
create table if not exists public.study_plan(
  week smallint primary key check (week between 1 and 30),
  starts date not null,
  ends date not null,
  phase text not null default '' check (char_length(phase) <= 20),
  goal text not null default '' check (char_length(goal) <= 100),
  t1 smallint not null default 0 check (t1 between 0 and 20),
  t2 smallint not null default 0 check (t2 between 0 and 20),
  t3 smallint not null default 0 check (t3 between 0 and 20),
  memo text not null default '' check (char_length(memo) <= 200),
  updated timestamptz not null default now(),
  check (ends >= starts)
);
alter table public.study_plan enable row level security;
create policy pl_select on public.study_plan for select to authenticated using (public.study_is_member());
create policy pl_insert on public.study_plan for insert to authenticated with check (public.study_is_member() and public.study_is_admin());
create policy pl_update on public.study_plan for update to authenticated using (public.study_is_member() and public.study_is_admin()) with check (public.study_is_member() and public.study_is_admin());
create policy pl_delete on public.study_plan for delete to authenticated using (public.study_is_member() and public.study_is_admin());

-- ---------- 시험 주요 일정 (공용, 관리자만 수정) ----------
create table if not exists public.study_events(
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 1 and 60),
  at timestamptz not null,
  kind text not null default '기타' check (kind in ('접수','공고','시험','발표','서류','기타')),
  note text not null default '' check (char_length(note) <= 300),
  source text not null default '' check (char_length(source) <= 200),
  verified boolean not null default false,
  remind integer[] not null default '{1440}',
  created_at timestamptz not null default now()
);
alter table public.study_events enable row level security;
create policy ev_select on public.study_events for select to authenticated using (public.study_is_member());
create policy ev_insert on public.study_events for insert to authenticated with check (public.study_is_member() and public.study_is_admin());
create policy ev_update on public.study_events for update to authenticated using (public.study_is_member() and public.study_is_admin()) with check (public.study_is_member() and public.study_is_admin());
create policy ev_delete on public.study_events for delete to authenticated using (public.study_is_member() and public.study_is_admin());

-- 보낸 알림 기록 (앱에서는 읽거나 쓰지 않음)
create table if not exists public.study_event_sent(
  event_id uuid not null references public.study_events(id) on delete cascade,
  offset_min integer not null,
  sent_at timestamptz not null default now(),
  primary key (event_id, offset_min)
);
alter table public.study_event_sent enable row level security;

-- 일정 시각을 바꾸면 그 일정의 알림을 다시 보낼 수 있게 기록을 지웁니다.
create or replace function public.study_event_reset_sent() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.at is distinct from old.at or new.remind is distinct from old.remind then
    delete from study_event_sent where event_id = new.id;
  end if;
  return new;
end $$;
drop trigger if exists study_event_reset_sent on public.study_events;
create trigger study_event_reset_sent after update on public.study_events
  for each row execute function public.study_event_reset_sent();

-- 10분마다 실행: 알림 시각이 지난 지 2시간 이내이고 아직 안 보낸 알림을 스터디원 전원에게 보냅니다.
create or replace function public.study_event_reminders() returns integer
language plpgsql security definer set search_path = public as $$
declare r record; n integer := 0; lab text; wd text[] := array['일','월','화','수','목','금','토']; t timestamp;
begin
  for r in
    select e.id, e.title, e.at, e.note, o as ofs
    from study_events e cross join lateral unnest(e.remind) o
    where e.at - make_interval(mins => o) <= now()
      and e.at - make_interval(mins => o) > now() - interval '2 hours'
      and not exists (select 1 from study_event_sent s where s.event_id = e.id and s.offset_min = o)
  loop
    insert into study_event_sent(event_id, offset_min) values (r.id, r.ofs) on conflict do nothing;
    t := r.at at time zone 'Asia/Seoul';
    lab := case when r.ofs = 0 then '지금'
                when r.ofs % 1440 = 0 then (r.ofs / 1440) || '일 전'
                when r.ofs % 60 = 0 then (r.ofs / 60) || '시간 전'
                else r.ofs || '분 전' end;
    perform push_send(jsonb_build_object('app', 'study', 'targets', 'all',
      'title', '📅 ' || r.title || ' · ' || lab,
      'body', to_char(t, 'FMMM/FMDD') || '(' || wd[extract(dow from t)::int + 1] || ') ' || to_char(t, 'HH24:MI')
              || case when r.note <> '' then ' · ' || r.note else '' end,
      'url', './?tab=plan', 'tag', 'ev-' || r.id || '-' || r.ofs));
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.study_event_reminders() from public, anon, authenticated;
revoke all on function public.study_event_reset_sent() from public, anon, authenticated;

create extension if not exists pg_cron with schema pg_catalog;
select cron.schedule('study-event-reminders', '*/10 * * * *', 'select public.study_event_reminders()');

-- ---------- 초기 데이터 ----------
-- 일정: 한솔아카데미가 옮겨 적은 국토교통부 공고 제2026-1557호(2026-12-04) 기준. 공고 원문은 아직 확인하지 못해 verified=false.
-- 시각이 공고에 없는 항목(장소 공고·발표)은 09:00으로 두고 메모에 적었습니다.
insert into public.study_events(title, at, kind, note, source, verified, remind) values
 ('원서접수 시작', '2027-01-06 09:00+09', '접수', '인터넷 접수 · 응시수수료 125,000원(+결제수수료)', '국토교통부 공고 제2026-1557호(학원 안내 인용)', false, '{1440,60}'),
 ('원서접수 마감', '2027-01-13 18:00+09', '접수', '마감 시각 18:00', '국토교통부 공고 제2026-1557호(학원 안내 인용)', false, '{4320,1440,180}'),
 ('시험장소 공고', '2027-02-12 09:00+09', '공고', '공고 시각 미확인 · 수험표 출력', '국토교통부 공고 제2026-1557호(학원 안내 인용)', false, '{0}'),
 ('건축사 자격시험', '2027-03-06 09:00+09', '시험', '1교시 09:00 · 2교시 13:00 · 3교시 16:30', '국토교통부 공고 제2026-1557호(학원 안내 인용)', false, '{10080,1440}'),
 ('합격예정자 발표', '2027-04-23 09:00+09', '발표', '발표 시각 미확인', '국토교통부 공고 제2026-1557호(학원 안내 인용)', false, '{0}'),
 ('서류 제출 시작', '2027-04-28 09:00+09', '서류', '합격예정자 서류 제출 4/28~4/30', '국토교통부 공고 제2026-1557호(학원 안내 인용)', false, '{1440}'),
 ('서류 제출 마감', '2027-04-30 18:00+09', '서류', '마감 시각 18:00', '국토교통부 공고 제2026-1557호(학원 안내 인용)', false, '{1440,180}'),
 ('최종합격자 발표', '2027-06-09 09:00+09', '발표', '발표 시각 미확인', '국토교통부 공고 제2026-1557호(학원 안내 인용)', false, '{0}');

-- 12주 플래너: 시험일(3/6 토)까지 토요일 시작·금요일 끝, 숫자는 그 주 실전 타이머 작도 횟수.
insert into public.study_plan(week, starts, ends, phase, goal, t1, t2, t3, memo) values
 (1,'2026-12-12','2026-12-18','진단','3교시 풀세트로 현재 점수와 시간 부족 구간 파악',2,2,2,'토·일 중 풀세트 진단 1회'),
 (2,'2026-12-19','2026-12-25','기본기','약점 과제 유형별 1회씩',2,3,2,'12/25(금) 휴일에 2교시 추가'),
 (3,'2026-12-26','2027-01-01','기본기','시간 배분표 만들기(과제별 몇 분)',2,2,3,'1/1(금) 휴일에 3교시 추가'),
 (4,'2027-01-02','2027-01-08','기본기','오답 유형 상위 3개 정리',2,3,2,'1/6(수) 09:00 원서접수 시작'),
 (5,'2027-01-09','2027-01-15','실전 집중','토요일 3교시 연속 모의 시작',2,2,2,'1/13(수) 18:00 원서접수 마감'),
 (6,'2027-01-16','2027-01-22','실전 집중','60점 안정권 교시 만들기',2,3,2,''),
 (7,'2027-01-23','2027-01-29','실전 집중','과제 조합 바꿔 풀기',2,2,3,''),
 (8,'2027-01-30','2027-02-05','실전 집중','시간 초과 0회',2,3,2,''),
 (9,'2027-02-06','2027-02-12','실전 집중','오답노트 1차 총정리',2,2,2,'2/12(금) 시험장소 공고'),
 (10,'2027-02-13','2027-02-19','리허설','토요일 실제 시간표 09:00~19:30 그대로',2,2,2,'시험장 가는 길·소요시간 확인'),
 (11,'2027-02-20','2027-02-26','리허설','마지막 고강도 주간, 오답노트 2차 총정리',2,2,2,'새 과제보다 틀렸던 유형 재작도'),
 (12,'2027-02-27','2027-03-05','컨디션 조절','2/27(토) 마지막 풀세트 후 강도 낮춤',1,1,1,'3/1(월) 휴일은 가벼운 복기만')
on conflict (week) do nothing;

-- 앱 사용자(authenticated)가 새 표를 읽고 쓸 수 있도록 권한 부여 (행 단위 권한은 위 정책이 그대로 제한)
grant select, insert, update, delete on public.study_scores, public.study_wrongs, public.study_plan, public.study_events to authenticated;
