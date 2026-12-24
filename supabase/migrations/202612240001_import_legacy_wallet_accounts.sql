-- Idempotent, per-user opening-balance import from the legacy Firestore users/{uid}.balance.
-- This does not overwrite existing PostgreSQL wallet accounts or change Firestore.
create table if not exists public.wallet_account_migrations (
  user_id text primary key,
  source_balance bigint not null check (source_balance >= 0),
  source_account_status text not null check (source_account_status in ('active','suspended','pending','closed')),
  source_updated_at timestamptz not null,
  source_hash text not null check (source_hash ~ '^[a-f0-9]{64}$'),
  imported_at timestamptz not null default now()
);
alter table public.wallet_account_migrations enable row level security;
revoke all on public.wallet_account_migrations from public, anon, authenticated;
grant select, insert on public.wallet_account_migrations to service_role;

create or replace function public.import_legacy_wallet_account(
  p_user_id text,
  p_balance bigint,
  p_account_status text,
  p_source_updated_at timestamptz,
  p_source_hash text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_migration public.wallet_account_migrations%rowtype;
  v_account public.accounts%rowtype;
  v_entry_id bigint;
begin
  if p_user_id is null or length(p_user_id) not between 1 and 128
    or p_balance is null or p_balance < 0 or p_balance > 9000000000000000
    or p_account_status not in ('active','suspended','pending','closed')
    or p_source_updated_at is null
    or p_source_hash is null or p_source_hash !~ '^[a-f0-9]{64}$' then
    raise exception 'invalid_legacy_wallet_snapshot' using errcode='22023';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('legacy-wallet:' || p_user_id, 0)
  );

  select * into v_migration from public.wallet_account_migrations
    where user_id=p_user_id for update;
  if found then
    if v_migration.source_balance<>p_balance
      or v_migration.source_account_status<>p_account_status
      or v_migration.source_updated_at<>p_source_updated_at
      or v_migration.source_hash<>p_source_hash then
      raise exception 'legacy_wallet_snapshot_conflict' using errcode='23505';
    end if;
    return jsonb_build_object('success',true,'outcome','REUSED','balance',v_migration.source_balance);
  end if;

  select * into v_account from public.accounts where user_id=p_user_id for update;
  if found then
    return jsonb_build_object(
      'success',true,'outcome','SKIPPED_EXISTING',
      'balance',v_account.ledger_balance,'account_status',v_account.account_status
    );
  end if;

  insert into public.accounts(user_id,ledger_balance,reserved_balance,account_status)
    values(p_user_id,p_balance,0,p_account_status)
    returning * into v_account;

  if p_balance>0 then
    insert into public.wallet_ledger(
      user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata
    ) values (
      p_user_id,p_balance,'OPENING_BALANCE','firestore_migration',p_user_id,
      'wallet-opening:firestore:' || p_user_id,
      jsonb_build_object(
        'source','firestore.users.balance',
        'source_updated_at',p_source_updated_at,
        'source_hash',p_source_hash
      )
    ) returning entry_id into v_entry_id;
  end if;

  insert into public.wallet_account_migrations(
    user_id,source_balance,source_account_status,source_updated_at,source_hash
  ) values(p_user_id,p_balance,p_account_status,p_source_updated_at,p_source_hash);

  return jsonb_build_object(
    'success',true,'outcome','IMPORTED','balance',p_balance,
    'account_status',p_account_status,'ledger_entry_id',v_entry_id
  );
end;
$$;

revoke all on function public.import_legacy_wallet_account(text,bigint,text,timestamptz,text)
  from public, anon, authenticated;
grant execute on function public.import_legacy_wallet_account(text,bigint,text,timestamptz,text)
  to service_role;
