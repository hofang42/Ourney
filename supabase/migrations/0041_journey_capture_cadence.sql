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
