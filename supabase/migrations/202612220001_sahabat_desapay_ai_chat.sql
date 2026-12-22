-- Sahabat DesaPay AI chat configuration and atomic daily quotas.
create table if not exists public.ai_chat_config (
  singleton boolean primary key default true check (singleton),
  enabled boolean not null default true,
  daily_limit integer not null default 20 check (daily_limit between 0 and 500),
  max_context_messages integer not null default 6 check (max_context_messages between 1 and 12),
  max_output_tokens integer not null default 180 check (max_output_tokens between 32 and 2048),
  default_tone text not null default 'santai' check (default_tone in ('santai','seimbang','solutif')),
  maintenance_message text not null default 'Sahabat DesaPay sedang istirahat sebentar. Coba lagi nanti ya.',
  updated_at timestamptz not null default now()
);
insert into public.ai_chat_config(singleton) values (true) on conflict (singleton) do nothing;

create table if not exists public.ai_chat_quotas (
  user_id text not null check (length(user_id) between 1 and 128),
  quota_date date not null,
  used_count integer not null default 0 check (used_count >= 0),
  input_tokens_est bigint not null default 0 check (input_tokens_est >= 0),
  output_tokens_est bigint not null default 0 check (output_tokens_est >= 0),
  updated_at timestamptz not null default now(),
  primary key(user_id, quota_date)
);

alter table public.ai_chat_config enable row level security;
alter table public.ai_chat_quotas enable row level security;
revoke all on public.ai_chat_config, public.ai_chat_quotas from public;
revoke all on public.ai_chat_config, public.ai_chat_quotas from anon, authenticated;
grant select on public.ai_chat_config to anon, authenticated;
grant select on public.ai_chat_quotas to anon, authenticated;

drop policy if exists ai_chat_config_firebase_read on public.ai_chat_config;
create policy ai_chat_config_firebase_read on public.ai_chat_config
for select to anon, authenticated
using (
  (select auth.jwt()->>'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt()->>'aud') = 'desapay-9918f'
  and nullif((select auth.jwt()->>'sub'), '') is not null
);

drop policy if exists ai_chat_quotas_firebase_read_own on public.ai_chat_quotas;
create policy ai_chat_quotas_firebase_read_own on public.ai_chat_quotas
for select to anon, authenticated
using (
  (select auth.jwt()->>'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt()->>'aud') = 'desapay-9918f'
  and (select auth.jwt()->>'sub') = user_id
);

create or replace function public.consume_ai_chat_quota(
  p_user_id text,
  p_input_tokens_est bigint default 0
)
returns table(allowed boolean, used_count integer, daily_limit integer, remaining integer, quota_date date)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_date date := (now() at time zone 'Asia/Jakarta')::date;
  v_limit integer;
  v_used integer;
begin
  if p_user_id is null or length(p_user_id) < 1 or length(p_user_id) > 128 then
    raise exception 'invalid_user_id';
  end if;
  select c.daily_limit into v_limit from public.ai_chat_config c where c.singleton = true;
  v_limit := coalesce(v_limit, 20);
  insert into public.ai_chat_quotas(user_id, quota_date, used_count, input_tokens_est)
  values (p_user_id, v_date, 1, greatest(0, coalesce(p_input_tokens_est,0)))
  on conflict (user_id, quota_date) do update
    set used_count = public.ai_chat_quotas.used_count + 1,
        input_tokens_est = public.ai_chat_quotas.input_tokens_est + greatest(0, coalesce(p_input_tokens_est,0)),
        updated_at = now()
    where public.ai_chat_quotas.used_count < v_limit
  returning public.ai_chat_quotas.used_count into v_used;

  if v_used is not null then
    return query select true, v_used, v_limit, greatest(0, v_limit-v_used), v_date;
  else
    select q.used_count into v_used from public.ai_chat_quotas q
      where q.user_id=p_user_id and q.quota_date=v_date;
    return query select false, coalesce(v_used,0), v_limit, greatest(0,v_limit-coalesce(v_used,0)), v_date;
  end if;
end;
$$;

create or replace function public.record_ai_chat_output_usage(
  p_user_id text,
  p_output_tokens_est bigint
)
returns void
language sql
security definer
set search_path = public, pg_temp
as $$
  update public.ai_chat_quotas
  set output_tokens_est = output_tokens_est + greatest(0, coalesce(p_output_tokens_est,0)),
      updated_at = now()
  where user_id = p_user_id
    and quota_date = (now() at time zone 'Asia/Jakarta')::date;
$$;

revoke all on function public.consume_ai_chat_quota(text,bigint) from public, anon, authenticated;
revoke all on function public.record_ai_chat_output_usage(text,bigint) from public, anon, authenticated;
grant execute on function public.consume_ai_chat_quota(text,bigint) to service_role;
grant execute on function public.record_ai_chat_output_usage(text,bigint) to service_role;
