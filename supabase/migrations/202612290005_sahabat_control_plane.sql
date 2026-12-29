-- Sahabat DesaPay Control Plane & Plugin Unification (Additive, Idempotent, Zero-Downtime)
-- Token limits remain controlled via Admin Control Plane (ai_chat_config / ai_control_plane_config),
-- while artificial hard limits (prompt chars, context messages, agent steps, daily quota, daily spend)
-- default to NULL (unlimited) unless explicitly set by an Admin.

-- 1. Singleton Control Plane Configuration
create table if not exists public.ai_control_plane_config (
  id boolean primary key default true check (id),
  cache_ttl_seconds integer not null default 30 check (cache_ttl_seconds between 0 and 300),
  free_daily_quota integer check (free_daily_quota is null or free_daily_quota >= 0),
  default_daily_spend_limit_rp bigint check (default_daily_spend_limit_rp is null or default_daily_spend_limit_rp >= 0),
  max_prompt_chars_free integer check (max_prompt_chars_free is null or max_prompt_chars_free >= 100),
  max_prompt_chars_paid integer check (max_prompt_chars_paid is null or max_prompt_chars_paid >= 100),
  context_strategy text not null default 'sliding_token_budget'
    check (context_strategy in ('sliding_token_budget', 'rolling_summary', 'full_history')),
  context_max_messages integer check (context_max_messages is null or context_max_messages >= 1),
  context_max_tokens integer check (context_max_tokens is null or context_max_tokens >= 512),
  agent_max_steps integer check (agent_max_steps is null or agent_max_steps >= 1),
  loop_repeat_threshold integer not null default 3 check (loop_repeat_threshold between 2 and 20),
  allow_client_auto_approve boolean not null default false,
  sse_heartbeat_ms integer not null default 12000 check (sse_heartbeat_ms between 3000 and 60000),
  timeout_budgets jsonb not null default jsonb_build_object(
    'config_ms', 5000,
    'ttft_ms', 25000,
    'model_total_ms', 90000,
    'tool_call_ms', 25000,
    'loop_total_ms', 110000,
    'image_ms', 90000
  ),
  retry_policy jsonb not null default jsonb_build_object(
    'max_retries', 2,
    'base_delay_ms', 400,
    'max_delay_ms', 4000,
    'jitter_ratio', 0.25
  ),
  rate_limit_rpm integer check (rate_limit_rpm is null or rate_limit_rpm >= 1),
  rate_limit_tpm integer check (rate_limit_tpm is null or rate_limit_tpm >= 1000),
  financial_cutoff_enabled boolean not null default false,
  financial_cutoff_start_wib time not null default '23:00',
  financial_cutoff_end_wib time not null default '00:30',
  financial_cutoff_message text not null default 'Transaksi saldo sedang dalam jadwal cut-off 23:00-00:30 WIB. Obrolan gratis tetap tersedia.',
  prompt_templates jsonb not null default '{}'::jsonb,
  config_version bigint not null default 1,
  updated_by text,
  updated_at timestamptz not null default now()
);

insert into public.ai_control_plane_config (id)
values (true)
on conflict (id) do nothing;

