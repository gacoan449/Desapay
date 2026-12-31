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
\ir ../../supabase/migrations/202612220004_admin_wallet_operations.sql
\ir ../../supabase/migrations/20261231230000_wallet_withdrawal_state_machine.sql

-- New privileged RPCs must have an empty search_path and service_role-only EXECUTE.
do $$
declare fn text;
begin
  foreach fn in array array[
    'public.record_pin_attempt(text,boolean)',
    'public.save_user_pin(text,text,text,bigint,boolean)',
    'public.reserve_withdrawal(text,bigint,text,text,text,text,text,text,text,text)',
    'public.review_wallet_withdrawal(uuid,text,text,text,text,text,text,text,text)'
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

-- PAID is forbidden before Finance approval.
do $$
begin
  begin
    perform public.review_wallet_withdrawal(
      (select id from public.withdrawal_requests where user_id='withdraw-user-a'),
      'PAID','trusted-admin-uid','finance','withdraw-paid-before-approve',
      repeat('7',64),'must not skip approval',null,'TRANSFER-NOT-YET'
    );
    raise exception 'withdrawal was paid directly from REQUESTED';
  exception when object_not_in_prerequisite_state then null; end;
end $$;

-- Approval stores mandatory transfer evidence but keeps the reservation locked.
select public.review_wallet_withdrawal(
  (select id from public.withdrawal_requests where user_id='withdraw-user-a'),
  'APPROVE','trusted-admin-uid','finance','withdraw-approve-a-001',
  repeat('8',64),'approved for transfer',null,'BANK-APPROVAL-A-001'
);
select public.review_wallet_withdrawal(
  (select id from public.withdrawal_requests where user_id='withdraw-user-a'),
  'APPROVE','trusted-admin-uid','finance','withdraw-approve-a-001',
  repeat('8',64),'approved for transfer',null,'BANK-APPROVAL-A-001'
);
do $$
begin
  if (select status from public.withdrawal_requests where user_id='withdraw-user-a') <> 'APPROVED'
    or (select reserved_balance from public.accounts where user_id='withdraw-user-a') <> 100
    or (select ledger_balance from public.accounts where user_id='withdraw-user-a') <> 1000
    or (select transfer_reference from public.withdrawal_requests where user_id='withdraw-user-a') <> 'BANK-APPROVAL-A-001' then
    raise exception 'approval changed balance or failed to retain reservation/evidence';
  end if;
end $$;

-- PAID is allowed only after APPROVED; debit, ledger append and reservation release are atomic.
select public.review_wallet_withdrawal(
  (select id from public.withdrawal_requests where user_id='withdraw-user-a'),
  'PAID','trusted-admin-uid','finance','withdraw-paid-a-0001',
  repeat('9',64),'bank transfer completed','https://proof.example/withdraw-a','BANK-TRANSFER-A-001'
);
select public.review_wallet_withdrawal(
  (select id from public.withdrawal_requests where user_id='withdraw-user-a'),
  'PAID','trusted-admin-uid','finance','withdraw-paid-a-0001',
  repeat('9',64),'bank transfer completed','https://proof.example/withdraw-a','BANK-TRANSFER-A-001'
);
do $$
begin
  if (select status from public.withdrawal_requests where user_id='withdraw-user-a') <> 'PAID'
    or (select ledger_balance from public.accounts where user_id='withdraw-user-a') <> 900
    or (select reserved_balance from public.accounts where user_id='withdraw-user-a') <> 0
    or (select count(*) from public.wallet_ledger where reference_type='withdrawal'
        and reference_id=(select id::text from public.withdrawal_requests where user_id='withdraw-user-a')
        and entry_type='WITHDRAWAL_PAID') <> 1 then
    raise exception 'withdrawal PAID transition or idempotent ledger append failed';
  end if;
  if (select metadata->>'transfer_reference' from public.wallet_ledger
      where reference_id=(select id::text from public.withdrawal_requests where user_id='withdraw-user-a')
        and entry_type='WITHDRAWAL_PAID') <> 'BANK-TRANSFER-A-001' then
    raise exception 'transfer evidence missing from immutable ledger';
  end if;
  begin
    update public.wallet_ledger
    set metadata='{"tampered":true}'
    where reference_id=(select id::text from public.withdrawal_requests where user_id='withdraw-user-a')
      and entry_type='WITHDRAWAL_PAID';
    raise exception 'wallet_ledger UPDATE unexpectedly succeeded';
  exception when sqlstate '55000' then null; end;
end $$;

-- REJECT from REQUESTED releases the reservation without debiting the ledger.
select public.review_wallet_withdrawal(
  (select id from public.withdrawal_requests where user_id='withdraw-user-b'),
  'REJECT','trusted-admin-uid','finance','withdraw-reject-b-001',
  repeat('a',64),'test rejection',null,null
);
do $$
begin
  if (select status from public.withdrawal_requests where user_id='withdraw-user-b') <> 'REJECTED'
    or (select ledger_balance from public.accounts where user_id='withdraw-user-b') <> 1000
    or (select reserved_balance from public.accounts where user_id='withdraw-user-b') <> 0 then
    raise exception 'REJECT from REQUESTED did not release reservation safely';
  end if;
end $$;

-- REJECT from APPROVED also releases its still-held reservation.
insert into public.accounts(user_id,ledger_balance,reserved_balance,account_status)
values ('withdraw-user-c',1000,0,'active');
insert into public.pin_authorizations(token_hash,user_id,purpose,amount,destination_fingerprint,expires_at)
values (repeat('b',64),'withdraw-user-c','withdrawal',50,repeat('c',64),now()+interval '2 minutes');
select public.reserve_withdrawal(
 'withdraw-user-c',50,'bank','Bank C','123456','C User',repeat('c',64),repeat('d',64),
 'withdraw-key-c-00001',repeat('b',64)
);
select public.review_wallet_withdrawal(
 (select id from public.withdrawal_requests where user_id='withdraw-user-c'),
 'APPROVE','trusted-admin-uid','finance','withdraw-approve-c-001',
 repeat('c',64),'approved before rejection',null,'BANK-APPROVAL-C-001'
);
select public.review_wallet_withdrawal(
 (select id from public.withdrawal_requests where user_id='withdraw-user-c'),
 'REJECT','trusted-admin-uid','finance','withdraw-reject-c-001',
 repeat('d',64),'cancel after approval',null,null
);
do $$
begin
  if (select status from public.withdrawal_requests where user_id='withdraw-user-c') <> 'REJECTED'
    or (select ledger_balance from public.accounts where user_id='withdraw-user-c') <> 1000
    or (select reserved_balance from public.accounts where user_id='withdraw-user-c') <> 0 then
    raise exception 'REJECT from APPROVED did not release reservation safely';
  end if;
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
  -- Reserve part of the post-adjustment balance so the next debit must be rejected.
  update public.accounts set reserved_balance=10000 where user_id='adjust-user-a';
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
 'APPROVE','finance-admin','finance','review-key-approve-0001',repeat('d',64),
 'Approved in isolated test',null,'BANK-APPROVAL-ADMIN-1'
);
select public.review_wallet_withdrawal(
 (select id from public.withdrawal_requests where idempotency_key='withdraw-admin-key-0001'),
 'APPROVE','finance-admin','finance','review-key-approve-0001',repeat('d',64),
 'Approved in isolated test',null,'BANK-APPROVAL-ADMIN-1'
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
 'REJECT','finance-admin','finance','review-key-reject-0001',repeat('1',64),
 'Rejected in isolated test',null,null
);
do $$ begin
  if (select status from public.withdrawal_requests where idempotency_key='withdraw-admin-key-0002') <> 'REJECTED'
    or (select reserved_balance from public.accounts where user_id='adjust-user-c') <> 0
    or (select count(*) from public.wallet_admin_audit_logs where action='WITHDRAWAL_TRANSITION' and idempotency_key='review-key-reject-0001') <> 1 then
    raise exception 'withdrawal rejection did not release reservation and audit once';
  end if;
