-- Fase 6: Sahabat DesaPay Pay-as-You-Go, Model Tiers & Agent Mode
-- Extends ai_chat_config for admin-configurable free length and paid tiers,
-- adds ai_usage_ledger & ai_user_preferences, and atomic hold/settle/refund RPCs.

alter table public.ai_chat_config
  add column if not exists free_max_output_tokens integer not null default 1024
    check (free_max_output_tokens between 64 and 4096),
  add column if not exists paid_max_output_tokens integer not null default 4096
    check (paid_max_output_tokens between 256 and 8192),
  add column if not exists default_daily_spend_limit_rp bigint not null default 5000
    check (default_daily_spend_limit_rp >= 0),
  add column if not exists tiers jsonb not null default '[
    {
      "id": "gratis",
      "label": "Gratis",
      "description": "Teman curhat & obrolan harian ringan (kuota harian, panjang bisa diatur admin)",
      "paid": false,
      "agent_mode": false,
      "pricing_mode": "free",
      "flat_price_rp": 0,
      "min_charge_rp": 0,
      "rate_per_1k_tokens_rp": 0,
      "hold_rp": 0,
      "models": [
        {"id": "gemma-4-26b-a4b-it", "label": "Sahabat Ringan"},
        {"id": "gemini-3.1-flash-lite", "label": "Sahabat Cepat"}
      ]
    },
    {
      "id": "hemat",
      "label": "Hemat",
      "description": "Jawaban panjang & riset ringan dengan biaya terjangkau",
      "paid": true,
      "agent_mode": false,
      "pricing_mode": "metered",
      "flat_price_rp": 50,
      "min_charge_rp": 25,
      "rate_per_1k_tokens_rp": 40,
      "hold_rp": 500,
      "models": [
        {"id": "gemini-3.1-flash-lite", "label": "Nusa Lite"},
        {"id": "gemini-3.5-flash-lite", "label": "Nusa Swift"}
      ]
    },
    {
      "id": "sedang",
      "label": "Sedang",
      "description": "Analisa menengah, penulisan rapi, dan tanya jawab mendalam",
      "paid": true,
      "agent_mode": false,
      "pricing_mode": "metered",
      "flat_price_rp": 150,
      "min_charge_rp": 75,
      "rate_per_1k_tokens_rp": 120,
      "hold_rp": 1500,
      "models": [
        {"id": "gemini-2.5-flash", "label": "Nusa Cerdas"}
      ]
    },
    {
      "id": "pro",
      "label": "Pro Agent",
      "description": "Mode Agent & Coding dengan mesin penalaran tingkat tinggi",
      "paid": true,
      "agent_mode": true,
      "pricing_mode": "metered",
      "flat_price_rp": 500,
      "min_charge_rp": 250,
      "rate_per_1k_tokens_rp": 450,
      "hold_rp": 5000,
      "models": [
        {"id": "gemini-2.5-flash", "label": "Nusa Agent"}
      ]
    }
  ]'::jsonb;

create table if not exists public.ai_user_preferences (
  user_id text primary key,
  daily_spend_limit_rp bigint not null default 5000 check (daily_spend_limit_rp >= 0),
  updated_at timestamptz not null default now()
);

alter table public.ai_user_preferences enable row level security;
revoke all on public.ai_user_preferences from anon, authenticated;
grant select on public.ai_user_preferences to anon, authenticated;
drop policy if exists "Firebase users can read own AI preferences" on public.ai_user_preferences;
create policy "Firebase users can read own AI preferences"
on public.ai_user_preferences for select to anon, authenticated
using (
  (select auth.jwt()) ->> 'iss' = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt()) ->> 'aud' = 'desapay-9918f'
  and user_id = (select auth.jwt()) ->> 'sub'
);

create table if not exists public.ai_usage_ledger (
  id uuid primary key default gen_random_uuid(),
  ref_id text not null,
  user_id text not null,
  tier text not null default 'gratis',
  model text not null default '',
  is_agent_mode boolean not null default false,
  pricing_mode text not null default 'free' check (pricing_mode in ('free','flat','metered')),
  input_tokens integer not null default 0 check (input_tokens >= 0),
  output_tokens integer not null default 0 check (output_tokens >= 0),
  hold_amount_rp bigint not null default 0 check (hold_amount_rp >= 0),
  amount_rp bigint not null default 0 check (amount_rp >= 0),
  balance_after bigint,
  status text not null default 'held' check (status in ('held','settled','refunded','free')),
  meta jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  settled_at timestamptz
);

