-- Cancellation can race with acceptance on another device. The UPDATE checks
-- the current relationship under the same row lock as respond_friend_request.
create function public.cancel_friend_request(p_user uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := public._uid();
begin
  if p_user is null or p_user = uid then
    raise exception 'invalid';
  end if;
  update public.friendships set deleted_at = now()
   where user_low = least(uid, p_user) and user_high = greatest(uid, p_user)
     and requested_by = uid and status = 'pending' and deleted_at is null;
end;
$$;

revoke all on function public.cancel_friend_request(uuid) from public, anon;
grant execute on function public.cancel_friend_request(uuid) to authenticated;
