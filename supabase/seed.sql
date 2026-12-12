-- Local development only. `supabase db reset` runs this file; it is never deployed.

-- Sign-in codes are kept here instead of being sent, so any number can sign in locally:
--   select * from private.dev_sms_outbox order by at desc;
create table private.dev_sms_outbox (
  phone  text not null,
  otp    text not null,
  at     timestamptz not null default now()
);

create function private.dev_send_sms(event jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into private.dev_sms_outbox (phone, otp)
  values (event #>> '{user,phone}', event #>> '{sms,otp}');
  return '{}'::jsonb;
end;
$$;

grant usage on schema private to supabase_auth_admin;
grant execute on function private.dev_send_sms(jsonb) to supabase_auth_admin;
revoke execute on function private.dev_send_sms(jsonb) from public, anon, authenticated;
