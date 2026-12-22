-- Sahabat DesaPay: globally controlled AI chat and per-user daily quotas.
create table if not exists public.ai_chat_config (
  id boolean primary key default true check (id),
  enabled boolean not null default true,
  daily_limit integer not null default 20 check (daily_limit between 0 and 500),
  max_context_messages integer not null default 6 check (max_context_messages between 1 and 12),
  max_output_tokens integer not null default 180 check (max_output_tokens between 32 and 1024),
  default_tone text not null default 'santai' check (default_tone in ('santai','seimbang','solutif')),
  maintenance_message text not null default 'Sahabat DesaPay sedang istirahat sebentar. Coba lagi nanti ya.',
  updated_at timestamptz not null default now()
);
insert into public.ai_chat_config (id) values (true) on conflict (id) do nothing;

create table if not exists public.ai_chat_quotas (
  user_id text not null,
  quota_date date not null,
  used_count integer not null default 0 check (used_count >= 0),
  input_tokens_est integer not null default 0 check (input_tokens_est >= 0),
  output_tokens_est integer not null default 0 check (output_tokens_est >= 0),
  updated_at timestamptz not null default now(),
  primary key (user_id, quota_date)
);

alter table public.ai_chat_config enable row level security;
alter table public.ai_chat_quotas enable row level security;
revoke all on public.ai_chat_config from anon, authenticated;
revoke all on public.ai_chat_quotas from anon, authenticated;
grant select on public.ai_chat_config to anon, authenticated;
grant select on public.ai_chat_quotas to anon, authenticated;
drop policy if exists "Firebase users can read Sahabat config" on public.ai_chat_config;
create policy "Firebase users can read Sahabat config"
on public.ai_chat_config for select to anon, authenticated
using (
  auth.jwt() ->> 'iss' = 'https://securetoken.google.com/desapay-9918f'
  and auth.jwt() ->> 'aud' = 'desapay-9918f'
  and nullif(auth.jwt() ->> 'sub', '') is not null
);
drop policy if exists "Firebase users can read own Sahabat quota" on public.ai_chat_quotas;
create policy "Firebase users can read own Sahabat quota"
on public.ai_chat_quotas for select to anon, authenticated
using (
  auth.jwt() ->> 'iss' = 'https://securetoken.google.com/desapay-9918f'
  and auth.jwt() ->> 'aud' = 'desapay-9918f'
  and user_id = auth.jwt() ->> 'sub'
);

create or replace function public.consume_ai_chat_quota(
  p_user_id text,
  p_daily_limit integer,
  p_input_tokens_est integer default 0
) returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_date date := (now() at time zone 'Asia/Jakarta')::date;
  v_used integer;
  v_allowed boolean := false;
  v_input integer;
begin
  if p_user_id is null or length(p_user_id) < 1 or length(p_user_id) > 128
     or p_daily_limit < 0 or p_daily_limit > 500 then
    raise exception 'invalid_quota_arguments';
  end if;
  if p_daily_limit = 0 then
    select q.used_count, q.input_tokens_est into v_used, v_input from public.ai_chat_quotas q
      where q.user_id = p_user_id and q.quota_date = v_date;
    return jsonb_build_object('allowed', false, 'used_count', coalesce(v_used,0), 'remaining', 0, 'quota_date', v_date, 'input_tokens_est', coalesce(v_input,0));
  end if;
  insert into public.ai_chat_quotas(user_id, quota_date, used_count, input_tokens_est)
  values (p_user_id, v_date, 1, greatest(0, least(coalesce(p_input_tokens_est,0), 1000000)))
  on conflict (user_id, quota_date) do update
    set used_count = public.ai_chat_quotas.used_count + 1,
        input_tokens_est = public.ai_chat_quotas.input_tokens_est + greatest(0, least(coalesce(p_input_tokens_est,0), 1000000)),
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
    'allowed', v_allowed, 'used_count', coalesce(v_used,0),
    'remaining', greatest(0, p_daily_limit - coalesce(v_used,0)),
    'quota_date', v_date, 'input_tokens_est', coalesce(v_input,0)
  );
end;
$$;
revoke all on function public.consume_ai_chat_quota(text, integer, integer) from public, anon, authenticated;
grant execute on function public.consume_ai_chat_quota(text, integer, integer) to service_role;

create or replace function public.record_ai_chat_output_usage(
  p_user_id text, p_output_tokens_est integer
) returns void
language sql
security definer
set search_path = ''
as $$
  update public.ai_chat_quotas
  set output_tokens_est = output_tokens_est + greatest(0, least(coalesce(p_output_tokens_est,0),1000000)),
      updated_at = now()
  where user_id = p_user_id and quota_date = (now() at time zone 'Asia/Jakarta')::date;
$$;
revoke all on function public.record_ai_chat_output_usage(text, integer) from public, anon, authenticated;
grant execute on function public.record_ai_chat_output_usage(text, integer) to service_role;