-- 2. Model Registry (supports Gemma, Gemini 2.5, Gemini 3.x, etc.)
create table if not exists public.ai_model_registry (
  model_id text primary key,
  provider text not null default 'google_gemini',
  display_label text not null,
  tier_id text,
  priority integer not null default 100,
  enabled boolean not null default true,
  reasoning_mode text not null default 'none'
    check (reasoning_mode in ('none', 'thinking_level', 'thinking_budget')),
  supports_tools boolean not null default false,
  supports_stream boolean not null default true,
  supports_vision boolean not null default false,
  max_output_tokens_cap integer check (max_output_tokens_cap is null or max_output_tokens_cap >= 64),
  timeout_ms integer check (timeout_ms is null or timeout_ms >= 1000),
  rate_per_1k_input_rp numeric,
  rate_per_1k_output_rp numeric,
  metadata jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

create index if not exists idx_ai_model_registry_tier_priority
  on public.ai_model_registry (tier_id, enabled, priority asc);

insert into public.ai_model_registry
  (model_id, provider, display_label, tier_id, priority, enabled, reasoning_mode, supports_tools, supports_stream, supports_vision, max_output_tokens_cap)
values
  ('gemma-4-26b-a4b-it', 'google_gemini', 'Gemma 4 26B (Gratis)', 'gratis', 10, true, 'none', false, true, false, null),
  ('gemini-3.1-flash-lite', 'google_gemini', 'Gemini 3.1 Flash Lite', 'hemat', 20, true, 'thinking_level', true, true, true, null),
  ('gemini-3.5-flash-lite', 'google_gemini', 'Gemini 3.5 Flash Lite', 'plus', 30, true, 'thinking_level', true, true, true, null),
  ('gemini-2.5-flash', 'google_gemini', 'Gemini 2.5 Flash', 'pro', 40, true, 'thinking_budget', true, true, true, null)
on conflict (model_id) do nothing;

-- 3. Provider Health (Circuit Breaker State)
create table if not exists public.ai_provider_health (
  model_id text primary key references public.ai_model_registry(model_id) on delete cascade,
  circuit_state text not null default 'closed'
    check (circuit_state in ('closed', 'open', 'half_open')),
  consecutive_failures integer not null default 0,
  last_error_class text,
  cooldown_until timestamptz,
  ewma_ttft_ms integer,
  last_success_at timestamptz,
  last_failure_at timestamptz,
  updated_at timestamptz not null default now()
);

create index if not exists idx_ai_provider_health_open
  on public.ai_provider_health (cooldown_until)
  where circuit_state <> 'closed';

-- 4. Plugin Registry (Kill-switch & per-plugin timeout/scope policy)
create table if not exists public.plugin_registry (
  provider text primary key,
  display_name text not null,
  enabled boolean not null default true,
  auto_attach_mode text not null default 'intent_or_history'
    check (auto_attach_mode in ('always_when_connected', 'intent_or_history', 'explicit_only')),
  timeout_ms integer not null default 18000 check (timeout_ms between 1000 and 60000),
  required_scopes text[] not null default '{}',
  rate_limit_rpm integer check (rate_limit_rpm is null or rate_limit_rpm >= 1),
  allow_mutations boolean not null default true,
  health_status text not null default 'unknown',
  last_checked_at timestamptz,
  config jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

insert into public.plugin_registry (provider, display_name, enabled, auto_attach_mode, timeout_ms, allow_mutations)
values
  ('github', 'GitHub', true, 'intent_or_history', 18000, true),
  ('google_drive', 'Google Drive', true, 'intent_or_history', 18000, false),
  ('google_calendar', 'Google Calendar', true, 'intent_or_history', 18000, true),
  ('google_gmail', 'Gmail', true, 'intent_or_history', 18000, false),
  ('supabase_user', 'Supabase Connector', true, 'intent_or_history', 20000, true),
  ('web_search', 'Web Search', false, 'explicit_only', 15000, false)
on conflict (provider) do nothing;

-- 5. Widen user_integrations provider constraint & add lease/health columns
do $$
declare
  v_constraint text;
begin
  for v_constraint in
    select conname
    from pg_constraint
    where conrelid = 'public.user_integrations'::regclass
      and contype = 'c'
      and pg_get_constraintdef(oid) ilike '%provider%'
  loop
    execute format('alter table public.user_integrations drop constraint if exists %I', v_constraint);
  end loop;
end $$;

alter table public.user_integrations
  add constraint user_integrations_provider_check
  check (provider in ('github', 'google_drive', 'google_calendar', 'google_gmail', 'supabase_user'));

alter table public.user_integrations
  add column if not exists account_label text,
  add column if not exists token_expires_at timestamptz,
  add column if not exists refresh_lock_until timestamptz,
  add column if not exists refresh_lock_owner text,
  add column if not exists last_error_code text,
  add column if not exists last_health_check_at timestamptz;

-- 6. Unified OAuth States (scoped by provider, atomic delete-returning)
create table if not exists public.oauth_states (
  state_hash text primary key,
  provider text not null,
  user_id text not null,
  verifier_enc text,
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);

create index if not exists idx_oauth_states_expires_at
  on public.oauth_states (expires_at);

-- 7. Lightweight Request Telemetry (no raw prompts/PII/secrets)
create table if not exists public.ai_request_telemetry (
  id uuid primary key default gen_random_uuid(),
  request_id text not null,
  user_hash text not null,
  endpoint text not null,
  tier text,
  primary_model text,
  served_model text,
  fallback_reason text,
  ttft_ms integer,
  total_ms integer,
  tool_timings jsonb not null default '[]'::jsonb,
  status text not null check (status in ('ok', 'partial', 'error', 'cancelled', 'cutoff_blocked')),
  error_code text,
  est_input_tokens integer,
  est_output_tokens integer,
  actual_input_tokens integer,
  actual_output_tokens integer,
  cache_hit boolean not null default false,
  cutoff_active boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists idx_ai_request_telemetry_created_at
  on public.ai_request_telemetry (created_at desc);
create index if not exists idx_ai_request_telemetry_status_created_at
  on public.ai_request_telemetry (status, created_at desc);
create index if not exists idx_ai_request_telemetry_served_model
  on public.ai_request_telemetry (served_model, created_at desc);

-- 8. Zero-Trust RLS & Privileges
alter table public.ai_control_plane_config enable row level security;
alter table public.ai_model_registry enable row level security;
alter table public.ai_provider_health enable row level security;
alter table public.plugin_registry enable row level security;
alter table public.oauth_states enable row level security;
alter table public.ai_request_telemetry enable row level security;

revoke all on public.ai_control_plane_config from public, anon, authenticated;
revoke all on public.ai_model_registry from public, anon, authenticated;
revoke all on public.ai_provider_health from public, anon, authenticated;
revoke all on public.plugin_registry from public, anon, authenticated;
revoke all on public.oauth_states from public, anon, authenticated;
revoke all on public.ai_request_telemetry from public, anon, authenticated;

grant select on public.ai_control_plane_config to authenticated;
grant select on public.ai_model_registry to authenticated;
grant select on public.ai_provider_health to authenticated;
grant select on public.plugin_registry to authenticated;
grant select on public.ai_request_telemetry to authenticated;

do $$
declare
  v_table text;
begin
  for v_table in
    select unnest(array[
      'ai_control_plane_config',
      'ai_model_registry',
      'ai_provider_health',
      'plugin_registry',
      'ai_request_telemetry'
    ])
  loop
    execute format('drop policy if exists %I on public.%I', v_table || '_super_admin_select', v_table);
    execute format($p$
      create policy %I on public.%I
      for select to authenticated
      using (
        (select auth.jwt() ->> 'adminRole') = 'super_admin'
        and (select auth.jwt() -> 'firebase' ->> 'sign_in_second_factor') = 'totp'
        and (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
        and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
      )
    $p$, v_table || '_super_admin_select', v_table);
  end loop;
end $$;

-- 9. Runtime Snapshot & Atomic Helper RPCs (service_role only)
create or replace function public.get_ai_runtime_snapshot()
returns jsonb
language sql
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'control_plane', (select to_jsonb(c) from public.ai_control_plane_config c where c.id = true),
    'chat_config', (select to_jsonb(a) from public.ai_chat_config a where a.id = true),
    'models', coalesce(
      (select jsonb_agg(to_jsonb(m) order by m.priority asc) from public.ai_model_registry m),
      '[]'::jsonb
    ),
    'health', coalesce(
      (select jsonb_agg(to_jsonb(h)) from public.ai_provider_health h),
      '[]'::jsonb
    ),
    'plugins', coalesce(
      (select jsonb_agg(to_jsonb(p) order by p.provider asc) from public.plugin_registry p),
      '[]'::jsonb
    ),
    'fetched_at', now()
  );
$$;

revoke execute on function public.get_ai_runtime_snapshot() from public, anon, authenticated;
grant execute on function public.get_ai_runtime_snapshot() to service_role;

create or replace function public.consume_oauth_state_v2(p_provider text, p_state_hash text)
returns table(user_id text, verifier_enc text)
language sql
security definer
set search_path = ''
as $$
  delete from public.oauth_states
  where provider = p_provider
    and state_hash = p_state_hash
    and expires_at > now()
  returning oauth_states.user_id, oauth_states.verifier_enc;
$$;

revoke execute on function public.consume_oauth_state_v2(text, text) from public, anon, authenticated;
grant execute on function public.consume_oauth_state_v2(text, text) to service_role;

create or replace function public.acquire_oauth_refresh_lease(
  p_user_id text,
  p_provider text,
  p_owner text,
  p_ttl_seconds integer default 30
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_updated integer;
begin
  update public.user_integrations
  set refresh_lock_owner = p_owner,
      refresh_lock_until = now() + make_interval(secs => greatest(5, least(120, coalesce(p_ttl_seconds, 30))))
  where user_id = p_user_id
    and provider = p_provider
    and is_active = true
    and (refresh_lock_until is null or refresh_lock_until < now() or refresh_lock_owner = p_owner);
  get diagnostics v_updated = row_count;
  return v_updated > 0;
end;
$$;

revoke execute on function public.acquire_oauth_refresh_lease(text, text, text, integer) from public, anon, authenticated;
grant execute on function public.acquire_oauth_refresh_lease(text, text, text, integer) to service_role;

create or replace function public.record_model_health_outcome(
  p_model_id text,
  p_ok boolean,
  p_error_class text default null,
  p_ttft_ms integer default null,
  p_cooldown_seconds integer default 60
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.ai_provider_health (
    model_id, circuit_state, consecutive_failures, last_error_class,
    cooldown_until, ewma_ttft_ms, last_success_at, last_failure_at, updated_at
  )
  values (
    p_model_id,
    case when p_ok then 'closed' else 'open' end,
    case when p_ok then 0 else 1 end,
    case when p_ok then null else p_error_class end,
    case when p_ok then null else now() + make_interval(secs => greatest(10, coalesce(p_cooldown_seconds, 60))) end,
    p_ttft_ms,
    case when p_ok then now() else null end,
    case when p_ok then null else now() end,
    now()
  )
  on conflict (model_id) do update set
    consecutive_failures = case when p_ok then 0 else ai_provider_health.consecutive_failures + 1 end,
    circuit_state = case
      when p_ok then 'closed'
      when ai_provider_health.consecutive_failures + 1 >= 3 then 'open'
      else ai_provider_health.circuit_state
    end,
    last_error_class = case when p_ok then null else p_error_class end,
    cooldown_until = case
      when p_ok then null
      when ai_provider_health.consecutive_failures + 1 >= 3
        then now() + make_interval(secs => greatest(10, coalesce(p_cooldown_seconds, 60)))
      else ai_provider_health.cooldown_until
    end,
    ewma_ttft_ms = case
      when p_ttft_ms is null then ai_provider_health.ewma_ttft_ms
      when ai_provider_health.ewma_ttft_ms is null then p_ttft_ms
      else round(ai_provider_health.ewma_ttft_ms * 0.7 + p_ttft_ms * 0.3)::integer
    end,
    last_success_at = case when p_ok then now() else ai_provider_health.last_success_at end,
    last_failure_at = case when p_ok then ai_provider_health.last_failure_at else now() end,
    updated_at = now();
end;
$$;

revoke execute on function public.record_model_health_outcome(text, boolean, text, integer, integer) from public, anon, authenticated;
grant execute on function public.record_model_health_outcome(text, boolean, text, integer, integer) to service_role;

create or replace function public.check_financial_cutoff_window(p_now timestamptz default now())
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cfg record;
  v_time time;
  v_active boolean := false;
begin
  select financial_cutoff_enabled, financial_cutoff_start_wib, financial_cutoff_end_wib, financial_cutoff_message
  into v_cfg
  from public.ai_control_plane_config
  where id = true;

  if not found or not coalesce(v_cfg.financial_cutoff_enabled, false) then
    return jsonb_build_object('active', false, 'message', null);
  end if;

  v_time := (p_now at time zone 'Asia/Jakarta')::time;
  if v_cfg.financial_cutoff_start_wib > v_cfg.financial_cutoff_end_wib then
    v_active := (v_time >= v_cfg.financial_cutoff_start_wib or v_time <= v_cfg.financial_cutoff_end_wib);
  else
    v_active := (v_time between v_cfg.financial_cutoff_start_wib and v_cfg.financial_cutoff_end_wib);
  end if;

  return jsonb_build_object(
    'active', v_active,
    'message', case when v_active then v_cfg.financial_cutoff_message else null end
  );
end;
$$;

revoke execute on function public.check_financial_cutoff_window(timestamptz) from public, anon, authenticated;
grant execute on function public.check_financial_cutoff_window(timestamptz) to service_role;
