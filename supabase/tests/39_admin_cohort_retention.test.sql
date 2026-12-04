begin;
create extension if not exists pgtap with schema extensions;
select plan(6);

-- 2024-01-17 is Wednesday. Same signup week, different D7 eligibility.
insert into auth.users(id, email)
select format('39000000-0000-4000-8000-%s', lpad(i::text,12,'0'))::uuid,
       format('cohort39-%s@example.test',i) from generate_series(1,4) i;
insert into public.profiles(id, username, display_name, created_at)
select format('39000000-0000-4000-8000-%s', lpad(i::text,12,'0'))::uuid,
       'cohort39_' || i, 'Member ' || i, signup
from (values (1, '2024-01-08 09:00+07'::timestamptz), (2, '2024-01-09 09:00+07'::timestamptz),
             (3, '2024-01-16 09:00+07'::timestamptz), (4, '2024-01-01 09:00+07'::timestamptz)) v(i,signup);
-- Seed a group check-in by the eligible user in the D7 window.
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"39000000-0000-4000-8000-000000000001","role":"authenticated"}',true);
select public.create_journey('b3900000-0000-4000-8000-000000000001', 'group', 'english_daily',
  'Test', 'x', null, null, false, current_date, 7, 'UTC');
reset role;
insert into public.check_ins(id, journey_id, user_id, local_date, captured_at, photo_path, thumb_path)
select id, j, u, '2024-01-15'::date, '2024-01-15 12:00+07'::timestamptz,
       format('checkins/%s/%s/%s.jpg',j,u,id), format('checkins/%s/%s/%s_t.jpg',j,u,id)
from (values ('c3900000-0000-4000-8000-000000000001'::uuid,'b3900000-0000-4000-8000-000000000001'::uuid,
              '39000000-0000-4000-8000-000000000001'::uuid)) v(id,j,u);
create temp table report as select j->>'cohort_week' as week, j from
  jsonb_array_elements(private.weekly_retention('2024-01-17','Asia/Ho_Chi_Minh')) j;
select is((select (j->>'d7_eligible')::int from report where week='2024-01-08'), 1, 'only fully elapsed windows count');
select is((select (j->>'d7_pct')::numeric from report where week='2024-01-08'), 100::numeric, 'partial cohort rate uses eligible denominator');
select is((select (j->>'d7_pct')::numeric from report where week='2024-01-01'), 0::numeric, 'no observed returns is a true zero');
select is((select (j->>'d7_eligible')::int from report where week='2024-01-15'), 0, 'young cohort has zero eligible');
select is((select j->'d7_pct' from report where week='2024-01-15'), 'null'::jsonb, 'young cohort rate is unavailable');
select ok(not has_function_privilege('authenticated', 'private.weekly_retention(date,text)', 'execute'), 'raw aggregate is private');
select * from finish();
rollback;
