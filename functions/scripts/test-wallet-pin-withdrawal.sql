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

\ir ../../supabase/migrations/202612220001_ppob_purchase_ledger.sql
\ir ../../supabase/migrations/202612220002_digiflazz_deposit_idempotency.sql

-- PPOB purchase reservation consumes one PIN token and is idempotent.
insert into public.accounts(user_id,ledger_balance,reserved_balance,account_status)
values ('ppob-user-a',50000,0,'active'),('ppob-user-b',50000,0,'active');
insert into public.purchase_pin_authorizations(token_hash,user_id,purpose,request_id,sku,customer_no,expires_at)
values
 (repeat('7',64),'ppob-user-a','ppob','ppob-request-0001','SKU-A','081234567890',now()+interval '2 minutes'),
 (repeat('8',64),'ppob-user-b','ppob','ppob-request-0002','SKU-B','081234567891',now()+interval '2 minutes');

select public.reserve_ppob_purchase(
 'ppob-user-a','ppob-request-0001',repeat('a',64),'dp-user123-ppob-request-0001',
 'SKU-A','081234567890','Test product',10000,repeat('7',64)
);
select public.reserve_ppob_purchase(
 'ppob-user-a','ppob-request-0001',repeat('a',64),'dp-user123-ppob-request-0001',
 'SKU-A','081234567890','Test product',10000,repeat('7',64)
);
do $$ begin
  if (select reserved_balance from public.accounts where user_id='ppob-user-a') <> 10000
    or (select count(*) from public.wallet_provider_transactions where user_id='ppob-user-a') <> 1
    or (select consumed_at is null from public.purchase_pin_authorizations where token_hash=repeat('7',64)) then
    raise exception 'PPOB reservation idempotency or PIN consumption failed';
  end if;
  begin
    perform public.reserve_ppob_purchase(
      'ppob-user-a','ppob-request-0001',repeat('b',64),'dp-user123-ppob-request-0001',
      'SKU-A','081234567890','Test product',10000,repeat('7',64)
    );
    raise exception 'PPOB idempotency payload conflict accepted';
  exception when unique_violation then null; end;
end $$;

select public.mark_ppob_submitting((select id from public.wallet_provider_transactions where user_id='ppob-user-a'));
select public.record_ppob_provider_result(
 (select id from public.wallet_provider_transactions where user_id='ppob-user-a'),
 'test-unknown-event',repeat('c',64),'UNKNOWN','UNKNOWN',null,'provider timeout','{"status":"UNKNOWN"}'::jsonb
);
do $$ begin
  if (select status from public.wallet_provider_transactions where user_id='ppob-user-a') <> 'UNKNOWN'
    or (select reserved_balance from public.accounts where user_id='ppob-user-a') <> 10000
    or (select ledger_balance from public.accounts where user_id='ppob-user-a') <> 50000 then
    raise exception 'UNKNOWN did not retain reservation without debit';
  end if;
end $$;
select public.record_ppob_provider_result(
 (select id from public.wallet_provider_transactions where user_id='ppob-user-a'),
 'test-unknown-event',repeat('c',64),'UNKNOWN','UNKNOWN',null,'provider timeout','{"status":"UNKNOWN"}'::jsonb
);
select public.record_ppob_provider_result(
 (select id from public.wallet_provider_transactions where user_id='ppob-user-a'),
 'test-success-event',repeat('d',64),'SUCCESS','SUKSES','provider-ref-1','done','{"status":"Sukses"}'::jsonb
);
select public.record_ppob_provider_result(
 (select id from public.wallet_provider_transactions where user_id='ppob-user-a'),
 'test-success-event',repeat('d',64),'SUCCESS','SUKSES','provider-ref-1','done','{"status":"Sukses"}'::jsonb
);
do $$ begin
  if (select status from public.wallet_provider_transactions where user_id='ppob-user-a') <> 'SUCCEEDED'
    or (select ledger_balance from public.accounts where user_id='ppob-user-a') <> 40000
    or (select reserved_balance from public.accounts where user_id='ppob-user-a') <> 0
    or (select count(*) from public.wallet_ledger where idempotency_key like 'ppob-debit:%') <> 1 then
    raise exception 'PPOB success did not debit exactly once';
  end if;
end $$;

-- A definitive provider failure releases the reservation and never debits.
select public.reserve_ppob_purchase(
 'ppob-user-b','ppob-request-0002',repeat('e',64),'dp-user456-ppob-request-0002',
 'SKU-B','081234567891','Test product',12000,repeat('8',64)
);
select public.mark_ppob_submitting((select id from public.wallet_provider_transactions where user_id='ppob-user-b'));
select public.record_ppob_provider_result(
 (select id from public.wallet_provider_transactions where user_id='ppob-user-b'),
 'test-failed-event',repeat('f',64),'FAILED','GAGAL',null,'provider rejected','{"status":"Gagal"}'::jsonb
);
do $$ begin
  if (select status from public.wallet_provider_transactions where user_id='ppob-user-b') <> 'FAILED'
    or (select reserved_balance from public.accounts where user_id='ppob-user-b') <> 0
    or (select ledger_balance from public.accounts where user_id='ppob-user-b') <> 50000 then
    raise exception 'PPOB definitive failure did not release reservation safely';
  end if;
end $$;

