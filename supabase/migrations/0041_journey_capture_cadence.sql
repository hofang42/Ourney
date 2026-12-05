-- Keep the existing DNA checks and allow an explicit event-based cadence.
create or replace function public.journey_dna_valid(x jsonb) returns boolean
language sql immutable set search_path = ''
as $$
  select coalesce(case
    when x is null then true
    when jsonb_typeof(x) <> 'object' then false
    when octet_length(x::text) > 1024 then false
    when x ? 'cadence' and (x -> 'cadence') <> '"progress"'::jsonb then false
    when exists (
      select 1 from jsonb_object_keys(x) k
       where k not in ('goal', 'minutes', 'sport', 'measure', 'hud', 'film', 'ritual', 'side',
                       'trophy', 'place', 'habit', 'reason', 'dates', 'cadence')
    ) then false
    else
      not exists (
        select 1 from jsonb_each(x) e
         where e.key in ('goal', 'minutes', 'sport', 'measure', 'hud', 'film', 'ritual', 'side')
           and not (jsonb_typeof(e.value) = 'string' and (e.value #>> '{}') ~ '^[a-z0-9_]{1,24}$')
      )
      and not exists (
        select 1 from jsonb_each(x) e
         where e.key in ('trophy', 'place', 'habit', 'reason')
           and not (jsonb_typeof(e.value) = 'string'
                    and char_length(btrim(e.value #>> '{}')) >= 1
                    and char_length(e.value #>> '{}') between 1
                        and case e.key when 'trophy' then 24 when 'place' then 60
                                       when 'habit' then 40 else 80 end)
      )
      and case when x ? 'dates' then
            jsonb_typeof(x -> 'dates') = 'object'
            and not exists (select 1 from jsonb_object_keys(x -> 'dates') k where k not in ('start', 'end'))
            and (x -> 'dates') ? 'start'
            and jsonb_typeof(x -> 'dates' -> 'start') = 'string'
            and coalesce((x #>> '{dates,start}') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$', false)
            and case when (x -> 'dates') ? 'end' then
                  jsonb_typeof(x -> 'dates' -> 'end') = 'string'
                  and coalesce((x #>> '{dates,end}') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$', false)
                  and coalesce((x #>> '{dates,end}') >= (x #>> '{dates,start}'), false)
                else true end
          else true end
  end, false);
$$;

-- Older clients can replace or clear every DNA answer they understand.
-- Only an explicit cadence reset switches a progress journey back to daily.
create or replace function public.update_journey(
  p_journey uuid,
  p_title text default null,
  p_layout text default null,
  p_cover int default null,
  p_color int default null,
  p_reminder_time text default null,
  p_dna jsonb default null,
  p_clear text[] default '{}'
) returns public.journeys
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := public._uid();
  j public.journeys%rowtype;
  v_title text := btrim(p_title);
  v_clear text[] := coalesce(p_clear, '{}');
begin
  select * into j from public.journeys
   where id = p_journey and owner_id = uid and deleted_at is null for update;
  if not found then
    raise exception 'not_found';
  end if;
  if j.status <> 'active' then
    raise exception 'ended';
  end if;
  if exists (select 1 from unnest(v_clear) c
              where c not in ('layout', 'cover', 'color', 'reminder_time', 'dna', 'cadence')) then
    raise exception 'invalid';
  end if;
  if p_title is not null and char_length(v_title) not between 1 and 60 then
    raise exception 'invalid';
  end if;
  if p_layout is not null and p_layout not in
     ('quiet_transformer', 'accountability_squad', 'memory_collectors',
      'couple_rituals', 'aesthetic_flexer', 'minimalist_habit') then
    raise exception 'invalid';
  end if;
  if p_layout = 'accountability_squad' and j.kind <> 'group' then
    raise exception 'invalid';
  end if;
  if p_layout = 'couple_rituals'
     and j.couple_self_name is null
     and not (j.kind = 'group' and j.max_members = 2)
     and not (j.layout = 'couple_rituals' and (j.kind = 'solo' or j.max_members = 2)) then
    raise exception 'invalid';
  end if;
  if p_cover is not null and p_cover not between 0 and 2 then
    raise exception 'invalid';
  end if;
  if p_color is not null and p_color not between 0 and 2 then
    raise exception 'invalid';
  end if;
  if p_reminder_time is not null and p_reminder_time !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then
    raise exception 'invalid';
  end if;
  if p_dna is not null and not (jsonb_typeof(p_dna) = 'object' and public.journey_dna_valid(p_dna)) then
    raise exception 'invalid';
  end if;

  update public.journeys set
    title = coalesce(v_title, title),
    layout = case when 'layout' = any (v_clear) then null else coalesce(p_layout, layout) end,
    cover = case when 'cover' = any (v_clear) then null else coalesce(p_cover, cover) end,
    color = case when 'color' = any (v_clear) then null else coalesce(p_color, color) end,
    reminder_time = case when 'reminder_time' = any (v_clear) then null
                         else coalesce(p_reminder_time, reminder_time) end,
    dna = case
      when 'cadence' = any (v_clear) then
        case when 'dna' = any (v_clear) then null
             else nullif(coalesce(p_dna, dna, '{}'::jsonb) - 'cadence', '{}'::jsonb) end
      when dna ->> 'cadence' = 'progress' then
        case when 'dna' = any (v_clear) then '{"cadence":"progress"}'::jsonb
             else coalesce(p_dna, dna) || '{"cadence":"progress"}'::jsonb end
      when 'dna' = any (v_clear) then null
      else coalesce(p_dna, dna)
    end
   where id = j.id returning * into j;
  return j;
end;
$$;