create index if not exists idx_ai_usage_ledger_user_created
  on public.ai_usage_ledger (user_id, created_at desc);

create index if not exists idx_ai_usage_ledger_user_held
  on public.ai_usage_ledger (user_id) where status = 'held';

create index if not exists idx_ai_usage_ledger_user_settled
  on public.ai_usage_ledger (user_id, settled_at desc) where status = 'settled';

create unique index if not exists uq_ai_usage_ledger_user_ref
  on public.ai_usage_ledger (user_id, ref_id);

-- Explicit server-only privileges used by the Firebase-authenticated Edge Functions.
grant usage on schema public to service_role;
grant select, update on public.accounts to service_role;
grant insert on public.wallet_ledger to service_role;
grant select, update on public.ai_chat_config to service_role;
grant select, insert, update on public.ai_user_preferences, public.ai_usage_ledger to service_role;

alter table public.ai_usage_ledger enable row level security;
revoke all on public.ai_usage_ledger from anon, authenticated;
grant select on public.ai_usage_ledger to anon, authenticated;
drop policy if exists "Firebase users can read own AI usage ledger" on public.ai_usage_ledger;
create policy "Firebase users can read own AI usage ledger"
on public.ai_usage_ledger for select to anon, authenticated
using (
  (select auth.jwt()) ->> 'iss' = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt()) ->> 'aud' = 'desapay-9918f'
  and user_id = (select auth.jwt()) ->> 'sub'
);

-- Atomic HOLD before calling paid LLM.
create or replace function public.hold_ai_usage(
  p_user_id text,
  p_ref_id text,
  p_hold_rp bigint,
  p_tier text,
  p_model text,
  p_is_agent_mode boolean default false,
  p_meta jsonb default '{}'::jsonb
) returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_existing public.ai_usage_ledger%rowtype;
  v_account public.accounts%rowtype;
  v_limit bigint;
  v_spent_today bigint := 0;
  v_today_start timestamptz := ((now() at time zone 'Asia/Jakarta')::date)::timestamp at time zone 'Asia/Jakarta';
