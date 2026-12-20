-- PR #37: PIN authorization and atomic withdrawal reservations.
-- Safe against the live wallet foundation: additive only; no rows are rewritten,
-- no legacy balances are imported, and no cutover state is changed.

alter table public.accounts
  add column if not exists account_status text not null default 'pending';
alter table public.user_security
  add column if not exists pin_version bigint not null default 0 check (pin_version >= 0);
grant select, update on public.accounts to service_role;
grant select, update on public.user_security to service_role;
alter table public.accounts
  drop constraint if exists accounts_account_status_check;
alter table public.accounts
  add constraint accounts_account_status_check
  check (account_status in ('pending', 'active', 'suspended', 'closed'));

create table if not exists public.withdrawal_requests (
  id uuid primary key default gen_random_uuid(),
  user_id text not null,
  amount bigint not null check (amount > 0),
  destination_type text not null check (length(btrim(destination_type)) between 1 and 32),
  destination_name text not null check (length(btrim(destination_name)) between 1 and 80),
  destination_account text not null check (length(btrim(destination_account)) between 3 and 120),
  destination_account_name text not null check (length(btrim(destination_account_name)) between 1 and 100),
  destination_fingerprint text not null check (destination_fingerprint ~ '^[a-f0-9]{64}$'),
  request_fingerprint text not null check (request_fingerprint ~ '^[a-f0-9]{64}$'),
  idempotency_key text not null unique check (length(idempotency_key) between 16 and 128),
  status text not null default 'REQUESTED'
    check (status in ('REQUESTED', 'APPROVED', 'PAID', 'REJECTED', 'CANCELLED')),
  review_note text,
  reviewed_by text,
  reviewed_at timestamptz,
  paid_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists withdrawal_requests_user_created_idx
  on public.withdrawal_requests (user_id, created_at desc);

create table if not exists public.pin_authorizations (
  token_hash text primary key check (token_hash ~ '^[a-f0-9]{64}$'),
  user_id text not null,
  purpose text not null check (purpose = 'withdrawal'),
  amount bigint not null check (amount > 0),
  destination_fingerprint text not null check (destination_fingerprint ~ '^[a-f0-9]{64}$'),
  expires_at timestamptz not null,
  consumed_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists pin_authorizations_user_expiry_idx
  on public.pin_authorizations (user_id, expires_at);

alter table public.withdrawal_requests enable row level security;
alter table public.pin_authorizations enable row level security;
revoke all on public.withdrawal_requests, public.pin_authorizations from anon, authenticated;
grant select on public.withdrawal_requests to authenticated;
drop policy if exists withdrawal_requests_select_own_firebase_user on public.withdrawal_requests;
create policy withdrawal_requests_select_own_firebase_user
on public.withdrawal_requests for select to authenticated
using (
  (select auth.jwt()->>'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt()->>'aud') = 'desapay-9918f'
  and (select auth.jwt()->>'sub') = user_id
);
-- pin_authorizations has no client policy or client grants. All writes are server-only.

create or replace function public.record_pin_attempt(
  p_user_id text,
  p_valid boolean
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_security public.user_security%rowtype;
  v_attempts integer;
begin
  select * into v_security
  from public.user_security
  where user_id = p_user_id
  for update;

  if not found or v_security.pin_hash is null or v_security.pin_salt is null then
    return jsonb_build_object('ok', false, 'reason', 'pin_not_set');
  end if;
  if v_security.locked_until is not null and v_security.locked_until > now() then
    return jsonb_build_object('ok', false, 'reason', 'locked', 'locked_until', v_security.locked_until);
  end if;

  if p_valid then
    update public.user_security
    set failed_attempts = 0, locked_until = null, updated_at = now()
    where user_id = p_user_id;
    return jsonb_build_object('ok', true);
  end if;

  v_attempts := v_security.failed_attempts + 1;
  update public.user_security
  set failed_attempts = case when v_attempts >= 5 then 0 else v_attempts end,
      locked_until = case when v_attempts >= 5 then now() + interval '15 minutes' else null end,
      updated_at = now()
  where user_id = p_user_id;

  return jsonb_build_object(
    'ok', false,
    'reason', case when v_attempts >= 5 then 'locked' else 'invalid_pin' end,
    'locked_until', case when v_attempts >= 5 then now() + interval '15 minutes' else null end
  );
end;
$$;
revoke all on function public.record_pin_attempt(text, boolean) from public, anon, authenticated;
grant execute on function public.record_pin_attempt(text, boolean) to service_role;

create or replace function public.save_user_pin(
  p_user_id text, p_salt text, p_hash text, p_expected_version bigint, p_create boolean
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $
declare v_security public.user_security%rowtype;
begin
  if p_user_id is null or length(p_user_id) not between 1 and 128
    or p_salt !~ '^[a-f0-9]{32}

create or replace function public.reserve_withdrawal(
  p_user_id text,
  p_amount bigint,
  p_destination_type text,
  p_destination_name text,
  p_destination_account text,
  p_destination_account_name text,
  p_destination_fingerprint text,
  p_request_fingerprint text,
  p_idempotency_key text,
  p_authorization_hash text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_existing public.withdrawal_requests%rowtype;
  v_authorization public.pin_authorizations%rowtype;
  v_account public.accounts%rowtype;
  v_withdrawal public.withdrawal_requests%rowtype;
begin
  if p_amount <= 0 or p_amount > 100000000
    or p_user_id is null or length(p_user_id) not between 1 and 128
    or p_idempotency_key !~ '^[A-Za-z0-9_-]{16,128}$'
    or p_destination_fingerprint !~ '^[a-f0-9]{64}$'
    or p_request_fingerprint !~ '^[a-f0-9]{64}$'
    or p_authorization_hash !~ '^[a-f0-9]{64}$' then
    raise exception 'invalid_withdrawal_request' using errcode = '22023';
  end if;

  select * into v_existing
  from public.withdrawal_requests
  where idempotency_key = p_idempotency_key
  for update;
  if found then
    if v_existing.user_id <> p_user_id
      or v_existing.request_fingerprint <> p_request_fingerprint then
      raise exception 'idempotency_conflict' using errcode = '23505';
    end if;
    return jsonb_build_object(
      'success', true, 'reused', true, 'withdrawal_id', v_existing.id,
      'status', v_existing.status, 'amount', v_existing.amount
    );
  end if;

  select * into v_authorization
  from public.pin_authorizations
  where token_hash = p_authorization_hash
  for update;
  if not found or v_authorization.user_id <> p_user_id
    or v_authorization.purpose <> 'withdrawal'
    or v_authorization.amount <> p_amount
    or v_authorization.destination_fingerprint <> p_destination_fingerprint
    or v_authorization.expires_at <= now()
    or v_authorization.consumed_at is not null then
    raise exception 'pin_authorization_invalid_or_consumed' using errcode = '42501';
  end if;

  select * into v_account
  from public.accounts
  where user_id = p_user_id
  for update;
  if not found then
    raise exception 'wallet_account_not_found' using errcode = 'P0002';
  end if;
  if v_account.account_status <> 'active' then
    raise exception 'wallet_account_not_active' using errcode = '42501';
  end if;
  if v_account.ledger_balance - v_account.reserved_balance < p_amount then
    raise exception 'insufficient_available_balance' using errcode = '22003';
  end if;

  insert into public.withdrawal_requests (
    user_id, amount, destination_type, destination_name,
    destination_account, destination_account_name, destination_fingerprint,
    request_fingerprint, idempotency_key
  ) values (
    p_user_id, p_amount, left(btrim(p_destination_type),32),
    left(btrim(p_destination_name),80), left(btrim(p_destination_account),120),
    left(btrim(p_destination_account_name),100), p_destination_fingerprint,
    p_request_fingerprint, p_idempotency_key
  ) returning * into v_withdrawal;

  update public.accounts
  set reserved_balance = reserved_balance + p_amount,
      version = version + 1,
      updated_at = now()
  where user_id = p_user_id;

  update public.pin_authorizations
  set consumed_at = now()
  where token_hash = p_authorization_hash;

  return jsonb_build_object(
    'success', true, 'reused', false, 'withdrawal_id', v_withdrawal.id,
    'status', v_withdrawal.status, 'amount', v_withdrawal.amount
  );
end;
$$;
revoke all on function public.reserve_withdrawal(text,bigint,text,text,text,text,text,text,text,text)
  from public, anon, authenticated;
grant execute on function public.reserve_withdrawal(text,bigint,text,text,text,text,text,text,text,text)
  to service_role;
grant all on public.withdrawal_requests, public.pin_authorizations to service_role;

create or replace function public.resolve_withdrawal(
  p_withdrawal_id uuid,
  p_outcome text,
  p_actor_uid text,
  p_idempotency_key text,
  p_note text default ''
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_request public.withdrawal_requests%rowtype;
  v_account public.accounts%rowtype;
begin
  if p_outcome not in ('PAID','REJECTED')
    or p_idempotency_key !~ '^[A-Za-z0-9_-]{16,128}$'
    or p_actor_uid is null or length(p_actor_uid) not between 1 and 128 then
    raise exception 'invalid_withdrawal_resolution' using errcode = '22023';
  end if;

  select * into v_request from public.withdrawal_requests
  where id = p_withdrawal_id for update;
  if not found then raise exception 'withdrawal_not_found' using errcode = 'P0002'; end if;
  if v_request.status = p_outcome then
    return jsonb_build_object('success', true, 'reused', true, 'status', v_request.status);
  end if;
  if v_request.status <> 'REQUESTED' then
    raise exception 'withdrawal_not_resolvable' using errcode = '55000';
  end if;

  select * into v_account from public.accounts
  where user_id = v_request.user_id for update;
  if not found or v_account.reserved_balance < v_request.amount then
    raise exception 'withdrawal_reservation_inconsistent' using errcode = '55000';
  end if;

  if p_outcome = 'PAID' then
    update public.accounts
    set ledger_balance = ledger_balance - v_request.amount,
        reserved_balance = reserved_balance - v_request.amount,
        version = version + 1, updated_at = now()
    where user_id = v_request.user_id;
    insert into public.wallet_ledger (
      user_id, amount, entry_type, reference_type, reference_id, idempotency_key, metadata
    ) values (
      v_request.user_id, -v_request.amount, 'WITHDRAWAL_PAID',
      'withdrawal', v_request.id::text, p_idempotency_key,
      jsonb_build_object('actor_uid',p_actor_uid)
    );
  else
    update public.accounts
    set reserved_balance = reserved_balance - v_request.amount,
        version = version + 1, updated_at = now()
    where user_id = v_request.user_id;
  end if;

  update public.withdrawal_requests
  set status = p_outcome, review_note = left(coalesce(p_note,''),500),
      reviewed_by = p_actor_uid, reviewed_at = now(),
      paid_at = case when p_outcome='PAID' then now() else null end,
      updated_at = now()
  where id = p_withdrawal_id;

  return jsonb_build_object('success', true, 'reused', false, 'status', p_outcome);
end;
$$;
revoke all on function public.resolve_withdrawal(uuid,text,text,text,text)
  from public, anon, authenticated;
grant execute on function public.resolve_withdrawal(uuid,text,text,text,text)
  to service_role;
grant insert, select on public.wallet_ledger to service_role;

-- Keep all privileged RPCs server-only. Existing wallet_ledger append-only trigger remains authoritative.
 or p_hash !~ '^[a-f0-9]{128}

create or replace function public.reserve_withdrawal(
  p_user_id text,
  p_amount bigint,
  p_destination_type text,
  p_destination_name text,
  p_destination_account text,
  p_destination_account_name text,
  p_destination_fingerprint text,
  p_request_fingerprint text,
  p_idempotency_key text,
  p_authorization_hash text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_existing public.withdrawal_requests%rowtype;
  v_authorization public.pin_authorizations%rowtype;
  v_account public.accounts%rowtype;
  v_withdrawal public.withdrawal_requests%rowtype;
begin
  if p_amount <= 0 or p_amount > 100000000
    or p_user_id is null or length(p_user_id) not between 1 and 128
    or p_idempotency_key !~ '^[A-Za-z0-9_-]{16,128}$'
    or p_destination_fingerprint !~ '^[a-f0-9]{64}$'
    or p_request_fingerprint !~ '^[a-f0-9]{64}$'
    or p_authorization_hash !~ '^[a-f0-9]{64}$' then
    raise exception 'invalid_withdrawal_request' using errcode = '22023';
  end if;

  select * into v_existing
  from public.withdrawal_requests
  where idempotency_key = p_idempotency_key
  for update;
  if found then
    if v_existing.user_id <> p_user_id
      or v_existing.request_fingerprint <> p_request_fingerprint then
      raise exception 'idempotency_conflict' using errcode = '23505';
    end if;
    return jsonb_build_object(
      'success', true, 'reused', true, 'withdrawal_id', v_existing.id,
      'status', v_existing.status, 'amount', v_existing.amount
    );
  end if;

  select * into v_authorization
  from public.pin_authorizations
  where token_hash = p_authorization_hash
  for update;
  if not found or v_authorization.user_id <> p_user_id
    or v_authorization.purpose <> 'withdrawal'
    or v_authorization.amount <> p_amount
    or v_authorization.destination_fingerprint <> p_destination_fingerprint
    or v_authorization.expires_at <= now()
    or v_authorization.consumed_at is not null then
    raise exception 'pin_authorization_invalid_or_consumed' using errcode = '42501';
  end if;

  select * into v_account
  from public.accounts
  where user_id = p_user_id
  for update;
  if not found then
    raise exception 'wallet_account_not_found' using errcode = 'P0002';
  end if;
  if v_account.account_status <> 'active' then
    raise exception 'wallet_account_not_active' using errcode = '42501';
  end if;
  if v_account.ledger_balance - v_account.reserved_balance < p_amount then
    raise exception 'insufficient_available_balance' using errcode = '22003';
  end if;

  insert into public.withdrawal_requests (
    user_id, amount, destination_type, destination_name,
    destination_account, destination_account_name, destination_fingerprint,
    request_fingerprint, idempotency_key
  ) values (
    p_user_id, p_amount, left(btrim(p_destination_type),32),
    left(btrim(p_destination_name),80), left(btrim(p_destination_account),120),
    left(btrim(p_destination_account_name),100), p_destination_fingerprint,
    p_request_fingerprint, p_idempotency_key
  ) returning * into v_withdrawal;

  update public.accounts
  set reserved_balance = reserved_balance + p_amount,
      version = version + 1,
      updated_at = now()
  where user_id = p_user_id;

  update public.pin_authorizations
  set consumed_at = now()
  where token_hash = p_authorization_hash;

  return jsonb_build_object(
    'success', true, 'reused', false, 'withdrawal_id', v_withdrawal.id,
    'status', v_withdrawal.status, 'amount', v_withdrawal.amount
  );
end;
$$;
revoke all on function public.reserve_withdrawal(text,bigint,text,text,text,text,text,text,text,text)
  from public, anon, authenticated;
grant execute on function public.reserve_withdrawal(text,bigint,text,text,text,text,text,text,text,text)
  to service_role;

create or replace function public.resolve_withdrawal(
  p_withdrawal_id uuid,
  p_outcome text,
  p_actor_uid text,
  p_idempotency_key text,
  p_note text default ''
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_request public.withdrawal_requests%rowtype;
  v_account public.accounts%rowtype;
begin
  if p_outcome not in ('PAID','REJECTED')
    or p_idempotency_key !~ '^[A-Za-z0-9_-]{16,128}$'
    or p_actor_uid is null or length(p_actor_uid) not between 1 and 128 then
    raise exception 'invalid_withdrawal_resolution' using errcode = '22023';
  end if;

  select * into v_request from public.withdrawal_requests
  where id = p_withdrawal_id for update;
  if not found then raise exception 'withdrawal_not_found' using errcode = 'P0002'; end if;
  if v_request.status = p_outcome then
    return jsonb_build_object('success', true, 'reused', true, 'status', v_request.status);
  end if;
  if v_request.status <> 'REQUESTED' then
    raise exception 'withdrawal_not_resolvable' using errcode = '55000';
  end if;

  select * into v_account from public.accounts
  where user_id = v_request.user_id for update;
  if not found or v_account.reserved_balance < v_request.amount then
    raise exception 'withdrawal_reservation_inconsistent' using errcode = '55000';
  end if;

  if p_outcome = 'PAID' then
    update public.accounts
    set ledger_balance = ledger_balance - v_request.amount,
        reserved_balance = reserved_balance - v_request.amount,
        version = version + 1, updated_at = now()
    where user_id = v_request.user_id;
    insert into public.wallet_ledger (
      user_id, amount, entry_type, reference_type, reference_id, idempotency_key, metadata
    ) values (
      v_request.user_id, -v_request.amount, 'WITHDRAWAL_PAID',
      'withdrawal', v_request.id::text, p_idempotency_key,
      jsonb_build_object('actor_uid',p_actor_uid)
    );
  else
    update public.accounts
    set reserved_balance = reserved_balance - v_request.amount,
        version = version + 1, updated_at = now()
    where user_id = v_request.user_id;
  end if;

  update public.withdrawal_requests
  set status = p_outcome, review_note = left(coalesce(p_note,''),500),
      reviewed_by = p_actor_uid, reviewed_at = now(),
      paid_at = case when p_outcome='PAID' then now() else null end,
      updated_at = now()
  where id = p_withdrawal_id;

  return jsonb_build_object('success', true, 'reused', false, 'status', p_outcome);
end;
$$;
revoke all on function public.resolve_withdrawal(uuid,text,text,text,text)
  from public, anon, authenticated;
grant execute on function public.resolve_withdrawal(uuid,text,text,text,text)
  to service_role;

-- Keep all privileged RPCs server-only. Existing wallet_ledger append-only trigger remains authoritative.

    or p_expected_version < 0 then
    raise exception 'invalid_pin_payload' using errcode = '22023';
  end if;
  if p_create then
    insert into public.user_security(user_id,pin_salt,pin_hash,pin_version,pin_updated_at)
    values (p_user_id,p_salt,p_hash,1,now()) on conflict(user_id) do nothing;
    if found then return jsonb_build_object('ok',true,'version',1); end if;
  end if;
  select * into v_security from public.user_security where user_id=p_user_id for update;
  if not found then return jsonb_build_object('ok',false,'reason','not_found'); end if;
  if p_create and v_security.pin_hash is not null then
    return jsonb_build_object('ok',false,'reason','already_set');
  end if;
  if not p_create and (v_security.pin_hash is null or v_security.pin_version <> p_expected_version) then
    return jsonb_build_object('ok',false,'reason','version_conflict');
  end if;
  update public.user_security set pin_salt=p_salt,pin_hash=p_hash,
    pin_version=pin_version+1,failed_attempts=0,locked_until=null,
    pin_updated_at=now(),updated_at=now() where user_id=p_user_id;
  return jsonb_build_object('ok',true,'version',v_security.pin_version+1);
end;
$;
revoke all on function public.save_user_pin(text,text,text,bigint,boolean) from public,anon,authenticated;
grant execute on function public.save_user_pin(text,text,text,bigint,boolean) to service_role;

create or replace function public.reserve_withdrawal(
  p_user_id text,
  p_amount bigint,
  p_destination_type text,
  p_destination_name text,
  p_destination_account text,
  p_destination_account_name text,
  p_destination_fingerprint text,
  p_request_fingerprint text,
  p_idempotency_key text,
  p_authorization_hash text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_existing public.withdrawal_requests%rowtype;
  v_authorization public.pin_authorizations%rowtype;
  v_account public.accounts%rowtype;
  v_withdrawal public.withdrawal_requests%rowtype;
begin
  if p_amount <= 0 or p_amount > 100000000
    or p_user_id is null or length(p_user_id) not between 1 and 128
    or p_idempotency_key !~ '^[A-Za-z0-9_-]{16,128}$'
    or p_destination_fingerprint !~ '^[a-f0-9]{64}$'
    or p_request_fingerprint !~ '^[a-f0-9]{64}$'
    or p_authorization_hash !~ '^[a-f0-9]{64}$' then
    raise exception 'invalid_withdrawal_request' using errcode = '22023';
  end if;

  select * into v_existing
  from public.withdrawal_requests
  where idempotency_key = p_idempotency_key
  for update;
  if found then
    if v_existing.user_id <> p_user_id
      or v_existing.request_fingerprint <> p_request_fingerprint then
      raise exception 'idempotency_conflict' using errcode = '23505';
    end if;
    return jsonb_build_object(
      'success', true, 'reused', true, 'withdrawal_id', v_existing.id,
      'status', v_existing.status, 'amount', v_existing.amount
    );
  end if;

  select * into v_authorization
  from public.pin_authorizations
  where token_hash = p_authorization_hash
  for update;
  if not found or v_authorization.user_id <> p_user_id
    or v_authorization.purpose <> 'withdrawal'
    or v_authorization.amount <> p_amount
    or v_authorization.destination_fingerprint <> p_destination_fingerprint
    or v_authorization.expires_at <= now()
    or v_authorization.consumed_at is not null then
    raise exception 'pin_authorization_invalid_or_consumed' using errcode = '42501';
  end if;

  select * into v_account
  from public.accounts
  where user_id = p_user_id
  for update;
  if not found then
    raise exception 'wallet_account_not_found' using errcode = 'P0002';
  end if;
  if v_account.account_status <> 'active' then
    raise exception 'wallet_account_not_active' using errcode = '42501';
  end if;
  if v_account.ledger_balance - v_account.reserved_balance < p_amount then
    raise exception 'insufficient_available_balance' using errcode = '22003';
  end if;

  insert into public.withdrawal_requests (
    user_id, amount, destination_type, destination_name,
    destination_account, destination_account_name, destination_fingerprint,
    request_fingerprint, idempotency_key
  ) values (
    p_user_id, p_amount, left(btrim(p_destination_type),32),
    left(btrim(p_destination_name),80), left(btrim(p_destination_account),120),
    left(btrim(p_destination_account_name),100), p_destination_fingerprint,
    p_request_fingerprint, p_idempotency_key
  ) returning * into v_withdrawal;

  update public.accounts
  set reserved_balance = reserved_balance + p_amount,
      version = version + 1,
      updated_at = now()
  where user_id = p_user_id;

  update public.pin_authorizations
  set consumed_at = now()
  where token_hash = p_authorization_hash;

  return jsonb_build_object(
    'success', true, 'reused', false, 'withdrawal_id', v_withdrawal.id,
    'status', v_withdrawal.status, 'amount', v_withdrawal.amount
  );
end;
$$;
revoke all on function public.reserve_withdrawal(text,bigint,text,text,text,text,text,text,text,text)
  from public, anon, authenticated;
grant execute on function public.reserve_withdrawal(text,bigint,text,text,text,text,text,text,text,text)
  to service_role;

create or replace function public.resolve_withdrawal(
  p_withdrawal_id uuid,
  p_outcome text,
  p_actor_uid text,
  p_idempotency_key text,
  p_note text default ''
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_request public.withdrawal_requests%rowtype;
  v_account public.accounts%rowtype;
begin
  if p_outcome not in ('PAID','REJECTED')
    or p_idempotency_key !~ '^[A-Za-z0-9_-]{16,128}$'
    or p_actor_uid is null or length(p_actor_uid) not between 1 and 128 then
    raise exception 'invalid_withdrawal_resolution' using errcode = '22023';
  end if;

  select * into v_request from public.withdrawal_requests
  where id = p_withdrawal_id for update;
  if not found then raise exception 'withdrawal_not_found' using errcode = 'P0002'; end if;
  if v_request.status = p_outcome then
    return jsonb_build_object('success', true, 'reused', true, 'status', v_request.status);
  end if;
  if v_request.status <> 'REQUESTED' then
    raise exception 'withdrawal_not_resolvable' using errcode = '55000';
  end if;

  select * into v_account from public.accounts
  where user_id = v_request.user_id for update;
  if not found or v_account.reserved_balance < v_request.amount then
    raise exception 'withdrawal_reservation_inconsistent' using errcode = '55000';
  end if;

  if p_outcome = 'PAID' then
    update public.accounts
    set ledger_balance = ledger_balance - v_request.amount,
        reserved_balance = reserved_balance - v_request.amount,
        version = version + 1, updated_at = now()
    where user_id = v_request.user_id;
    insert into public.wallet_ledger (
      user_id, amount, entry_type, reference_type, reference_id, idempotency_key, metadata
    ) values (
      v_request.user_id, -v_request.amount, 'WITHDRAWAL_PAID',
      'withdrawal', v_request.id::text, p_idempotency_key,
      jsonb_build_object('actor_uid',p_actor_uid)
    );
  else
    update public.accounts
    set reserved_balance = reserved_balance - v_request.amount,
        version = version + 1, updated_at = now()
    where user_id = v_request.user_id;
  end if;

  update public.withdrawal_requests
  set status = p_outcome, review_note = left(coalesce(p_note,''),500),
      reviewed_by = p_actor_uid, reviewed_at = now(),
      paid_at = case when p_outcome='PAID' then now() else null end,
      updated_at = now()
  where id = p_withdrawal_id;

  return jsonb_build_object('success', true, 'reused', false, 'status', p_outcome);
end;
$$;
revoke all on function public.resolve_withdrawal(uuid,text,text,text,text)
  from public, anon, authenticated;
grant execute on function public.resolve_withdrawal(uuid,text,text,text,text)
  to service_role;

-- Keep all privileged RPCs server-only. Existing wallet_ledger append-only trigger remains authoritative.
