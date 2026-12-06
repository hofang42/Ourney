begin;
create extension if not exists pgtap with schema extensions;
select plan(21);

create schema tests;
grant usage on schema tests to authenticated;
create function tests.add_photo(j uuid, cid uuid, moment timestamptz) returns void language sql as $$
  insert into public.check_ins(id, journey_id, user_id, local_date, captured_at, photo_path, thumb_path, from_library)
  values (cid, j, auth.uid(), current_date, moment,
          format('checkins/%s/%s/%s.jpg', j, auth.uid(), cid),
          format('checkins/%s/%s/%s_t.jpg', j, auth.uid(), cid), true);
$$;

insert into auth.users (id,email) values
 ('42000000-0000-4000-8000-000000000001','owner42@example.test'),
 ('42000000-0000-4000-8000-000000000002','other42@example.test');
insert into public.profiles(id,username,display_name)
select id, split_part(email,'@',1), 'Member' from auth.users where email in
 ('owner42@example.test','other42@example.test');
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"42000000-0000-4000-8000-000000000001","role":"authenticated"}',true);
do $$ begin
  perform public.create_imported_journey('42000000-0000-4000-8000-000000000010','Album','x','travel',
      '2024-02-05','2024-02-06','Asia/Ho_Chi_Minh');
  perform public.create_imported_journey('42000000-0000-4000-8000-000000000011','Continuing','x','travel',
      '2024-02-05','2024-02-06','UTC',p_continues => true);
  perform public.create_journey('42000000-0000-4000-8000-000000000012','solo','custom',
      'Live','x',null,null,false,current_date,7,'UTC');
end $$;

select tests.add_photo('42000000-0000-4000-8000-000000000010','42000000-0000-4000-8000-000000000020','2024-02-05 12:00+07');
select throws_ok($$select tests.add_photo('42000000-0000-4000-8000-000000000010','42000000-0000-4000-8000-000000000021','2024-02-01 12:00+07')$$,
                 '22008','invalid_captured_at','legacy boundary photo is initially refused');
select is(public.expand_imported_photo_range('42000000-0000-4000-8000-000000000010','2024-02-01')->>'start_date',
          '2024-02-05','preview leaves the current range intact');
select throws_ok($$update public.journeys set start_date = '2024-02-01' where id = '42000000-0000-4000-8000-000000000010'$$,
                 '42501',null,'direct client update remains forbidden');
select is(public.expand_imported_photo_range('42000000-0000-4000-8000-000000000010','2024-02-01','2024-02-05','2024-02-06')->>'duration_days',
          '6','earlier photo extends finite duration inclusively');
select lives_ok($$select tests.add_photo('42000000-0000-4000-8000-000000000010','42000000-0000-4000-8000-000000000021','2024-02-01 12:00+07')$$,
                'the original date and photo ID can now be submitted');
select is((select captured_at from public.check_ins where id = '42000000-0000-4000-8000-000000000020'),
          '2024-02-05 12:00+07'::timestamptz,'existing saved photo retains its instant');
select is((select joined_at from public.memberships where journey_id = '42000000-0000-4000-8000-000000000010'),
          '2024-02-01 00:00+07'::timestamptz,'membership starts at local midnight');
select is(public.expand_imported_photo_range('42000000-0000-4000-8000-000000000010','2024-02-01','2024-02-05','2024-02-06')->>'import_end_date',
          '2024-02-06','replay of the same approval is harmless');
select throws_ok($$select public.expand_imported_photo_range('42000000-0000-4000-8000-000000000010','2024-02-09','2024-02-05','2024-02-06')$$,
                 '22008','invalid_captured_at','stale approval cannot change a different window');
select is(public.expand_imported_photo_range('42000000-0000-4000-8000-000000000010','2024-02-09','2024-02-01','2024-02-06')->>'duration_days',
          '9','later photo preserves earlier expansion');
select is(public.expand_imported_photo_range('42000000-0000-4000-8000-000000000011','2024-02-09','2024-02-05','2024-02-06')->>'import_end_date',
          '2024-02-09','continuing historical window expands');
select throws_ok($$select tests.add_photo('42000000-0000-4000-8000-000000000011','42000000-0000-4000-8000-000000000022','2024-02-10 12:00+00')$$,
                 '22008','invalid_captured_at','continuing import still refuses history past the approved end');
select ok((select duration_days is null and status = 'active' from public.journeys where id = '42000000-0000-4000-8000-000000000011'),
          'continuing journey stays open-ended and active');
select throws_ok($$select public.expand_imported_photo_range('42000000-0000-4000-8000-000000000010','2022-02-01','2024-02-01','2024-02-09')$$,
                 '22008','invalid_captured_at','more than 366 days is rejected');
select throws_ok($$select public.expand_imported_photo_range('42000000-0000-4000-8000-000000000010',current_date + 1,'2024-02-01','2024-02-09')$$,
                 '22008','invalid_captured_at','future date is rejected');
select throws_ok($$select public.expand_imported_photo_range('42000000-0000-4000-8000-000000000012',current_date)$$,
                 'P0001','invalid','live journey is ineligible');
select throws_ok($$select public.expand_imported_photo_range('42000000-0000-4000-8000-000000000010','2024-02-09',null,'2024-02-06')$$,
                 'P0001','invalid','incomplete approval is rejected');
select set_config('request.jwt.claims','{"sub":"42000000-0000-4000-8000-000000000002","role":"authenticated"}',true);
select throws_ok($$select public.expand_imported_photo_range('42000000-0000-4000-8000-000000000010','2024-02-10','2024-02-01','2024-02-09')$$,
                 '42501','forbidden','another user cannot expand the album');
select ok(not has_function_privilege('anon','public.expand_imported_photo_range(uuid,date,date,date)','execute'),
          'anonymous clients cannot call the RPC');
reset role;
select throws_ok($$update public.journeys set start_date = '2024-01-01' where id = '42000000-0000-4000-8000-000000000010'$$,
                 '23514','immutable_column','ordinary privileged updates still hit the immutable start guard');
update public.journeys set deleted_at = now() where id = '42000000-0000-4000-8000-000000000010';
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"42000000-0000-4000-8000-000000000001","role":"authenticated"}',true);
select throws_ok($$select public.expand_imported_photo_range('42000000-0000-4000-8000-000000000010','2024-02-10','2024-02-01','2024-02-09')$$,
                 '42501','forbidden','deleted album cannot be repaired');
select * from finish();
rollback;