begin
  if p_user_id is null or length(p_user_id) < 1 or length(p_user_id) > 128
     or p_ref_id is null or length(p_ref_id) < 4 or length(p_ref_id) > 128
     or p_hold_rp is null or p_hold_rp < 0 then
    raise exception 'invalid_ai_hold_arguments';
  end if;

  -- Idempotency check
  select * into v_existing from public.ai_usage_ledger where ref_id = p_ref_id and user_id = p_user_id;
  if found then
    if v_existing.hold_amount_rp <> p_hold_rp
       or v_existing.tier <> p_tier
       or v_existing.model <> p_model
       or v_existing.is_agent_mode <> coalesce(p_is_agent_mode, false) then
      return jsonb_build_object('ok', false, 'error', 'ai_idempotency_conflict');
    end if;
    return jsonb_build_object(
      'ok', v_existing.status in ('held','settled'),
      'status', v_existing.status,
      'ref_id', v_existing.ref_id,
      'hold_amount_rp', v_existing.hold_amount_rp,
      'amount_rp', v_existing.amount_rp,
      'balance_after', v_existing.balance_after
    );
  end if;

  select coalesce(
    (select daily_spend_limit_rp from public.ai_user_preferences where user_id = p_user_id),
    (select default_daily_spend_limit_rp from public.ai_chat_config where id = true),
    5000
  ) into v_limit;

  -- Serialize all holds for this account before checking its daily spend.
  select * into v_account from public.accounts where user_id = p_user_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'account_not_found', 'available_balance', 0);
  end if;

  -- Recheck after acquiring the account lock to make duplicate concurrent requests idempotent.
  select * into v_existing
  from public.ai_usage_ledger
  where ref_id = p_ref_id and user_id = p_user_id;
  if found then
    if v_existing.hold_amount_rp <> p_hold_rp
       or v_existing.tier <> p_tier
       or v_existing.model <> p_model
       or v_existing.is_agent_mode <> coalesce(p_is_agent_mode, false) then
      return jsonb_build_object('ok', false, 'error', 'ai_idempotency_conflict');
    end if;
    return jsonb_build_object(
      'ok', v_existing.status in ('held','settled'),
      'status', v_existing.status,
      'ref_id', v_existing.ref_id,
      'hold_amount_rp', v_existing.hold_amount_rp,
      'amount_rp', v_existing.amount_rp,
      'balance_after', v_existing.balance_after
    );
  end if;

  -- Held reservations count against the daily limit immediately.
  select coalesce(sum(
    case when status = 'held' then hold_amount_rp
         when status = 'settled' then amount_rp
         else 0 end
  ), 0) into v_spent_today
  from public.ai_usage_ledger
  where user_id = p_user_id
    and (
      status = 'held'
      or (status = 'settled' and settled_at >= v_today_start)
    );

  if v_limit = 0 or (v_spent_today + p_hold_rp) > v_limit then
    return jsonb_build_object(
      'ok', false,
      'error', 'daily_spend_limit_exceeded',
      'daily_spent_rp', v_spent_today,
      'daily_limit_rp', v_limit
    );
  end if;

  if (v_account.ledger_balance - v_account.reserved_balance) < p_hold_rp then
    return jsonb_build_object(
      'ok', false,
      'error', 'insufficient_balance',
      'available_balance', coalesce(v_account.ledger_balance - v_account.reserved_balance, 0)
    );
  end if;

  update public.accounts
    set reserved_balance = reserved_balance + p_hold_rp,
        version = version + 1,
        updated_at = now()
  where user_id = p_user_id;

  insert into public.ai_usage_ledger(
    ref_id, user_id, tier, model, is_agent_mode, pricing_mode,
    hold_amount_rp, amount_rp, balance_after, status, meta
  ) values (
    p_ref_id, p_user_id, p_tier, p_model, coalesce(p_is_agent_mode, false), 'metered',
    p_hold_rp, 0, v_account.ledger_balance - v_account.reserved_balance - p_hold_rp, 'held', coalesce(p_meta, '{}'::jsonb)
  );

  return jsonb_build_object(
    'ok', true,
    'status', 'held',
    'ref_id', p_ref_id,
    'hold_amount_rp', p_hold_rp,
    'available_after_hold', v_account.ledger_balance - v_account.reserved_balance - p_hold_rp,
    'daily_spent_rp', v_spent_today,
    'daily_limit_rp', v_limit
  );
end;
$$;
revoke all on function public.hold_ai_usage(text, text, bigint, text, text, boolean, jsonb) from public, anon, authenticated;
grant execute on function public.hold_ai_usage(text, text, bigint, text, text, boolean, jsonb) to service_role;

-- Atomic SETTLE after paid LLM completes successfully.
create or replace function public.settle_ai_usage(
  p_user_id text,
  p_ref_id text,
  p_amount_rp bigint,
  p_input_tokens integer default 0,
  p_output_tokens integer default 0,
  p_pricing_mode text default 'metered',
  p_meta jsonb default '{}'::jsonb
) returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_row public.ai_usage_ledger%rowtype;
  v_account public.accounts%rowtype;
  v_charge bigint;
  v_new_balance bigint;
