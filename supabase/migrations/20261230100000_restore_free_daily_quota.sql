-- Atomic daily message quota for free Sahabat requests.
-- The Edge Functions call this using the service role; clients cannot invoke it.
create or replace function public.consume_ai_chat_quota(
  p_user_id text,
  p_daily_limit integer default 15
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_limit integer := greatest(1, least(coalesce(p_daily_limit, 15), 500));
  v_used integer;
  v_allowed boolean := false;
begin
  if coalesce(trim(p_user_id), '') = '' then
    raise exception 'p_user_id_required';
  end if;

  insert into public.ai_chat_quotas as q (
    user_id, quota_date, used_count, updated_at
  )
  values (
    p_user_id, (now() at time zone 'Asia/Jakarta')::date, 1, now()
  )
  on conflict (user_id, quota_date)
  do update set
    used_count = q.used_count + 1,
    updated_at = now()
  where q.used_count < v_limit
  returning used_count into v_used;
  v_allowed := v_used is not null;

  if v_used is null then
    select q.used_count into v_used
    from public.ai_chat_quotas as q
    where q.user_id = p_user_id
      and q.quota_date = (now() at time zone 'Asia/Jakarta')::date;
  end if;

  return jsonb_build_object(
    'ok', v_allowed,
    'used_count', coalesce(v_used, 0),
    'remaining', greatest(v_limit - coalesce(v_used, 0), 0),
    'daily_limit', v_limit
  );
end;
$$;

revoke all on function public.consume_ai_chat_quota(text, integer) from public, anon, authenticated;
grant execute on function public.consume_ai_chat_quota(text, integer) to service_role;