end $$;

select 'Finance wallet operations PostgreSQL tests passed' as result;

\ir ../../supabase/migrations/202612220005_belanjaku_order_ledger.sql

-- Belanjaku COD checkout is idempotent and stock is decremented exactly once.
update public.belanjaku_settings set release_enabled=true,shipping_fee=2000 where singleton=true;
insert into public.belanjaku_delivery_areas(id,name,subdistrict,is_active)
values('area-test','Area Test','Kecamatan Test',true);
insert into public.belanjaku_products(id,name,unit,price,stock,is_active,status)
values('product-test','Produk Test','pcs',1000,5,true,'available');
select public.belanjaku_create_order(
 'belanja-user-a',repeat('1',32),repeat('b',64),repeat('a',64),
 'COD','area-test','Alamat lengkap untuk pengujian','081234567890','',
 '[{"productId":"product-test","quantity":2}]'::jsonb,null,'Pembeli Test'
);
select public.belanjaku_create_order(
 'belanja-user-a',repeat('1',32),repeat('b',64),repeat('a',64),
 'COD','area-test','Alamat lengkap untuk pengujian','081234567890','',
 '[{"productId":"product-test","quantity":2}]'::jsonb,null,'Pembeli Test'
);
do $$ begin
  if (select stock from public.belanjaku_products where id='product-test') <> 3
    or (select count(*) from public.belanjaku_orders where user_id='belanja-user-a') <> 1 then
    raise exception 'Belanjaku COD order idempotency/stock decrement failed';
  end if;