-- Deposit ticket retries reuse the same request and do not create another provider submission.
select public.begin_digiflazz_deposit('finance-admin','deposit-request-0001',repeat('1',64),250000,'BCA','Finance User');
select public.begin_digiflazz_deposit('finance-admin','deposit-request-0001',repeat('1',64),250000,'BCA','Finance User');
do $$ begin
  if (select count(*) from public.digiflazz_deposit_requests where admin_uid='finance-admin') <> 1 then
    raise exception 'Digiflazz deposit idempotency failed';
  end if;
  begin
    perform public.begin_digiflazz_deposit('finance-admin','deposit-request-0001',repeat('2',64),250000,'BCA','Finance User');
    raise exception 'Digiflazz deposit payload conflict accepted';
  exception when unique_violation then null; end;
end $$;
select public.finish_digiflazz_deposit(
 (select id from public.digiflazz_deposit_requests where admin_uid='finance-admin'),
 'UNKNOWN','{"status":"UNKNOWN"}'::jsonb
);
select public.finish_digiflazz_deposit(
 (select id from public.digiflazz_deposit_requests where admin_uid='finance-admin'),
 'SUCCESS','{"status":"SUCCESS"}'::jsonb
);
do $$ begin
  if (select status from public.digiflazz_deposit_requests where admin_uid='finance-admin') <> 'UNKNOWN' then
    raise exception 'ambiguous deposit result was overwritten on retry';
  end if;
end $$;

select 'PPOB wallet reservation and Digiflazz deposit PostgreSQL tests passed' as result;

\ir ../../supabase/migrations/202612220004_admin_wallet_operations.sql

-- Finance balance adjustments append one ledger row and one audit row atomically.
insert into public.accounts(user_id,ledger_balance,reserved_balance,account_status)
values ('adjust-user-a',20000,0,'active'),('adjust-user-b',20000,15000,'active');
select public.adjust_wallet_balance(
 'finance-admin','finance','adjust-user-a',5000,'Koreksi saldo staging',
 'adjustment-key-000001',repeat('9',64)
);
select public.adjust_wallet_balance(
 'finance-admin','finance','adjust-user-a',5000,'Koreksi saldo staging',
 'adjustment-key-000001',repeat('9',64)
);
do $$ begin
  if (select ledger_balance from public.accounts where user_id='adjust-user-a') <> 25000
    or (select count(*) from public.wallet_ledger where idempotency_key='admin-adjust:finance-admin:adjustment-key-000001') <> 1
    or (select count(*) from public.wallet_admin_audit_logs where action='ADMIN_BALANCE_ADJUSTMENT' and idempotency_key='adjustment-key-000001') <> 1 then
    raise exception 'admin adjustment idempotency/ledger/audit failed';
  end if;
  begin
    perform public.adjust_wallet_balance(
      'finance-admin','finance','adjust-user-a',-20000,'Koreksi saldo staging',
      'adjustment-key-000002',repeat('a',64)
    );
    raise exception 'admin adjustment reduced balance below reserved amount';
  exception when check_violation then null; when numeric_value_out_of_range then null; end;
end $$;

-- Withdrawal approval retains the reservation; rejection releases it once.
insert into public.withdrawal_requests(
  user_id,amount,destination_type,destination_name,destination_account,destination_account_name,
  destination_fingerprint,request_fingerprint,idempotency_key,status
) values
 ('adjust-user-b',10000,'bank','Bank Test','123456','User B',repeat('b',64),repeat('c',64),'withdraw-admin-key-0001','REQUESTED');
select public.review_wallet_withdrawal(
 (select id from public.withdrawal_requests where idempotency_key='withdraw-admin-key-0001'),
 'APPROVE','finance-admin','finance','review-key-approve-0001',repeat('d',64),'Approved in isolated test'
);
select public.review_wallet_withdrawal(
 (select id from public.withdrawal_requests where idempotency_key='withdraw-admin-key-0001'),
 'APPROVE','finance-admin','finance','review-key-approve-0001',repeat('d',64),'Approved in isolated test'
);
do $$ begin
  if (select status from public.withdrawal_requests where idempotency_key='withdraw-admin-key-0001') <> 'APPROVED'
    or (select reserved_balance from public.accounts where user_id='adjust-user-b') <> 15000 then
    raise exception 'withdrawal approval changed reserved funds';
  end if;
end $$;

insert into public.accounts(user_id,ledger_balance,reserved_balance,account_status)
values ('adjust-user-c',20000,0,'active');
insert into public.withdrawal_requests(
  user_id,amount,destination_type,destination_name,destination_account,destination_account_name,
  destination_fingerprint,request_fingerprint,idempotency_key,status
) values
 ('adjust-user-c',7000,'bank','Bank Test','789012','User C',repeat('e',64),repeat('f',64),'withdraw-admin-key-0002','REQUESTED');
update public.accounts set reserved_balance=7000 where user_id='adjust-user-c';
select public.review_wallet_withdrawal(
 (select id from public.withdrawal_requests where idempotency_key='withdraw-admin-key-0002'),
 'REJECT','finance-admin','finance','review-key-reject-0001',repeat('1',64),'Rejected in isolated test'
);
do $$ begin
  if (select status from public.withdrawal_requests where idempotency_key='withdraw-admin-key-0002') <> 'REJECTED'
    or (select reserved_balance from public.accounts where user_id='adjust-user-c') <> 0
    or (select count(*) from public.wallet_admin_audit_logs where action='WITHDRAWAL_REVIEW' and idempotency_key='review-key-reject-0001') <> 1 then
    raise exception 'withdrawal rejection did not release reservation and audit once';
  end if;
end $$;

select 'Finance wallet operations PostgreSQL tests passed' as result;