begin
  select * into v_row from public.ai_usage_ledger
  where ref_id = p_ref_id and user_id = p_user_id for update;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'ai_usage_ref_not_found');
  end if;

  if v_row.status = 'settled' then
    return jsonb_build_object(
      'ok', true,
      'status', 'settled',
      'amount_rp', v_row.amount_rp,
      'balance_after', v_row.balance_after
    );
  end if;

  if v_row.status <> 'held' then
    return jsonb_build_object('ok', false, 'error', 'ai_usage_invalid_status', 'status', v_row.status);
  end if;

  select * into v_account from public.accounts where user_id = p_user_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'account_not_found');
  end if;

  -- Fail closed rather than charging beyond this request's reservation.
  if p_amount_rp is null or p_amount_rp < 0 or p_amount_rp > v_row.hold_amount_rp then
    return jsonb_build_object(
      'ok', false,
      'error', 'ai_charge_exceeds_hold',
      'hold_amount_rp', v_row.hold_amount_rp,
      'requested_amount_rp', p_amount_rp
    );
  end if;
  if p_amount_rp > v_account.ledger_balance then
    return jsonb_build_object('ok', false, 'error', 'ai_charge_exceeds_balance');
  end if;
  v_charge := p_amount_rp;

  update public.accounts
    set ledger_balance = ledger_balance - v_charge,
        reserved_balance = greatest(0, reserved_balance - v_row.hold_amount_rp),
        version = version + 1,
        updated_at = now()
  where user_id = p_user_id
  returning (ledger_balance - reserved_balance) into v_new_balance;

  if v_charge > 0 then
    insert into public.wallet_ledger (
      user_id, amount, entry_type, reference_type, reference_id,
      idempotency_key, metadata
    ) values (
      p_user_id,
      -v_charge,
      'ai_chat_charge',
      'ai_usage',
      p_ref_id,
      'ai_usage:' || p_user_id || ':' || p_ref_id,
      jsonb_build_object(
        'tier', v_row.tier,
        'model', v_row.model,
        'input_tokens', greatest(0, coalesce(p_input_tokens, 0)),
        'output_tokens', greatest(0, coalesce(p_output_tokens, 0)),
        'pricing_mode', case when p_pricing_mode in ('flat','metered','free') then p_pricing_mode else 'metered' end
      )
    );
  end if;

  update public.ai_usage_ledger
    set status = 'settled',
        amount_rp = v_charge,
        input_tokens = greatest(0, coalesce(p_input_tokens, 0)),
        output_tokens = greatest(0, coalesce(p_output_tokens, 0)),
        pricing_mode = case when p_pricing_mode in ('flat','metered','free') then p_pricing_mode else 'metered' end,
        balance_after = v_new_balance,
        meta = coalesce(meta, '{}'::jsonb) || coalesce(p_meta, '{}'::jsonb),
        settled_at = now()
  where id = v_row.id;

  return jsonb_build_object(
    'ok', true,
    'status', 'settled',
    'ref_id', p_ref_id,
    'amount_rp', v_charge,
    'balance_after', v_new_balance
  );
end;
$$;
revoke all on function public.settle_ai_usage(text, text, bigint, integer, integer, text, jsonb) from public, anon, authenticated;
grant execute on function public.settle_ai_usage(text, text, bigint, integer, integer, text, jsonb) to service_role;

-- Atomic REFUND / release hold when LLM fails or aborts.
create or replace function public.refund_ai_usage(
  p_user_id text,
  p_ref_id text,
  p_reason text default 'llm_failed'
) returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_row public.ai_usage_ledger%rowtype;
begin
  select * into v_row from public.ai_usage_ledger
  where ref_id = p_ref_id and user_id = p_user_id for update;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'ai_usage_ref_not_found');
  end if;

  if v_row.status = 'refunded' then
    return jsonb_build_object('ok', true, 'status', 'refunded', 'ref_id', p_ref_id);
  end if;

  if v_row.status <> 'held' then
    return jsonb_build_object('ok', false, 'error', 'ai_usage_invalid_status', 'status', v_row.status);
  end if;

  update public.accounts
    set reserved_balance = greatest(0, reserved_balance - v_row.hold_amount_rp),
        version = version + 1,
        updated_at = now()
  where user_id = p_user_id;

  update public.ai_usage_ledger
    set status = 'refunded',
        amount_rp = 0,
        meta = coalesce(meta, '{}'::jsonb) || jsonb_build_object('refund_reason', coalesce(p_reason, 'llm_failed')),
        settled_at = now()
  where id = v_row.id;

  return jsonb_build_object('ok', true, 'status', 'refunded', 'ref_id', p_ref_id);
end;
$$;
revoke all on function public.refund_ai_usage(text, text, text) from public, anon, authenticated;
grant execute on function public.refund_ai_usage(text, text, text) to service_role;
