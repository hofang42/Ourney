-- Only the admin overview RPC calls this helper. All cohort dates use its reporting timezone.
create function private.weekly_retention(report_day date, tz text)
returns jsonb language sql stable security invoker set search_path = '' as $$
  with members as (
    select p.id, public.local_date(p.created_at, tz) as signup_day,
           date_trunc('week', p.created_at at time zone tz)::date as cohort_week
      from public.profiles p
     where p.deleted_at is null
       and p.created_at >= ((report_day - 55)::timestamp at time zone tz)
       and p.created_at < ((report_day + 1)::timestamp at time zone tz)
  ), activity as (
    select user_id, local_date as day from public.check_ins where deleted_at is null
    union all
    select user_id, public.local_date(created_at, tz) from public.reactions where deleted_at is null
    union all
    select sender_id, public.local_date(created_at, tz) from public.messages where deleted_at is null
  ), periods(key, first_day, last_day) as (
    values ('d1', 1, 2), ('d7', 6, 8), ('d14', 13, 15), ('d30', 28, 31)
  ), counts as (
    select m.cohort_week, p.key, count(*)::int as cohort_size,
           count(*) filter (where m.signup_day + p.last_day < report_day)::int as eligible,
           count(*) filter (where m.signup_day + p.last_day < report_day and exists (
             select 1 from activity a where a.user_id = m.id
               and a.day between m.signup_day + p.first_day and m.signup_day + p.last_day
           ))::int as retained
      from members m cross join periods p
     group by m.cohort_week, p.key
  ), weeks as (
    select cohort_week, jsonb_build_object('cohort_week', cohort_week, 'cohort_size', cohort_size)
           || jsonb_object_agg(key || '_eligible', eligible)
           || jsonb_object_agg(key || '_pct', round(100.0 * retained / nullif(eligible, 0), 1)) as data
      from counts group by cohort_week, cohort_size
  )
  select coalesce(jsonb_agg(data order by cohort_week desc), '[]'::jsonb) from weeks;
$$;
revoke all on function private.weekly_retention(date, text) from public, anon, authenticated;

create or replace function admin.overview_stats(
  p_days int default 30,
  p_tz text default 'Asia/Ho_Chi_Minh'
) returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid;
  v_days int;
  v_tz text;
  v_today date;
  v_open_reports int := 0;
  v_open_blocks int := 0;
  v_overdue_count int := 0;
  v_earliest_due timestamptz;
  v_earliest_hours numeric;
  v_sla_30d numeric := 100.0;
  v_failed_waitlist int := 0;
  v_pending_purge int := 0;
  v_stuck_purge int := 0;
  v_total_auth int := 0;
  v_live_profiles int := 0;
  v_deleted_profiles int := 0;
  v_banned_users int := 0;
  v_new_users_today int := 0;
  v_new_users_7d int := 0;
  v_waitlist_total int := 0;
  v_waitlist_7d int := 0;
  v_waitlist_converted int := 0;
  v_dau int := 0;
  v_wau int := 0;
  v_mau int := 0;
  v_avg_dau_7d numeric := 0;
  v_stickiness numeric := 0;
  v_auth_signins_1d int := 0;
  v_auth_signins_7d int := 0;
  v_checkins_today int := 0;
  v_checkins_7d int := 0;
  v_camera_7d int := 0;
  v_library_7d int := 0;
  v_streak_3d int := 0;
  v_streak_7d int := 0;
  v_streak_14d int := 0;
  v_streak_30d int := 0;
  v_signup_7d int := 0;
  v_terms_7d int := 0;
  v_profile_7d int := 0;
  v_journey_7d int := 0;
  v_checkin_first_7d int := 0;
  v_social_7d int := 0;
  v_feature_requests jsonb := null;
  v_untriaged_fr int := 0;
  v_daily_growth jsonb := '[]'::jsonb;
  v_daily_pulse jsonb := '[]'::jsonb;
  v_funnel jsonb := '[]'::jsonb;
  v_cohorts jsonb := '[]'::jsonb;
  v_template_mix jsonb := '[]'::jsonb;
