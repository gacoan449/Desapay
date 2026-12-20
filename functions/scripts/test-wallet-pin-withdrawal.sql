\set ON_ERROR_STOP on
create schema if not exists auth;
do $$
begin
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated; end if;
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role bypassrls; end if;
end $$;
create or replace function auth.jwt() returns jsonb
language sql stable
as $$ select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb, '{}'::jsonb) $$;
grant usage on schema auth to authenticated, anon;
grant execute on function auth.jwt() to authenticated, anon;

\ir ../../supabase/migrations/202612200003_wallet_foundation_staging.sql
\ir ../../supabase/migrations/202612200004_wallet_pin_withdrawal.sql

-- New privileged RPCs must have an empty search_path and service_role-only EXECUTE.
do $$
declare fn text;
begin
  foreach fn in array array[
    'public.record_pin_attempt(text,boolean)',
    'public.save_user_pin(text,text,text,bigint,boolean)',
    'public.reserve_withdrawal(text,bigint,text,text,text,text,text,text,text,text)',
    'public.resolve_withdrawal(uuid,text,text,text,text)'
  ] loop
    if has_function_privilege('anon', fn, 'EXECUTE')
      or has_function_privilege('authenticated', fn, 'EXECUTE')
      or not has_function_privilege('service_role', fn, 'EXECUTE') then
      raise exception 'unexpected RPC EXECUTE grants: %', fn;
    end if;
    if not exists (
      select 1 from pg_proc p
      where p.oid = fn::regprocedure
        and p.proconfig @> array['search_path=""']
    ) then
      raise exception 'unsafe or missing search_path: %', fn;
    end if;
  end loop;
end $$;

-- Client roles cannot write withdrawal requests, PIN authorization rows, accounts, or security state.
do $$
begin
  if has_table_privilege('anon','public.withdrawal_requests','SELECT')
    or has_table_privilege('authenticated','public.withdrawal_requests','INSERT')
    or has_table_privilege('authenticated','public.withdrawal_requests','UPDATE')
    or has_table_privilege('authenticated','public.pin_authorizations','SELECT')
    or has_table_privilege('authenticated','public.user_security','SELECT')
    or has_table_privilege('authenticated','public.accounts','UPDATE') then
    raise exception 'client has an unexpected wallet write/read privilege';
  end if;
end $$;

-- PIN creation and optimistic versioning protect concurrent changes.
select public.save_user_pin('pin-user-a', repeat('b',32), repeat('a',128), 0, true);
do $$
declare v jsonb;
begin
  v := public.save_user_pin('pin-user-a', repeat('c',32), repeat('d',128), 1, false);
  if v->>'ok' <> 'true' or (v->>'version')::int <> 2 then
    raise exception 'versioned PIN update failed: %', v;
  end if;
  v := public.save_user_pin('pin-user-a', repeat('e',32), repeat('f',128), 1, false);
  if v->>'ok' <> 'false' then raise exception 'stale PIN version was accepted'; end if;
end $$;

-- Five incorrect attempts trigger a 15-minute lock; a correct attempt clears the lock.
do $$
declare v jsonb; i integer;
begin
  for i in 1..5 loop
    v := public.record_pin_attempt('pin-user-a', false);
  end loop;
  if v->>'reason' <> 'locked' then raise exception 'PIN lockout did not trigger: %', v; end if;
  v := public.record_pin_attempt('pin-user-a', false);
  if v->>'reason' <> 'locked' then raise exception 'locked PIN accepted another attempt: %', v; end if;
  update public.user_security set locked_until=now()-interval '1 second' where user_id='pin-user-a';
  v := public.record_pin_attempt('pin-user-a', true);
  if v->>'ok' <> 'true' then raise exception 'valid PIN attempt did not clear lock: %', v; end if;
end $$;

insert into public.accounts(user_id,ledger_balance,reserved_balance,account_status)
values ('withdraw-user-a',1000,0,'active'),('withdraw-user-b',1000,0,'active');

insert into public.pin_authorizations(token_hash,user_id,purpose,amount,destination_fingerprint,expires_at)
values
 (repeat('1',64),'withdraw-user-a','withdrawal',100,repeat('2',64),now()+interval '2 minutes'),
 (repeat('3',64),'withdraw-user-b','withdrawal',100,repeat('4',64),now()+interval '2 minutes');

-- The same idempotency key is unique per user, not globally.
select public.reserve_withdrawal(
 'withdraw-user-a',100,'bank','Bank A','123456','A User',repeat('2',64),repeat('5',64),
 'withdraw-key-0000001',repeat('1',64)
);
select public.reserve_withdrawal(
 'withdraw-user-b',100,'bank','Bank A','123456','B User',repeat('4',64),repeat('6',64),
 'withdraw-key-0000001',repeat('3',64)
);

-- Repeating the same user/key/fingerprint is idempotent and does not reserve twice.
select public.reserve_withdrawal(
 'withdraw-user-a',100,'bank','Bank A','123456','A User',repeat('2',64),repeat('5',64),
 'withdraw-key-0000001',repeat('1',64)
);
do $$
begin
  if (select reserved_balance from public.accounts where user_id='withdraw-user-a') <> 100
    or (select count(*) from public.withdrawal_requests where user_id='withdraw-user-a') <> 1
    or (select consumed_at is null from public.pin_authorizations where token_hash=repeat('1',64)) then
    raise exception 'withdrawal reservation/idempotency/token consumption failed';
  end if;
  if (select status from public.withdrawal_requests where user_id='withdraw-user-a') <> 'REQUESTED'
    or (select fee_amount from public.withdrawal_requests where user_id='withdraw-user-a') <> 0 then
    raise exception 'status/fee was not set by server defaults';
  end if;
end $$;

-- Consumed authorization cannot be used with a new idempotency key.
do $$
begin
  begin
    perform public.reserve_withdrawal(
      'withdraw-user-a',100,'bank','Bank A','123456','A User',repeat('2',64),repeat('5',64),
      'withdraw-key-0000002',repeat('1',64)
    );
    raise exception 'consumed PIN authorization was reused';
  exception when insufficient_privilege then null; end;
end $$;

-- Settling once atomically debits the ledger and appends exactly one immutable ledger entry.
select public.resolve_withdrawal(
 (select id from public.withdrawal_requests where user_id='withdraw-user-a'),
 'PAID','trusted-admin-uid','withdraw-ledger-000001','test settlement'
);
do $$
begin
  if (select ledger_balance from public.accounts where user_id='withdraw-user-a') <> 900
    or (select reserved_balance from public.accounts where user_id='withdraw-user-a') <> 0
    or (select count(*) from public.wallet_ledger where idempotency_key='withdraw-ledger-000001') <> 1 then
    raise exception 'withdrawal settlement or ledger append failed';
  end if;
  begin
    update public.wallet_ledger set metadata='{"tampered":true}' where idempotency_key='withdraw-ledger-000001';
    raise exception 'wallet_ledger UPDATE unexpectedly succeeded';
  exception when sqlstate '55000' then null; end;
end $$;

select 'PR37 PIN and withdrawal PostgreSQL tests passed' as result;
