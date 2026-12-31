-- Make Supabase the only wallet authority and complete the withdrawal lifecycle.
-- REQUESTED -> APPROVED -> PAID; REQUESTED/APPROVED -> REJECTED.
-- All account and ledger changes are serialized in this RPC transaction.

alter table public.withdrawal_requests
  add column if not exists transfer_proof_url text,
  add column if not exists transfer_reference text;

create table if not exists public.wallet_admin_audit_logs (
  id uuid primary key default gen_random_uuid(),
  action text not null,
  actor_uid text not null,
  actor_role text not null,
  target_uid text not null,
  resource_id text not null,
  idempotency_key text not null,
  request_hash text not null check (request_hash ~ '^[a-f0-9]{64}$'),
  amount bigint,
  before_balance bigint,
  after_balance bigint,
  reason text not null default '',
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create unique index if not exists wallet_admin_audit_logs_action_actor_key_uidx
  on public.wallet_admin_audit_logs(action, actor_uid, idempotency_key);

alter table public.wallet_admin_audit_logs enable row level security;
revoke all on public.wallet_admin_audit_logs from anon, authenticated;
grant all on public.wallet_admin_audit_logs to service_role;

-- Remove the older resolver that incorrectly allowed PAID from REQUESTED
-- and therefore could not settle a request after it was APPROVED.
drop function if exists public.resolve_withdrawal(uuid, text, text, text, text);
drop function if exists public.review_wallet_withdrawal(uuid, text, text, text, text, text, text);
drop function if exists public.review_wallet_withdrawal(uuid, text, text, text, text, text, text, text, text);

create function public.review_wallet_withdrawal(
  p_withdrawal_id uuid,
  p_action text,
  p_actor_uid text,
  p_actor_role text,
  p_idempotency_key text,
  p_request_hash text,
  p_reason text default '',
  p_transfer_proof_url text default null,
  p_transfer_reference text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_request public.withdrawal_requests%rowtype;
  v_account public.accounts%rowtype;
  v_existing public.wallet_admin_audit_logs%rowtype;
  v_target text;
  v_reserved bigint;
  v_proof_url text := nullif(btrim(coalesce(p_transfer_proof_url, '')), '');
  v_proof_ref text := nullif(btrim(coalesce(p_transfer_reference, '')), '');
begin
  if p_withdrawal_id is null
    or p_action is null or p_action not in ('APPROVE', 'REJECT', 'PAID')
    or p_actor_uid is null or length(p_actor_uid) not between 1 and 128
    or p_actor_role is null or p_actor_role not in ('finance', 'super_admin')
    or p_idempotency_key is null
    or length(p_idempotency_key) not between 16 and 128
    or p_idempotency_key !~ '^[A-Za-z0-9_-]+$'
    or p_request_hash is null or p_request_hash !~ '^[a-f0-9]{64}$'
    or length(coalesce(p_reason, '')) > 500 then
    raise exception 'invalid_withdrawal_transition' using errcode = '22023';
  end if;

  if p_action in ('APPROVE', 'PAID')
    and v_proof_url is null and v_proof_ref is null then
    raise exception 'transfer_proof_required' using errcode = '22023';
  end if;
  if v_proof_url is not null
    and (length(v_proof_url) > 500 or v_proof_url !~* '^https://[^[:space:]]+$') then
    raise exception 'invalid_transfer_proof_url' using errcode = '22023';
  end if;
  if v_proof_ref is not null and length(v_proof_ref) > 128 then
    raise exception 'invalid_transfer_reference' using errcode = '22023';
  end if;

  -- Serialize retries for the same admin idempotency key.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(p_actor_uid || ':' || p_idempotency_key, 0)
  );

  select * into v_existing
  from public.wallet_admin_audit_logs
  where action = 'WITHDRAWAL_TRANSITION'
    and actor_uid = p_actor_uid
    and idempotency_key = p_idempotency_key;

  if found then
    if v_existing.request_hash <> p_request_hash then
      raise exception 'idempotency_conflict' using errcode = '23505';
    end if;
    return jsonb_build_object(
      'success', true,
      'request_id', v_existing.resource_id,
      'status', v_existing.metadata ->> 'status',
      'reservation_released', coalesce((v_existing.metadata ->> 'reservation_released')::boolean, false),
      'debited', coalesce((v_existing.metadata ->> 'debited')::boolean, false),
      'reused', true
    );
  end if;

  select * into v_request
  from public.withdrawal_requests
  where id = p_withdrawal_id
  for update;

  if not found then
    raise exception 'withdrawal_not_found' using errcode = 'P0002';
  end if;

  -- On PAID, retain any evidence already supplied at APPROVED if the admin
  -- provides only the complementary reference or proof field.
  v_proof_url := coalesce(v_proof_url, nullif(btrim(coalesce(v_request.transfer_proof_url, '')), ''));
  v_proof_ref := coalesce(v_proof_ref, nullif(btrim(coalesce(v_request.transfer_reference, '')), ''));

  v_target := p_action;
  if (p_action = 'APPROVE' and v_request.status = 'APPROVED')
    or (p_action = 'REJECT' and v_request.status = 'REJECTED')
    or (p_action = 'PAID' and v_request.status = 'PAID') then
    return jsonb_build_object(
      'success', true, 'request_id', p_withdrawal_id,
      'status', v_request.status, 'reservation_released', p_action in ('REJECT', 'PAID'),
      'debited', p_action = 'PAID', 'reused', true
    );
  end if;

  if p_action = 'APPROVE' and v_request.status <> 'REQUESTED' then
    raise exception 'withdrawal_not_approvable' using errcode = '55000';
  end if;
  if p_action = 'REJECT' and v_request.status not in ('REQUESTED', 'APPROVED') then
    raise exception 'withdrawal_not_rejectable' using errcode = '55000';
  end if;
  if p_action = 'PAID' and v_request.status <> 'APPROVED' then
    raise exception 'withdrawal_not_payable' using errcode = '55000';
  end if;

  select * into v_account
  from public.accounts
  where user_id = v_request.user_id
  for update;

  v_reserved := v_request.amount + v_request.fee_amount;
  if not found or v_account.reserved_balance < v_reserved then
    raise exception 'withdrawal_reservation_inconsistent' using errcode = '55000';
  end if;
  if p_action = 'PAID' and v_account.ledger_balance < v_reserved then
    raise exception 'withdrawal_ledger_balance_inconsistent' using errcode = '55000';
  end if;

  if p_action = 'REJECT' then
    -- Release a reservation whether the request is still REQUESTED or APPROVED.
    update public.accounts
    set reserved_balance = reserved_balance - v_reserved,
        version = version + 1,
        updated_at = now()
    where user_id = v_request.user_id;
  elsif p_action = 'PAID' then
    -- Debit the booked amount and release the reservation atomically.
    update public.accounts
    set ledger_balance = ledger_balance - v_reserved,
        reserved_balance = reserved_balance - v_reserved,
        version = version + 1,
        updated_at = now()
    where user_id = v_request.user_id;

    insert into public.wallet_ledger(
      user_id, amount, entry_type, reference_type, reference_id, idempotency_key, metadata
    ) values (
      v_request.user_id,
      -v_reserved,
      'WITHDRAWAL_PAID',
      'withdrawal',
      p_withdrawal_id::text,
      'withdrawal-paid:' || p_withdrawal_id::text,
      jsonb_build_object(
        'actor_uid', p_actor_uid,
        'actor_role', p_actor_role,
        'fee_amount', v_request.fee_amount,
        'transfer_proof_url', v_proof_url,
        'transfer_reference', v_proof_ref
      )
    );
  end if;

  update public.withdrawal_requests
  set status = case p_action
        when 'APPROVE' then 'APPROVED'
        when 'REJECT' then 'REJECTED'
        else 'PAID'
      end,
      review_note = left(coalesce(p_reason, ''), 500),
      transfer_proof_url = coalesce(v_proof_url, transfer_proof_url),
      transfer_reference = coalesce(v_proof_ref, transfer_reference),
      reviewed_by = case when p_action in ('APPROVE', 'REJECT') then p_actor_uid else reviewed_by end,
      reviewed_at = case when p_action in ('APPROVE', 'REJECT') then now() else reviewed_at end,
      paid_at = case when p_action = 'PAID' then now() else paid_at end,
      updated_at = now()
  where id = p_withdrawal_id;

  insert into public.wallet_admin_audit_logs(
    action, actor_uid, actor_role, target_uid, resource_id,
    idempotency_key, request_hash, amount, reason, metadata
  ) values (
    'WITHDRAWAL_TRANSITION',
    p_actor_uid,
    p_actor_role,
    v_request.user_id,
    p_withdrawal_id::text,
    p_idempotency_key,
    p_request_hash,
    v_request.amount,
    left(coalesce(p_reason, ''), 500),
    jsonb_build_object(
      'before_status', v_request.status,
      'status', case p_action
        when 'APPROVE' then 'APPROVED'
        when 'REJECT' then 'REJECTED'
        else 'PAID'
      end,
      'action', p_action,
      'reservation_released', p_action in ('REJECT', 'PAID'),
      'debited', p_action = 'PAID',
      'transfer_proof_url', v_proof_url,
      'transfer_reference', v_proof_ref
    )
  );

  return jsonb_build_object(
    'success', true,
    'request_id', p_withdrawal_id,
    'status', case p_action
      when 'APPROVE' then 'APPROVED'
      when 'REJECT' then 'REJECTED'
      else 'PAID'
    end,
    'reservation_released', p_action in ('REJECT', 'PAID'),
    'debited', p_action = 'PAID',
    'reused', false
  );
end;
$$;

revoke all on function public.review_wallet_withdrawal(uuid, text, text, text, text, text, text, text, text)
  from public, anon, authenticated;
grant execute on function public.review_wallet_withdrawal(uuid, text, text, text, text, text, text, text, text)
  to service_role;

comment on table public.wallet_admin_audit_logs is
  'Server-side idempotency and audit records for privileged wallet operations.';
comment on column public.withdrawal_requests.transfer_proof_url is
  'HTTPS link to evidence for the approval or completed bank transfer.';
comment on column public.withdrawal_requests.transfer_reference is
  'External bank/payment transfer reference entered by Finance.';