end $$;

-- BALANCE checkout consumes one-time PIN and posts one ledger debit; cancellation refunds once.
insert into public.accounts(user_id,ledger_balance,reserved_balance,account_status)
values('belanja-user-b',20000,0,'active');
insert into public.purchase_pin_authorizations(token_hash,user_id,purpose,request_id,sku,customer_no,expires_at)
values(repeat('9',64),'belanja-user-b','belanjaku',repeat('2',32),'BELANJAKU_BALANCE',repeat('c',64),now()+interval '2 minutes');
select public.belanjaku_create_order(
 'belanja-user-b',repeat('2',32),repeat('c',64),repeat('d',64),
 'BALANCE','area-test','Alamat lengkap untuk pengujian','081234567891','',
 '[{"productId":"product-test","quantity":1}]'::jsonb,repeat('9',64),'Pembeli Saldo'
);
do $$ begin
  if (select ledger_balance from public.accounts where user_id='belanja-user-b') <> 17000
    or (select consumed_at is null from public.purchase_pin_authorizations where token_hash=repeat('9',64))
    or (select count(*) from public.wallet_ledger where idempotency_key='belanjaku-debit:'||repeat('d',64)) <> 1 then
    raise exception 'Belanjaku BALANCE checkout did not consume PIN and debit once';
  end if;
end $$;
select public.belanjaku_admin_process_order(repeat('d',64),'CANCEL','ops-admin','ops','belanjaku-cancel-00001','Cancel staging order');
select public.belanjaku_admin_process_order(repeat('d',64),'CANCEL','ops-admin','ops','belanjaku-cancel-00001','Cancel staging order');
do $$ begin
  if (select ledger_balance from public.accounts where user_id='belanja-user-b') <> 20000
    or (select payment_status from public.belanjaku_orders where id=repeat('d',64)) <> 'REFUNDED'
    or (select count(*) from public.wallet_ledger where idempotency_key='belanjaku-refund:'||repeat('d',64)) <> 1 then
    raise exception 'Belanjaku cancel refund was not exactly once';
  end if;
end $$;