begin
  v_uid := private.require_admin('moderator');
  v_days := greatest(1, least(coalesce(p_days, 30), 90));
  v_tz := coalesce(nullif(btrim(p_tz), ''), 'Asia/Ho_Chi_Minh');

  -- Validate IANA timezone (raises 22023 on invalid timezone).
  perform now() at time zone v_tz;
  v_today := public.local_date(now(), v_tz);

  -- Moderation SLA metrics
  select count(*) filter (where q.status = 'open' and q.kind = 'report')::int,
         count(*) filter (where q.status = 'open' and q.kind = 'block')::int,
         count(*) filter (where q.status = 'open' and q.due_at <= now())::int,
         min(q.due_at) filter (where q.status = 'open'),
         coalesce(
           round(
             100.0 * count(*) filter (
               where q.created_at >= now() - interval '30 days'
                 and (
                   (q.status in ('actioned', 'dismissed') and coalesce(q.handled_at, q.updated_at) <= q.due_at)
                   or (q.status = 'open' and q.due_at > now())
                 )
             )::numeric / nullif(count(*) filter (where q.created_at >= now() - interval '30 days'), 0),
             1
           ),
           100.0
         )
    into v_open_reports, v_open_blocks, v_overdue_count, v_earliest_due, v_sla_30d
    from public.moderation_queue q;

  if v_earliest_due is not null then
    v_earliest_hours := round((extract(epoch from (v_earliest_due - now())) / 3600.0)::numeric, 2);
  end if;

  -- Storage purge & waitlist alerts
  select count(*) filter (where s.attempts < 20)::int,
         count(*) filter (where s.attempts >= 20)::int
    into v_pending_purge, v_stuck_purge
    from private.pending_storage_purge s;

  select count(*)::int,
         count(*) filter (where w.created_at >= now() - interval '7 days')::int,
         count(*) filter (where w.confirmation_error is not null)::int,
         count(*) filter (
           where exists (select 1 from auth.users u where lower(u.email) = w.email)
         )::int
    into v_waitlist_total, v_waitlist_7d, v_failed_waitlist, v_waitlist_converted
    from private.waitlist w;

  -- Users KPI
  select count(*)::int,
         count(*) filter (where u.last_sign_in_at >= now() - interval '1 day')::int,
         count(*) filter (where u.last_sign_in_at >= now() - interval '7 days')::int
    into v_total_auth, v_auth_signins_1d, v_auth_signins_7d
    from auth.users u;

  select count(*) filter (where p.deleted_at is null)::int,
         count(*) filter (where p.deleted_at is not null)::int,
         count(*) filter (where p.deleted_at is null and public.local_date(p.created_at, v_tz) = v_today)::int,
         count(*) filter (where p.deleted_at is null and p.created_at >= now() - interval '7 days')::int
    into v_live_profiles, v_deleted_profiles, v_new_users_today, v_new_users_7d
    from public.profiles p;

  select count(*)::int
    into v_banned_users
    from auth.users u
   where private.is_user_banned(u.id);

  -- Meaningful DAU / WAU / MAU (distinct non-deleted users performing >= 1 habit/social write)
  with events as (
    select c.user_id, c.created_at as at
      from public.check_ins c
      join public.journeys j on j.id = c.journey_id and j.deleted_at is null
     where c.deleted_at is null and j.origin = 'live'
    union all
    select r.user_id, r.created_at as at
      from public.reactions r
     where r.deleted_at is null
    union all
    select m.sender_id as user_id, m.created_at as at
      from public.messages m
     where m.deleted_at is null
    union all
    select j.owner_id as user_id, j.created_at as at
      from public.journeys j
     where j.deleted_at is null
    union all
    select mb.user_id, mb.joined_at as at
      from public.memberships mb
     where mb.deleted_at is null
  )
  select count(distinct e.user_id) filter (where e.at >= now() - interval '1 day')::int,
         count(distinct e.user_id) filter (where e.at >= now() - interval '7 days')::int,
         count(distinct e.user_id) filter (where e.at >= now() - interval '30 days')::int,
         coalesce((
           select round(avg(d.cnt)::numeric, 2)
             from (
               select (v_today - g.offs) as d_day,
                      count(distinct e2.user_id) filter (
                        where public.local_date(e2.at, v_tz) = (v_today - g.offs)
                      )::int as cnt
                 from generate_series(0, 6) as g(offs)
                 left join events e2 on public.local_date(e2.at, v_tz) = (v_today - g.offs)
                 left join public.profiles p2 on p2.id = e2.user_id and p2.deleted_at is null
                group by g.offs
             ) d
         ), 0)
    into v_dau, v_wau, v_mau, v_avg_dau_7d
    from events e
    join public.profiles p on p.id = e.user_id and p.deleted_at is null;

  if v_mau > 0 then
    v_stickiness := round((100.0 * v_avg_dau_7d / v_mau)::numeric, 1);
  end if;

  -- Check-ins today & 7d (live journeys, non-deleted)
  select count(*) filter (where public.local_date(c.captured_at, v_tz) = v_today and j.origin = 'live')::int,
         count(*) filter (where c.captured_at >= now() - interval '7 days' and j.origin = 'live')::int,
         count(*) filter (where c.captured_at >= now() - interval '7 days' and j.origin = 'live' and not c.from_library)::int,
         count(*) filter (where c.captured_at >= now() - interval '7 days' and (j.origin = 'imported' or c.from_library))::int
    into v_checkins_today, v_checkins_7d, v_camera_7d, v_library_7d
    from public.check_ins c
    join public.journeys j on j.id = c.journey_id and j.deleted_at is null
   where c.deleted_at is null and c.moderated_at is null;

  -- Active streaks across live active journeys
  with user_streaks as (
    select m.user_id,
           max(s.current_streak)::int as max_streak
      from public.memberships m
      join public.profiles p on p.id = m.user_id and p.deleted_at is null
      join public.journeys j on j.id = m.journey_id and j.deleted_at is null
      cross join lateral public.journey_streak(j.id, m.user_id, public.local_date(now(), j.timezone)) s
     where m.status = 'active'
       and m.deleted_at is null
       and j.origin = 'live'
       and j.status = 'active'
       and (j.duration_days is null or public.local_date(now(), j.timezone) <= j.start_date + j.duration_days - 1)
     group by m.user_id
  )
  select count(*) filter (where max_streak >= 3)::int,
         count(*) filter (where max_streak >= 7)::int,
         count(*) filter (where max_streak >= 14)::int,
         count(*) filter (where max_streak >= 30)::int
    into v_streak_3d, v_streak_7d, v_streak_14d, v_streak_30d
    from user_streaks;

  -- A1: Feature-request KPI block behind to_regclass('public.feature_requests') is not null via EXECUTE
  if to_regclass('public.feature_requests') is not null then
    execute $fr$
      select jsonb_build_object(
        'new_7d', count(*) filter (where created_at >= now() - interval '7 days' and not hidden and duplicate_of is null)::int,
        'untriaged_count', count(*) filter (where status = 'new' and not hidden and duplicate_of is null)::int,
        'open_count', count(*) filter (where status in ('new', 'under_review', 'planned', 'in_progress') and not hidden and duplicate_of is null)::int,
        'shipped_count', count(*) filter (where status = 'shipped' and not hidden and duplicate_of is null)::int,
        'top_voted', coalesce((
          select jsonb_agg(row_to_json(t))
            from (
              select id, title, category, status, vote_count, created_at
                from public.feature_requests
               where not hidden
                 and duplicate_of is null
                 and status in ('new', 'under_review', 'planned', 'in_progress')
               order by vote_count desc, created_at desc
               limit 5
            ) t
        ), '[]'::jsonb)
      )
      from public.feature_requests
    $fr$ into v_feature_requests;
    v_untriaged_fr := coalesce((v_feature_requests ->> 'untriaged_count')::int, 0);
  end if;

  -- Daily growth series (v_days)
  select coalesce(jsonb_agg(
           jsonb_build_object(
             'day', d.day::text,
             'new_profiles', coalesce(p.cnt, 0),
             'new_waitlist', coalesce(w.cnt, 0)
           ) order by d.day
         ), '[]'::jsonb)
    into v_daily_growth
    from (
      select (v_today - (v_days - 1) + g.offs) as day
        from generate_series(0, v_days - 1) as g(offs)
    ) d
    left join (
      select public.local_date(created_at, v_tz) as day, count(*)::int as cnt
        from public.profiles
       where deleted_at is null
         and created_at >= now() - make_interval(days => v_days + 2)
       group by 1
    ) p on p.day = d.day
    left join (
      select public.local_date(created_at, v_tz) as day, count(*)::int as cnt
        from private.waitlist
       where created_at >= now() - make_interval(days => v_days + 2)
       group by 1
    ) w on w.day = d.day;

  -- Daily habit pulse series (v_days)
  with events as (
    select c.user_id, public.local_date(c.captured_at, v_tz) as day
      from public.check_ins c
      join public.journeys j on j.id = c.journey_id and j.deleted_at is null
     where c.deleted_at is null and j.origin = 'live'
       and c.captured_at >= now() - make_interval(days => v_days + 2)
    union all
    select r.user_id, public.local_date(r.created_at, v_tz) as day
      from public.reactions r
     where r.deleted_at is null
       and r.created_at >= now() - make_interval(days => v_days + 2)
    union all
    select m.sender_id as user_id, public.local_date(m.created_at, v_tz) as day
      from public.messages m
     where m.deleted_at is null
       and m.created_at >= now() - make_interval(days => v_days + 2)
  )
  select coalesce(jsonb_agg(
           jsonb_build_object(
             'day', d.day::text,
             'dau', coalesce(ev.dau, 0),
             'live_checkins', coalesce(ci.cnt, 0)
           ) order by d.day
         ), '[]'::jsonb)
    into v_daily_pulse
    from (
      select (v_today - (v_days - 1) + g.offs) as day
        from generate_series(0, v_days - 1) as g(offs)
    ) d
    left join (
      select e.day, count(distinct e.user_id)::int as dau
        from events e
        join public.profiles p on p.id = e.user_id and p.deleted_at is null
       group by e.day
    ) ev on ev.day = d.day
    left join (
      select public.local_date(c.captured_at, v_tz) as day, count(*)::int as cnt
        from public.check_ins c
        join public.journeys j on j.id = c.journey_id and j.deleted_at is null
       where c.deleted_at is null and c.moderated_at is null and j.origin = 'live'
         and c.captured_at >= now() - make_interval(days => v_days + 2)
       group by 1
    ) ci on ci.day = d.day;

  -- 7-Day Activation Funnel (A7: dynamic check for profiles.terms_version)
  select count(*)::int
    into v_signup_7d
    from auth.users u
   where u.created_at >= now() - interval '7 days';

  select count(*)::int,
         count(*) filter (
           where exists (select 1 from public.memberships m where m.user_id = u.id and m.deleted_at is null)
         )::int,
         count(*) filter (
           where exists (
             select 1 from public.check_ins c
               join public.journeys j on j.id = c.journey_id and j.deleted_at is null
              where c.user_id = u.id and c.deleted_at is null and j.origin = 'live'
           )
         )::int,
         count(*) filter (
           where exists (
             select 1 from public.memberships m
               join public.journeys j on j.id = m.journey_id and j.deleted_at is null
              where m.user_id = u.id and m.status = 'active' and m.deleted_at is null and j.kind = 'group'
           )
           or exists (
             select 1 from public.friendships f
              where (f.user_low = u.id or f.user_high = u.id)
                and f.status = 'accepted' and f.deleted_at is null
           )
           or exists (
             select 1 from public.journey_shares js
              where (js.shared_by = u.id or js.viewer_id = u.id) and js.revoked_at is null
           )
         )::int
    into v_profile_7d, v_journey_7d, v_checkin_first_7d, v_social_7d
    from auth.users u
    join public.profiles p on p.id = u.id and p.deleted_at is null
   where u.created_at >= now() - interval '7 days';

  if exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'profiles' and column_name = 'terms_version'
  ) then
    execute $tv$
      select count(*)::int
        from auth.users u
        join public.profiles p on p.id = u.id and p.deleted_at is null
       where u.created_at >= now() - interval '7 days'
         and coalesce(p.terms_version, 0) >= 1
    $tv$ into v_terms_7d;
  else
    v_terms_7d := v_profile_7d;
  end if;

  v_funnel := jsonb_build_array(
    jsonb_build_object(
      'step', 'auth_signup',
      'label', 'Auth Signup',
      'count', v_signup_7d,
      'conversion_pct', case when v_signup_7d > 0 then 100.0 else 0.0 end
    ),
    jsonb_build_object(
      'step', 'terms_accepted',
      'label', 'Accepted Terms',
      'count', v_terms_7d,
      'conversion_pct', case when v_signup_7d > 0 then round(100.0 * v_terms_7d / v_signup_7d, 1) else 0.0 end
    ),
    jsonb_build_object(
      'step', 'profile_created',
      'label', 'Created Profile',
      'count', v_profile_7d,
      'conversion_pct', case when v_signup_7d > 0 then round(100.0 * v_profile_7d / v_signup_7d, 1) else 0.0 end
    ),
    jsonb_build_object(
      'step', 'first_journey',
      'label', 'Joined / Created Journey',
      'count', v_journey_7d,
      'conversion_pct', case when v_signup_7d > 0 then round(100.0 * v_journey_7d / v_signup_7d, 1) else 0.0 end
    ),
    jsonb_build_object(
      'step', 'first_live_checkin',
      'label', 'Posted 1st Check-in',
      'count', v_checkin_first_7d,
      'conversion_pct', case when v_signup_7d > 0 then round(100.0 * v_checkin_first_7d / v_signup_7d, 1) else 0.0 end
    ),
    jsonb_build_object(
      'step', 'social_connected',
      'label', 'Joined Squad / Added Friend',
      'count', v_social_7d,
      'conversion_pct', case when v_signup_7d > 0 then round(100.0 * v_social_7d / v_signup_7d, 1) else 0.0 end
    )
  );

  v_cohorts := private.weekly_retention(v_today, v_tz);

  -- Persona / Template Mix (6 canonical personas)
  with classified as (
    select case
             when j.layout = 'couple_rituals' or j.couple_self_name is not null then 'couple'
             when j.template_id = 'weight_loss' or j.layout = 'quiet_transformer' then 'weight_loss'
             when j.template_id = 'english_daily' or j.layout = 'accountability_squad' then 'english_daily'
             when j.template_id = 'travel' or j.layout = 'memory_collectors' then 'travel'
             when j.template_id = 'workout_30' or j.layout = 'aesthetic_flexer' then 'workout_30'
             else 'custom'
           end as persona_key
      from public.journeys j
     where j.deleted_at is null and j.status = 'active'
  ),
  palette(persona_key, ord) as (
    values
      ('weight_loss', 1),
      ('english_daily', 2),
      ('travel', 3),
      ('couple', 4),
      ('workout_30', 5),
      ('custom', 6)
  )
  select coalesce(jsonb_agg(
           jsonb_build_object(
             'template', pl.persona_key,
             'active_journeys', coalesce(c.cnt, 0)
           ) order by pl.ord
         ), '[]'::jsonb)
    into v_template_mix
    from palette pl
    left join (
      select persona_key, count(*)::int as cnt
        from classified
       group by persona_key
    ) c on c.persona_key = pl.persona_key;

  return jsonb_build_object(
    'timezone', v_tz,
    'days', v_days,
    'generated_at', now(),
    'alerts', jsonb_build_object(
      'open_reports', v_open_reports,
      'open_blocks', v_open_blocks,
      'overdue_reports', v_overdue_count,
      'earliest_due_at', v_earliest_due,
      'earliest_hours_remaining', v_earliest_hours,
      'untriaged_feature_requests', v_untriaged_fr,
      'failed_waitlist_emails', v_failed_waitlist,
      'pending_storage_purge', v_pending_purge,
      'stuck_storage_purge', v_stuck_purge
    ),
    'kpis', jsonb_build_object(
      'users', jsonb_build_object(
        'total_auth', v_total_auth,
        'live_profiles', v_live_profiles,
        'deleted_profiles', v_deleted_profiles,
        'banned_users', v_banned_users,
        'new_today', v_new_users_today,
        'new_7d', v_new_users_7d
      ),
      'waitlist', jsonb_build_object(
        'total', v_waitlist_total,
        'new_7d', v_waitlist_7d,
        'converted_count', v_waitlist_converted,
        'converted_pct', case when v_waitlist_total > 0
                              then round(100.0 * v_waitlist_converted / v_waitlist_total, 1)
                              else 0.0 end,
        'failed_emails', v_failed_waitlist
      ),
      'engagement', jsonb_build_object(
        'dau', v_dau,
        'wau', v_wau,
        'mau', v_mau,
        'avg_dau_7d', v_avg_dau_7d,
        'stickiness_pct', v_stickiness,
        'auth_signins_1d', v_auth_signins_1d,
        'auth_signins_7d', v_auth_signins_7d
      ),
      'checkins', jsonb_build_object(
        'today', v_checkins_today,
        'last_7d', v_checkins_7d,
        'camera_7d', v_camera_7d,
        'library_7d', v_library_7d,
        'camera_pct_7d', case when (v_camera_7d + v_library_7d) > 0
                              then round(100.0 * v_camera_7d / (v_camera_7d + v_library_7d), 1)
                              else 100.0 end
      ),
      'streaks', jsonb_build_object(
        'streak_3d_plus', v_streak_3d,
        'streak_7d_plus', v_streak_7d,
        'streak_14d_plus', v_streak_14d,
        'streak_30d_plus', v_streak_30d
      ),
      'moderation', jsonb_build_object(
        'open_reports', v_open_reports,
        'open_blocks', v_open_blocks,
        'overdue_count', v_overdue_count,
        'sla_compliance_pct_30d', v_sla_30d
      ),
      'feature_requests', v_feature_requests
    ),
    'daily_growth', v_daily_growth,
    'daily_habit_pulse', v_daily_pulse,
    'activation_funnel_7d', v_funnel,
    'cohort_retention', v_cohorts,
    'template_mix', v_template_mix
  );
end;
$$;
