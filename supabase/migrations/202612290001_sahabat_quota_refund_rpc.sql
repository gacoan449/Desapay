-- Restore a single daily quota unit when the upstream AI request fails.
-- The function is intentionally restricted to service_role; clients cannot refund quota.
create or replace function public.refund_ai_chat_quota(
  p_user_id text,
  p_quota_date date
) returns void
language sql
security invoker
set search_path = ''
as $$
  update public.ai_chat_quotas
  set used_count = greatest(0, used_count - 1),
      updated_at = now()
  where user_id = p_user_id
    and quota_date = p_quota_date;
$$;

revoke all on function public.refund_ai_chat_quota(text, date) from public, anon, authenticated;
grant execute on function public.refund_ai_chat_quota(text, date) to service_role;
