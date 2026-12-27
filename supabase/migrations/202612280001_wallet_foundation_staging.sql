-- PR #35: wallet schema foundation + isolated Firestore reconciliation staging.
-- Intentionally creates EMPTY structures only. No Firestore import, balance cutover,
-- wallet RPC, or production data mutation is performed by this migration.

create table if not exists public.accounts (
  user_id text primary key,
  ledger_balance bigint not null default 0,
  reserved_balance bigint not null default 0,
  version bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint accounts_nonnegative_balances_check
    check (ledger_balance >= 0 and reserved_balance >= 0 and reserved_balance <= ledger_balance),
  constraint accounts_version_nonnegative_check check (version >= 0)
);

create table if not exists public.wallet_ledger (
  entry_id bigint generated always as identity primary key,
  user_id text not null,
  amount bigint not null check (amount <> 0),
  entry_type text not null check (length(btrim(entry_type)) between 1 and 64),
  reference_type text,
  reference_id text,
  idempotency_key text not null unique,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists wallet_ledger_user_created_idx
  on public.wallet_ledger (user_id, created_at desc, entry_id desc);

create or replace function public.reject_wallet_ledger_mutation()
returns trigger
language plpgsql
set search_path = pg_catalog
as $$
begin
  raise exception 'wallet_ledger is append-only; % is forbidden', tg_op
    using errcode = '55000';
end;
$$;

drop trigger if exists wallet_ledger_no_update_delete on public.wallet_ledger;
create trigger wallet_ledger_no_update_delete
before update or delete on public.wallet_ledger
for each row execute function public.reject_wallet_ledger_mutation();

create table if not exists public.user_security (
  user_id text primary key,
  pin_salt text,
  pin_hash text,
  failed_attempts integer not null default 0 check (failed_attempts >= 0),
  locked_until timestamptz,
  pin_updated_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Staging rows are keyed by a deliberate snapshot id. They are never authoritative
-- wallet balances and must not be read by the mobile/admin client.
create table if not exists public.wallet_import_staging (
  staging_id bigint generated always as identity primary key,
  snapshot_id uuid not null,
  user_id text not null,
  source_document_id text not null,
  legacy_balance bigint,
  source_updated_at timestamptz,
  source_payload jsonb not null default '{}'::jsonb,
  imported_at timestamptz not null default now(),
  unique (snapshot_id, user_id),
  unique (snapshot_id, source_document_id)
);

create table if not exists public.wallet_migration_state (
  singleton boolean primary key default true check (singleton),
  phase text not null default 'prepared'
    check (phase in ('prepared', 'staging', 'reconciled', 'frozen', 'cutover', 'rolled_back')),
  active_snapshot_id uuid,
  freeze_started_at timestamptz,
  cutover_at timestamptz,
  updated_at timestamptz not null default now()
);

-- Customer clients may inspect only their own balance and ledger. No client writes.
alter table public.accounts enable row level security;
alter table public.wallet_ledger enable row level security;
revoke all on table public.accounts, public.wallet_ledger from anon, authenticated;
grant select on table public.accounts, public.wallet_ledger to authenticated;

drop policy if exists accounts_select_own_firebase_user on public.accounts;
create policy accounts_select_own_firebase_user
on public.accounts for select to authenticated
using (
  (select auth.jwt()->>'iss') = 'https://securetoken.google.com/desapay-staging'
  and (select auth.jwt()->>'aud') = 'desapay-staging'
  and (select auth.jwt()->>'sub') = user_id
);

drop policy if exists wallet_ledger_select_own_firebase_user on public.wallet_ledger;
create policy wallet_ledger_select_own_firebase_user
on public.wallet_ledger for select to authenticated
using (
  (select auth.jwt()->>'iss') = 'https://securetoken.google.com/desapay-staging'
  and (select auth.jwt()->>'aud') = 'desapay-staging'
  and (select auth.jwt()->>'sub') = user_id
);

-- These tables are server-only: no anon/authenticated privileges and no RLS policies.
alter table public.user_security enable row level security;
alter table public.wallet_import_staging enable row level security;
alter table public.wallet_migration_state enable row level security;
revoke all on table public.user_security, public.wallet_import_staging,
  public.wallet_migration_state from anon, authenticated;

revoke all on function public.reject_wallet_ledger_mutation() from public, anon, authenticated;
