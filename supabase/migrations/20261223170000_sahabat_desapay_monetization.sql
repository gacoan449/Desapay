-- Fase 6: Monetisasi Pay-as-You-Go Sahabat DesaPay (Gratis, Hemat, Sedang, Pro Agent)
-- Idempotent ledger + konfigurasi tier yang bisa diatur dari Admin Dashboard.

create table if not exists public.ai_tier_config (
  tier text primary key check (tier in ('free', 'hemat', 'sedang', 'pro')),
  label text not null,
  description text not null default '',
  provider_model text not null,
  is_agent boolean not null default false,
  enabled boolean not null default true,
  flat_fee_rp integer not null default 0 check (flat_fee_rp >= 0),
  per_1k_input_rp integer not null default 0 check (per_1k_input_rp >= 0),
  per_1k_output_rp integer not null default 0 check (per_1k_output_rp >= 0),
  max_output_tokens integer not null default 2048 check (max_output_tokens between 160 and 8192),
  sort_order integer not null default 0,
  updated_at timestamptz not null default now()
);

insert into public.ai_tier_config
  (tier, label, description, provider_model, is_agent, enabled, flat_fee_rp, per_1k_input_rp, per_1k_output_rp, max_output_tokens, sort_order)
values
  ('free', 'Gratis', 'Curhat & tanya harian, jawaban tetap panjang (kuota admin)', 'gemma-4-26b-a4b-it', false, true, 0, 0, 0, 1024, 1),
  ('hemat', 'Hemat', 'Model cepat & pintar, potong saldo eceran', 'gemini-3.1-flash-lite', false, true, 50, 5, 15, 2048, 2),
  ('sedang', 'Sedang', 'Analisis lebih tajam & dokumen panjang', 'gemini-3.5-flash-lite', false, true, 150, 15, 45, 4096, 3),
  ('pro', 'Pro Agent', 'Mode Agent coding & tugas berat (GPT Astra / Claude Opus / Gemini Carbon)', 'gemini-2.5-pro', true, true, 500, 50, 150, 8192, 4)
on conflict (tier) do nothing;

create table if not exists public.ai_usage_ledger (
  id uuid primary key default gen_random_uuid(),
  ref_id text not null unique,
  user_id text not null,
  tier text not null references public.ai_tier_config(tier),
  model text not null,
  input_tokens integer not null default 0,
  output_tokens integer not null default 0,
  cost_rp integer not null default 0 check (cost_rp >= 0),
  status text not null default 'charged' check (status in ('charged', 'free', 'refunded')),
  created_at timestamptz not null default now()
);

create index if not exists idx_ai_usage_ledger_user_created
  on public.ai_usage_ledger (user_id, created_at desc);

alter table public.ai_tier_config enable row level security;
alter table public.ai_usage_ledger enable row level security;

drop policy if exists ai_tier_config_read_all on public.ai_tier_config;
create policy ai_tier_config_read_all
  on public.ai_tier_config for select
  using (true);

drop policy if exists ai_usage_ledger_owner_read on public.ai_usage_ledger;
create policy ai_usage_ledger_owner_read
  on public.ai_usage_ledger for select
  using (user_id = (auth.jwt() ->> 'sub'));

-- RPC idempotent untuk mencatat pemakaian AI (dan integrasi potong saldo)
create or replace function public.record_ai_usage_billing(
  p_user_id text,
  p_ref_id text,
  p_tier text,
  p_model text,
  p_input_tokens integer,
  p_output_tokens integer,
  p_cost_rp integer
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_existing public.ai_usage_ledger%rowtype;
  v_status text := case when coalesce(p_cost_rp, 0) > 0 then 'charged' else 'free' end;
begin
  select * into v_existing
  from public.ai_usage_ledger
  where ref_id = p_ref_id;

  if found then
    return jsonb_build_object(
      'ok', true,
      'idempotent', true,
      'ref_id', v_existing.ref_id,
      'cost_rp', v_existing.cost_rp,
      'status', v_existing.status
    );
  end if;

  insert into public.ai_usage_ledger
    (ref_id, user_id, tier, model, input_tokens, output_tokens, cost_rp, status)
  values
    (p_ref_id, p_user_id, p_tier, p_model, greatest(0, p_input_tokens), greatest(0, p_output_tokens), greatest(0, p_cost_rp), v_status);

  return jsonb_build_object(
    'ok', true,
    'idempotent', false,
    'ref_id', p_ref_id,
    'cost_rp', greatest(0, p_cost_rp),
    'status', v_status
  );
end;
$$;