-- Auto assignment and courier state transitions preserve the server-side order state.
insert into public.belanjaku_couriers(user_id,display_name,service_area_ids,is_active)
values('courier-test','Kurir Test',array['area-test'],true);
select public.belanjaku_admin_process_order(repeat('a',64),'CONFIRM','ops-admin','ops','belanjaku-confirm-0001','');
select public.belanjaku_admin_process_order(repeat('a',64),'ASSIGN_AUTO','ops-admin','ops','belanjaku-assign-0001','');
select public.belanjaku_courier_update_order(repeat('a',64),'courier-test','ACCEPT',false,'courier-accept-000001');
select public.belanjaku_courier_update_order(repeat('a',64),'courier-test','PICK_UP',false,'courier-pickup-000001');
select public.belanjaku_courier_update_order(repeat('a',64),'courier-test','START_DELIVERY',false,'courier-delivery-00001');
select public.belanjaku_courier_update_order(repeat('a',64),'courier-test','DELIVER',true,'courier-deliver-000001');
do $$ begin
  if (select status from public.belanjaku_orders where id=repeat('a',64)) <> 'DELIVERED'
    or (select payment_status from public.belanjaku_orders where id=repeat('a',64)) <> 'PAID' then
    raise exception 'Belanjaku courier transition failed';
  end if;
end $$;

select 'Belanjaku stock, checkout, ledger, refund and courier PostgreSQL tests passed' as result;

-- Minimal isolated equivalents of the pre-existing hybrid-backend tables used by the TriPay callback migration.
create table if not exists public.transactions (
  id uuid primary key default gen_random_uuid(),
  user_id text not null,
  provider_ref text not null unique,
  amount bigint not null check(amount>0),
  status text not null default 'PENDING' check(status in ('PENDING','PROCESSING','SUCCESS','FAILED')),
  provider_message text,
  provider_sn text,
  provider_event_id text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.provider_callback_events (
  event_id text primary key,
  provider_ref text not null,
  created_at timestamptz not null default now()
);

\ir ../../supabase/migrations/202612220006_tripay_wallet_ledger.sql
\ir ../../supabase/migrations/202701010001_tripay_topup_invoice.sql

-- TriPay SUCCESS callbacks credit accounts and append the ledger exactly once.
insert into public.accounts(user_id,ledger_balance,reserved_balance,account_status)
values('tripay-user-a',0,0,'active'),('tripay-user-b',0,0,'active');
insert into public.transactions(user_id,provider_ref,amount,status)
values('tripay-user-a','tripay-ref-ledger-001',15000,'PENDING'),
      ('tripay-user-b','tripay-ref-ledger-002',25000,'PENDING');
select public.record_payment_callback('tripay-ref-ledger-001','tripay-event-001','SUCCESS','paid','TRIPAY-SN-1',15000);
select public.record_payment_callback('tripay-ref-ledger-001','tripay-event-001','SUCCESS','paid','TRIPAY-SN-1',15000);
select public.record_payment_callback('tripay-ref-ledger-001','tripay-event-002','SUCCESS','paid','TRIPAY-SN-1',15000);
select public.record_payment_callback('tripay-ref-ledger-002','tripay-event-003','FAILED','failed','TRIPAY-SN-2',25000);
do $$ begin
  if (select ledger_balance from public.accounts where user_id='tripay-user-a') <> 15000
    or (select count(*) from public.wallet_ledger where idempotency_key like 'tripay-topup:%') <> 1
    or (select status from public.transactions where provider_ref='tripay-ref-ledger-001') <> 'SUCCESS'
    or (select ledger_balance from public.accounts where user_id='tripay-user-b') <> 0 then
    raise exception 'TriPay callback did not credit exactly once through ledger';
  end if;
end $$;

select 'TriPay callback ledger idempotency tests passed' as result;

-- Invoice persistence and request idempotency schema are additive.
insert into public.transactions(user_id,provider_ref,amount,status,idempotency_key,invoice_state,payment_method)
values('tripay-user-a','tripay-idem-001',20000,'PENDING','test-idempotency-key-0001','READY','QRIS');
do $$
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='transactions'
      and column_name='checkout_url'
  ) then raise exception 'Tripay checkout URL column missing'; end if;
  begin
    insert into public.transactions(user_id,provider_ref,amount,status,idempotency_key,payment_method)
    values('tripay-user-a','tripay-idem-002',20000,'PENDING','test-idempotency-key-0001','QRIS');
    raise exception 'duplicate user idempotency key was accepted';
  exception when unique_violation then null;
  end;
end
$$;
