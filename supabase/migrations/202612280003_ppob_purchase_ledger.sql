-- Additive PPOB reservation ledger. Reuses accounts + append-only wallet_ledger.
-- No legacy balance import, Firestore balance write, or production cutover.

create table if not exists public.wallet_provider_transactions (
  id uuid primary key default gen_random_uuid(),
  user_id text not null,
  provider text not null default 'DIGIFLAZZ',
  idempotency_key text not null,
  request_hash text not null check (request_hash ~ '^[a-f0-9]{64}$'),
  ref_id text not null unique,
  sku text not null,
  customer_no text not null,
  product_name text not null default '',
  amount bigint not null check (amount > 0),
  reserved_amount bigint not null check (reserved_amount >= 0),
  status text not null default 'RESERVED'
    check (status in ('RESERVED','SUBMITTING','PENDING_PROVIDER','UNKNOWN','SUCCEEDED','FAILED','REVERSED','MANUAL_REVIEW')),
  debit_applied boolean not null default false,
  reversal_applied boolean not null default false,
  provider_status text,
  provider_reference text,
  provider_message text,
  provider_response jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  completed_at timestamptz,
  unique (user_id, idempotency_key),
  check (not reversal_applied or debit_applied),
  check (status <> 'SUCCEEDED' or debit_applied)
);
create index if not exists wallet_provider_transactions_reconcile_idx
  on public.wallet_provider_transactions(status, updated_at)
  where status in ('SUBMITTING','PENDING_PROVIDER','UNKNOWN','MANUAL_REVIEW');

