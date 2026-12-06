-- Recover one retained import photo without opening ordinary journey edits.
create or replace function public.journeys_validate() returns trigger
language plpgsql set search_path = ''
as $$
begin
  perform now() at time zone new.timezone;
  if tg_op = 'UPDATE' and (
       new.kind is distinct from old.kind
    or new.timezone is distinct from old.timezone
    or new.id is distinct from old.id
    or (new.start_date is distinct from old.start_date and not (
          old.origin = 'imported' and new.start_date < old.start_date
          and current_user not in ('authenticated', 'anon')
          and coalesce(current_setting('ourney.import_range_repair', true), '') = 'on'
        ))) then
    raise exception 'immutable_column' using errcode = '23514';
  end if;
  return new;
end;
$$;

-- With no expected bounds this is a preview. With both, widen only far
-- enough for p_photo_date. Retries of an already-applied change are reads.
create function public.expand_imported_photo_range(
  p_journey uuid, p_photo_date date,
  p_expected_start date default null, p_expected_end date default null
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := public._uid();
  j public.journeys%rowtype;
  previous_repair text := coalesce(current_setting('ourney.import_range_repair', true), '');
  joined timestamptz;
  last_day date;
  new_first date;
  new_last date;
begin
  select * into j from public.journeys
   where id = p_journey and owner_id = uid and deleted_at is null
     and private.is_owner(p_journey) for update;
  if not found then raise exception 'forbidden' using errcode = '42501'; end if;
  select joined_at into joined from public.memberships
   where journey_id = j.id and user_id = uid and role = 'owner'
     and status = 'active' and deleted_at is null for update;
  if not found then raise exception 'forbidden' using errcode = '42501'; end if;

  if j.origin <> 'imported' or j.kind <> 'solo'
     or not ((j.status = 'active' and j.duration_days is null)
          or (j.status in ('ended', 'archived') and j.duration_days is not null))
     or p_photo_date is null or not isfinite(p_photo_date)
     or (p_expected_start is null) <> (p_expected_end is null) then
    raise exception 'invalid';
  end if;
  last_day := coalesce(greatest(j.import_end_date, j.start_date + j.duration_days - 1),
                       public.local_date(j.created_at, j.timezone));
  new_first := least(j.start_date, p_photo_date);
  new_last := greatest(last_day, p_photo_date);
  if new_last - new_first >= 366 or new_last > public.local_date(now(), j.timezone)
     or new_last > public.local_date(j.created_at, j.timezone) then
    raise exception 'invalid_captured_at' using errcode = '22008';
  end if;

  if p_expected_start is not null and (new_first <> j.start_date or new_last <> last_day) then
    if (p_expected_start, p_expected_end) <> (j.start_date, last_day) then
      raise exception 'invalid_captured_at' using errcode = '22008';
    end if;
    if new_first < j.start_date then
      update public.memberships
         set joined_at = least(joined, new_first::timestamp at time zone j.timezone)
       where journey_id = j.id and user_id = uid returning joined_at into joined;
    end if;
    perform set_config('ourney.import_range_repair', 'on', true);
    update public.journeys set start_date = new_first, import_end_date = new_last,
      duration_days = case when j.duration_days is not null then new_last - new_first + 1 end
     where id = j.id returning * into j;
    perform set_config('ourney.import_range_repair', previous_repair, true);
    last_day := new_last;
  end if;
  return jsonb_build_object('start_date', j.start_date, 'import_end_date', last_day,
                            'duration_days', j.duration_days, 'joined_at', joined);
end;
$$;

revoke all on function public.expand_imported_photo_range(uuid,date,date,date) from public, anon;
grant execute on function public.expand_imported_photo_range(uuid,date,date,date) to authenticated;
