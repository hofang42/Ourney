begin;
create extension if not exists pgtap with schema extensions;
select plan(5);

insert into auth.users (id, email) values
  ('38000000-0000-4000-8000-000000000001', 'reader@example.test'),
  ('38000000-0000-4000-8000-000000000002', 'author@example.test');
insert into public.profiles (id, username, display_name) values
  ('38000000-0000-4000-8000-000000000001', 'reader38', 'Reader'),
  ('38000000-0000-4000-8000-000000000002', 'author38', 'Author');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"38000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
select public.create_journey('b3800000-0000-4000-8000-000000000001', 'group', 'english_daily',
  'Reading', 'x', null, null, false, current_date - 1, 7, 'UTC');
reset role;
insert into public.memberships (journey_id, user_id)
values ('b3800000-0000-4000-8000-000000000001', '38000000-0000-4000-8000-000000000002');
insert into public.check_ins (id, journey_id, user_id, local_date, captured_at, photo_path, thumb_path, deleted_at)
select id, journey_id, user_id, current_date, now(),
  format('checkins/%s/%s/%s.jpg', journey_id, user_id, id),
  format('checkins/%s/%s/%s_t.jpg', journey_id, user_id, id), now()
from (
  select format('c3800000-0000-4000-8000-%s', lpad(n::text, 12, '0'))::uuid as id,
    'b3800000-0000-4000-8000-000000000001'::uuid as journey_id,
    '38000000-0000-4000-8000-000000000002'::uuid as user_id
  from generate_series(1, 3) n
) fixture;

set local role authenticated;
select is((select count(*) from public.checkin_tombstones_page(now(), null, 2)), 2::bigint,
  'first page respects the requested limit at an inclusive timestamp');
select results_eq($$select id from public.checkin_tombstones_page(now(), 'c3800000-0000-4000-8000-000000000002', 2)$$,
  $$values ('c3800000-0000-4000-8000-000000000003'::uuid)$$,
  'continuation returns only the remaining tied ID');
select is((select count(*) from public.checkin_tombstones(now(), 3)), 3::bigint,
  'legacy clients retain inclusive timestamp behavior');
select set_config('request.jwt.claims', '{"sub":"38000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select is((select count(*) from public.checkin_tombstones_page(null, null, 10)), 0::bigint,
  'authors do not receive their own rows through the tombstone feed');
set local role anon;
select throws_ok($$select * from public.checkin_tombstones_page(null, null, 10)$$, '42501', null,
  'anonymous callers cannot read the feed');
select * from finish();
rollback;