create table if not exists public.purchase_pin_authorizations (
  token_hash text primary key check (token_hash ~ '^[a-f0-9]{64}$'),
  user_id text not null,
  purpose text not null check (purpose in ('ppob','belanjaku')),
  request_id text not null,
  sku text not null,
  customer_no text not null,
  expires_at timestamptz not null,
  consumed_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists purchase_pin_authorizations_user_idx
  on public.purchase_pin_authorizations(user_id, expires_at);

create table if not exists public.provider_event_inbox (
  id bigint generated always as identity primary key,
  provider text not null,
  transaction_id uuid not null references public.wallet_provider_transactions(id),
  event_id text not null,
  payload_hash text not null check (payload_hash ~ '^[a-f0-9]{64}$'),
  received_at timestamptz not null default now(),
  unique(provider, event_id)
);

alter table public.wallet_provider_transactions enable row level security;
alter table public.purchase_pin_authorizations enable row level security;
alter table public.provider_event_inbox enable row level security;
revoke all on public.wallet_provider_transactions, public.purchase_pin_authorizations,
  public.provider_event_inbox from anon, authenticated;
grant select on public.wallet_provider_transactions to authenticated;
drop policy if exists wallet_provider_transactions_select_own on public.wallet_provider_transactions;
create policy wallet_provider_transactions_select_own
on public.wallet_provider_transactions for select to authenticated
using (
  (select auth.jwt()->>'iss') = 'https://securetoken.google.com/desapay-staging'
  and (select auth.jwt()->>'aud') = 'desapay-staging'
  and (select auth.jwt()->>'sub') = user_id
);

create or replace function public.reserve_ppob_purchase(
  p_user_id text,
  p_idempotency_key text,
  p_request_hash text,
  p_ref_id text,
  p_sku text,
  p_customer_no text,
  p_product_name text,
  p_amount bigint,
  p_authorization_hash text
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_existing public.wallet_provider_transactions%rowtype;
  v_auth public.purchase_pin_authorizations%rowtype;
  v_account public.accounts%rowtype;
  v_tx public.wallet_provider_transactions%rowtype;
begin
  if p_user_id is null or length(p_user_id) not between 1 and 128
    or p_request_hash is null or p_authorization_hash is null
    or p_idempotency_key is null or length(p_idempotency_key) not between 1 and 128
    or p_request_hash !~ '^[a-f0-9]{64}$'
    or p_ref_id !~ '^[A-Za-z0-9_-]{8,180}$'
    or p_sku is null or length(p_sku) not between 1 and 100
    or p_customer_no is null or length(p_customer_no) not between 1 and 100
    or p_amount is null or p_amount <= 0 or p_amount > 100000000
    or p_authorization_hash !~ '^[a-f0-9]{64}$' then
    raise exception 'invalid_ppob_purchase' using errcode = '22023';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(p_user_id || ':' || p_idempotency_key, 0)
  );
  select * into v_existing from public.wallet_provider_transactions
    where user_id=p_user_id and idempotency_key=p_idempotency_key for update;
  if found then
    if v_existing.request_hash <> p_request_hash then
      raise exception 'idempotency_conflict' using errcode = '23505';
    end if;
    return jsonb_build_object(
      'id',v_existing.id,'ref_id',v_existing.ref_id,'status',v_existing.status,
      'amount',v_existing.amount,'debit_applied',v_existing.debit_applied,
      'reused',true,'provider_response',v_existing.provider_response
    );
  end if;

  select * into v_auth from public.purchase_pin_authorizations
    where token_hash=p_authorization_hash for update;
  if not found or v_auth.user_id <> p_user_id or v_auth.purpose <> 'ppob'
    or v_auth.request_id <> p_idempotency_key or v_auth.sku <> p_sku
    or v_auth.customer_no <> p_customer_no or v_auth.expires_at <= now()
    or v_auth.consumed_at is not null then
    raise exception 'pin_authorization_invalid_or_consumed' using errcode = '42501';
  end if;

  select * into v_account from public.accounts where user_id=p_user_id for update;
  if not found then raise exception 'wallet_account_not_found' using errcode = 'P0002'; end if;
  if v_account.account_status <> 'active' then
    raise exception 'wallet_account_not_active' using errcode = '42501';
  end if;
  if v_account.ledger_balance - v_account.reserved_balance < p_amount then
    raise exception 'insufficient_available_balance' using errcode = '22003';
  end if;

  insert into public.wallet_provider_transactions(
    user_id,idempotency_key,request_hash,ref_id,sku,customer_no,product_name,
    amount,reserved_amount,status
  ) values (
    p_user_id,p_idempotency_key,p_request_hash,p_ref_id,p_sku,p_customer_no,
    left(coalesce(p_product_name,''),200),p_amount,p_amount,'RESERVED'
  ) returning * into v_tx;

  update public.accounts set reserved_balance=reserved_balance+p_amount,
    version=version+1,updated_at=now() where user_id=p_user_id;
  update public.purchase_pin_authorizations set consumed_at=now()
    where token_hash=p_authorization_hash and consumed_at is null;
  if not found then raise exception 'pin_authorization_invalid_or_consumed' using errcode = '42501'; end if;

  return jsonb_build_object(
    'id',v_tx.id,'ref_id',v_tx.ref_id,'status',v_tx.status,'amount',v_tx.amount,
    'debit_applied',false,'reused',false,
    'saldoAkhir',v_account.ledger_balance-v_account.reserved_balance-p_amount
  );
end;
$$;

create or replace function public.mark_ppob_submitting(p_transaction_id uuid)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare v_tx public.wallet_provider_transactions%rowtype;
begin
  select * into v_tx from public.wallet_provider_transactions
    where id=p_transaction_id for update;
  if not found then raise exception 'transaction_not_found' using errcode='P0002'; end if;
  if v_tx.status='RESERVED' then
    update public.wallet_provider_transactions set status='SUBMITTING',updated_at=now()
      where id=p_transaction_id returning * into v_tx;
  end if;
  return jsonb_build_object('id',v_tx.id,'status',v_tx.status,'ref_id',v_tx.ref_id);
end;
$$;

create or replace function public.record_ppob_provider_result(
  p_transaction_id uuid,
  p_event_id text,
  p_payload_hash text,
  p_outcome text,
  p_provider_status text default null,
  p_provider_reference text default null,
  p_message text default null,
  p_response jsonb default '{}'::jsonb
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_tx public.wallet_provider_transactions%rowtype;
  v_account public.accounts%rowtype;
  v_inserted bigint;
  v_next_status text;
  v_saldo bigint;
begin
  if p_event_id is null or length(p_event_id) not between 1 and 200
    or p_payload_hash !~ '^[a-f0-9]{64}$'
    or p_outcome not in ('SUCCESS','FAILED','PENDING','UNKNOWN') then
    raise exception 'invalid_provider_event' using errcode='22023';
  end if;
  select * into v_tx from public.wallet_provider_transactions
    where id=p_transaction_id for update;
  if not found then raise exception 'transaction_not_found' using errcode='P0002'; end if;

  insert into public.provider_event_inbox(provider,transaction_id,event_id,payload_hash)
    values(v_tx.provider,p_transaction_id,p_event_id,p_payload_hash)
    on conflict(provider,event_id) do nothing returning id into v_inserted;
  if v_inserted is null then
    return jsonb_build_object('success',true,'duplicate',true,'status',v_tx.status);
  end if;

  if v_tx.status in ('SUCCEEDED','FAILED','REVERSED') then
    return jsonb_build_object('success',true,'ignoredTerminal',true,'status',v_tx.status);
  end if;

  if p_outcome in ('PENDING','UNKNOWN') then
    v_next_status := case when p_outcome='PENDING' then 'PENDING_PROVIDER' else 'UNKNOWN' end;
    update public.wallet_provider_transactions set status=v_next_status,
      provider_status=left(coalesce(p_provider_status,''),80),
      provider_reference=left(coalesce(p_provider_reference,''),180),
      provider_message=left(coalesce(p_message,''),500),
      provider_response=coalesce(p_response,'{}'::jsonb),updated_at=now()
      where id=p_transaction_id;
    return jsonb_build_object('success',true,'status',v_next_status,'reserved',true);
  end if;

  select * into v_account from public.accounts where user_id=v_tx.user_id for update;
  if not found or v_account.reserved_balance < v_tx.reserved_amount then
    update public.wallet_provider_transactions set status='MANUAL_REVIEW',
      provider_status=left(coalesce(p_provider_status,''),80),
      provider_message='wallet_reservation_inconsistent',updated_at=now()
      where id=p_transaction_id;
    return jsonb_build_object('success',false,'status','MANUAL_REVIEW');
  end if;

  if p_outcome='SUCCESS' then
    if v_account.ledger_balance < v_tx.amount then
      update public.wallet_provider_transactions set status='MANUAL_REVIEW',
        provider_message='wallet_balance_below_reserved_amount',updated_at=now()
        where id=p_transaction_id;
      return jsonb_build_object('success',false,'status','MANUAL_REVIEW');
    end if;
    update public.accounts set ledger_balance=ledger_balance-v_tx.amount,
      reserved_balance=reserved_balance-v_tx.reserved_amount,
      version=version+1,updated_at=now() where user_id=v_tx.user_id
      returning ledger_balance into v_saldo;
    insert into public.wallet_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
      values(v_tx.user_id,-v_tx.amount,'PPOB_PURCHASE','provider_transaction',v_tx.id::text,
        'ppob-debit:'||v_tx.id::text,
        jsonb_build_object('provider',v_tx.provider,'ref_id',v_tx.ref_id,'sku',v_tx.sku));
    update public.wallet_provider_transactions set status='SUCCEEDED',debit_applied=true,
      reserved_amount=0,provider_status=left(coalesce(p_provider_status,''),80),
      provider_reference=left(coalesce(p_provider_reference,''),180),
      provider_message=left(coalesce(p_message,''),500),
      provider_response=coalesce(p_response,'{}'::jsonb),
      completed_at=now(),updated_at=now() where id=p_transaction_id;
    return jsonb_build_object('success',true,'status','SUCCEEDED','saldoAkhir',v_saldo);
  end if;

  update public.accounts set reserved_balance=reserved_balance-v_tx.reserved_amount,
    version=version+1,updated_at=now() where user_id=v_tx.user_id;
  update public.wallet_provider_transactions set status='FAILED',reserved_amount=0,
    provider_status=left(coalesce(p_provider_status,''),80),
    provider_reference=left(coalesce(p_provider_reference,''),180),
    provider_message=left(coalesce(p_message,''),500),
    provider_response=coalesce(p_response,'{}'::jsonb),
    completed_at=now(),updated_at=now() where id=p_transaction_id;
  return jsonb_build_object('success',true,'status','FAILED','reserved',false);
end;
$$;

grant all on public.wallet_provider_transactions, public.purchase_pin_authorizations,
  public.provider_event_inbox to service_role;
grant usage, select on sequence public.provider_event_inbox_id_seq to service_role;

revoke all on function public.reserve_ppob_purchase(text,text,text,text,text,text,text,bigint,text) from public,anon,authenticated;
revoke all on function public.mark_ppob_submitting(uuid) from public,anon,authenticated;
revoke all on function public.record_ppob_provider_result(uuid,text,text,text,text,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.reserve_ppob_purchase(text,text,text,text,text,text,text,bigint,text) to service_role;
grant execute on function public.mark_ppob_submitting(uuid) to service_role;
grant execute on function public.record_ppob_provider_result(uuid,text,text,text,text,text,text,jsonb) to service_role;
