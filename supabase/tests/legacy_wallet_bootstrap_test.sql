\set ON_ERROR_STOP on
begin;
insert into public.accounts(user_id,ledger_balance,reserved_balance,account_status)
values ('wallet-bootstrap-existing',777,0,'active')
on conflict(user_id) do nothing;

select public.import_legacy_wallet_account(
  'wallet-bootstrap-test',123456,'active','2026-12-24T10:00:00Z',repeat('a',64)
);
do $$
declare a public.accounts%rowtype; l bigint; m bigint;
begin
  select * into a from public.accounts where user_id='wallet-bootstrap-test';
  if not found or a.ledger_balance<>123456 or a.reserved_balance<>0 or a.account_status<>'active' then
    raise exception 'legacy wallet account import mismatch';
  end if;
  select count(*) into l from public.wallet_ledger
    where user_id='wallet-bootstrap-test' and entry_type='OPENING_BALANCE'
      and idempotency_key='wallet-opening:firestore:wallet-bootstrap-test';
  if l<>1 then raise exception 'opening ledger entry missing or duplicated'; end if;
  select count(*) into m from public.wallet_account_migrations where user_id='wallet-bootstrap-test';
  if m<>1 then raise exception 'migration marker missing or duplicated'; end if;
end $$;

select public.import_legacy_wallet_account(
  'wallet-bootstrap-test',123456,'active','2026-12-24T10:00:00Z',repeat('a',64)
);
do $$
begin
  if (select count(*) from public.wallet_ledger where user_id='wallet-bootstrap-test')<>1 then
    raise exception 'idempotent retry duplicated opening ledger';
  end if;
  if (select ledger_balance from public.accounts where user_id='wallet-bootstrap-existing')<>777 then
    raise exception 'existing account changed';
  end if;
end $$;
rollback;
