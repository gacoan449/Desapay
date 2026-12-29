-- Keep the existing three-argument atomic quota RPC used by Sahabat.
-- The optional token estimate is recorded with the message counter.
create or replace function public.consume_ai_chat_quota(
  p_user_id text,
  p_daily_limit integer,
  p_input_tokens_est integer default 0
)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_date date := (now() at time zone 'Asia/Jakarta')::date;
  v_used integer;
  v_allowed boolean := false;
  v_input integer;
begin
  if p_user_id is null or length(p_user_id) < 1 or length(p_user_id) > 128
     or p_daily_limit < 1 or p_daily_limit > 500 then
    raise exception 'invalid_quota_arguments';
  end if;

  insert into public.ai_chat_quotas(user_id, quota_date, used_count, input_tokens_est)
  values (
    p_user_id, v_date, 1,
    greatest(0, least(coalesce(p_input_tokens_est, 0), 1000000))
  )
  on conflict (user_id, quota_date) do update set
    used_count = public.ai_chat_quotas.used_count + 1,
    input_tokens_est = public.ai_chat_quotas.input_tokens_est
      + greatest(0, least(coalesce(p_input_tokens_est, 0), 1000000)),
    updated_at = now()
  where public.ai_chat_quotas.used_count < p_daily_limit
  returning used_count, input_tokens_est into v_used, v_input;

  if found then
    v_allowed := v_used <= p_daily_limit;
  else
    select q.used_count, q.input_tokens_est into v_used, v_input
    from public.ai_chat_quotas q
    where q.user_id = p_user_id and q.quota_date = v_date;
    v_allowed := false;
  end if;

  return jsonb_build_object(
    'allowed', v_allowed,
    'used_count', coalesce(v_used, 0),
    'remaining', greatest(0, p_daily_limit - coalesce(v_used, 0)),
    'quota_date', v_date,
    'input_tokens_est', coalesce(v_input, 0)
  );
end;
$$;

revoke all on function public.consume_ai_chat_quota(text, integer, integer) from public, anon, authenticated;
grant execute on function public.consume_ai_chat_quota(text, integer, integer) to service_role;
drop function if exists public.consume_ai_chat_quota(text, integer);
