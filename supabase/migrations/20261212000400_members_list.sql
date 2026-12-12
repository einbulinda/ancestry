-- Members of a space, for the members screen. Any active member or guest may list who is in the
-- space and with which role. Names come from the claimed person record; guests have none.
create function public.space_members(p_space uuid)
returns table (user_id uuid, role public.member_role, person_id uuid, display_name text,
               can_approve_guests boolean, is_admin boolean, confirmed_at timestamptz)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if private.role_in(p_space, private.uid()) is null then
    return;
  end if;
  return query
    select m.user_id, m.role, m.person_id,
           coalesce(nullif(trim(concat_ws(' ', p.given_names, p.family_name)), ''), 'Guest'),
           private.can_approve_guest(p_space, m.user_id),
           private.is_space_admin(p_space, m.user_id),
           m.confirmed_at
    from public.memberships m
    left join public.persons p on p.id = m.person_id
    where m.space_id = p_space and m.status = 'active'
    order by m.confirmed_at;
end;
$$;

grant execute on function public.space_members(uuid) to authenticated;
