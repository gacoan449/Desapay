-- A Firebase Messaging token identifies an app installation, not a permanent
-- user account. When the same device signs into another DesaPay account,
-- transfer token ownership to the currently authenticated Firebase UID.
-- This also makes registration idempotent when the token already belongs
-- to the same user.
create or replace function public.register_push_token(
  p_token text,
  p_user_id text,
  p_platform text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_token is null or length(p_token) < 40 or length(p_token) > 4096
     or p_user_id is null or length(p_user_id) < 1 or length(p_user_id) > 128
     or p_platform not in ('android', 'ios') then
    raise exception 'invalid_device_registration';
  end if;

  insert into public.push_tokens(token, user_id, platform, updated_at)
  values (p_token, p_user_id, p_platform, now())
  on conflict (token) do update
    set user_id = excluded.user_id,
        platform = excluded.platform,
        updated_at = now();

  return true;
end;
$$;

revoke all on function public.register_push_token(text, text, text)
  from public, anon, authenticated;
grant execute on function public.register_push_token(text, text, text)
  to service_role;
