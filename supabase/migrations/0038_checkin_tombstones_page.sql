-- Keyset continuation for mobile sync. The original RPC remains callable
-- by installed clients and delegates to the same visibility rules.
create function public.checkin_tombstones_page(since timestamptz, after_id uuid, lim int)
returns table (id uuid, journey_id uuid, updated_at timestamptz)
language sql stable security definer set search_path = ''
as $$
  select c.id, c.journey_id, c.updated_at
    from public.check_ins c
   where (c.deleted_at is not null or c.moderated_at is not null)
     and c.user_id <> (select auth.uid())
     and private.is_member(c.journey_id)
     and (since is null or c.updated_at > since
          or (c.updated_at = since and (after_id is null or c.id > after_id)))
   order by c.updated_at, c.id
   limit least(greatest(coalesce(lim, 1000), 1), 1000);
$$;

revoke all on function public.checkin_tombstones_page(timestamptz, uuid, int) from public, anon;
grant execute on function public.checkin_tombstones_page(timestamptz, uuid, int) to authenticated;

create or replace function public.checkin_tombstones(since timestamptz default null, lim int default 1000)
returns table (id uuid, journey_id uuid, updated_at timestamptz)
language sql stable security invoker set search_path = ''
as $$
  select * from public.checkin_tombstones_page(since, null, lim);
$$;
