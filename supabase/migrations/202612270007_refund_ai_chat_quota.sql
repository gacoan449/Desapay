-- Kembalikan satu kuota bila penyedia AI gagal menjawab.
create or replace function public.refund_ai_chat_quota(p_user_id text, p_quota_date date)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.ai_chat_quotas
     set used_count = greatest(used_count - 1, 0), updated_at = now()
   where user_id = p_user_id and quota_date = p_quota_date;
$$;

revoke all on function public.refund_ai_chat_quota(text, date) from public, anon, authenticated;
grant execute on function public.refund_ai_chat_quota(text, date) to service_role;
