-- Sahabat DesaPay AI: global admin configuration, daily per-user quota tracking,
-- and atomic quota increment RPC with Firebase JWT RLS (Free Tier friendly).

create table if not exists public.ai_chat_config (
  id text primary key default 'global' check (id = 'global'),
  enabled boolean not null default true,
  daily_limit integer not null default 20 check (daily_limit between 1 and 200),
  max_context_messages integer not null default 6 check (max_context_messages between 2 and 16),
  max_output_tokens integer not null default 180 check (max_output_tokens between 64 and 600),
  default_tone text not null default 'santai' check (default_tone in ('santai', 'seimbang', 'solutif')),
  maintenance_message text not null default 'Sahabat DesaPay sedang istirahat sebentar untuk perawatan. Silakan coba lagi nanti ya.',
  updated_by text,
  updated_at timestamptz not null default now()
);

insert into public.ai_chat_config (id)
values ('global')
on conflict (id) do nothing;

create table if not exists public.ai_chat_quotas (
  user_id text not null,
  quota_date date not null default ((now() at time zone 'Asia/Jakarta')::date),
  used_count integer not null default 0 check (used_count >= 0),
  input_tokens_est integer not null default 0 check (input_tokens_est >= 0),
  output_tokens_est integer not null default 0 check (output_tokens_est >= 0),
  updated_at timestamptz not null default now(),
  primary key (user_id, quota_date)
);

create index if not exists ai_chat_quotas_date_idx
  on public.ai_chat_quotas (quota_date desc);

alter table public.ai_chat_config enable row level security;
alter table public.ai_chat_quotas enable row level security;

-- Authenticated Firebase users may read global feature config (no write access).
drop policy if exists "read global ai chat config" on public.ai_chat_config;
create policy "read global ai chat config"
  on public.ai_chat_config for select to anon, authenticated
  using (
    (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
    and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  );

-- Users may read only their own daily quota row. Writes happen strictly via service_role RPC.
drop policy if exists "read own ai chat quota" on public.ai_chat_quotas;
create policy "read own ai chat quota"
  on public.ai_chat_quotas for select to anon, authenticated
  using (
    (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
    and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
    and user_id = (select auth.jwt() ->> 'sub')
  );

revoke all on public.ai_chat_config from anon, authenticated;
grant select on public.ai_chat_config to anon, authenticated;

revoke all on public.ai_chat_quotas from anon, authenticated;
grant select on public.ai_chat_quotas to anon, authenticated;

-- Atomic quota consumer (Asia/Jakarta daily reset) to prevent parallel spam bypass.
create or replace function public.consume_ai_chat_quota(
  p_user_id text,
  p_daily_limit integer,
  p_in_tokens integer default 0,
  p_out_tokens integer default 0
)
returns table (
  allowed boolean,
  used_count integer,
  remaining integer,
  quota_date date
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_today date := (now() at time zone 'Asia/Jakarta')::date;
  v_used integer;
begin
  if p_user_id is null or char_length(trim(p_user_id)) = 0 then
    return query select false, 0, 0, v_today;
    return;
  end if;

  insert into public.ai_chat_quotas as q (user_id, quota_date, used_count, input_tokens_est, output_tokens_est, updated_at)
  values (p_user_id, v_today, 0, 0, 0, now())
  on conflict (user_id, quota_date) do nothing;

  update public.ai_chat_quotas as q
  set
    used_count = q.used_count + 1,
    input_tokens_est = q.input_tokens_est + greatest(coalesce(p_in_tokens, 0), 0),
    output_tokens_est = q.output_tokens_est + greatest(coalesce(p_out_tokens, 0), 0),
    updated_at = now()
  where q.user_id = p_user_id
    and q.quota_date = v_today
    and q.used_count < greatest(p_daily_limit, 1)
  returning q.used_count into v_used;

  if v_used is null then
    select q.used_count into v_used
    from public.ai_chat_quotas as q
    where q.user_id = p_user_id
      and q.quota_date = v_today;

    return query select false, coalesce(v_used, p_daily_limit), 0, v_today;
    return;
  end if;

  return query select true, v_used, greatest(p_daily_limit - v_used, 0), v_today;
end;
$$;

revoke all on function public.consume_ai_chat_quota(text, integer, integer, integer) from public, anon, authenticated;
grant execute on function public.consume_ai_chat_quota(text, integer, integer, integer) to service_role;
