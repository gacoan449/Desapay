#!/usr/bin/env bash
set -euo pipefail

psql -v ON_ERROR_STOP=1 <<'SQL'
insert into public.coin_accounts(user_id,balance)
values ('coin-race-user',100)
on conflict(user_id) do update set balance=100;
insert into public.coin_lots(user_id,source,source_ref,original_amount,remaining_amount,expires_at)
values ('coin-race-user','GAME','coin-race-lot',100,100,now()+interval '10 days')
on conflict(user_id,source,source_ref) do update
set original_amount=100,remaining_amount=100,expires_at=excluded.expires_at;
insert into public.coin_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
values ('coin-race-user',100,'ADJUSTMENT','test','race-seed','coin-race-seed-000001','{}'::jsonb)
on conflict(idempotency_key) do nothing;
select public.coin_upsert_voucher_catalog(
  'coin-race-voucher','Concurrent voucher','race test',60,true
);
insert into public.accounts(user_id,ledger_balance,reserved_balance,account_status)
values ('main-race-user',10000,0,'active')
on conflict(user_id) do update set ledger_balance=10000,reserved_balance=0,account_status='active';
insert into public.coin_accounts(user_id,balance)
values ('main-race-user',0)
on conflict(user_id) do update set balance=0;
SQL

set +e
psql -v ON_ERROR_STOP=1 -c "select public.coin_request_voucher('coin-race-user','coin-race-voucher','coin-race-request-000001');" >/tmp/coin-race-a.log 2>&1 &
pid_a=$!
psql -v ON_ERROR_STOP=1 -c "select public.coin_request_voucher('coin-race-user','coin-race-voucher','coin-race-request-000002');" >/tmp/coin-race-b.log 2>&1 &
pid_b=$!
wait "$pid_a"; status_a=$?
wait "$pid_b"; status_b=$?
set -e

if [[ "$status_a" -eq "$status_b" ]]; then
  cat /tmp/coin-race-a.log /tmp/coin-race-b.log
  echo "Expected exactly one concurrent voucher debit to succeed." >&2
  exit 1
fi
if [[ "$status_a" -ne 0 ]]; then grep -q "insufficient_coins" /tmp/coin-race-a.log; fi
if [[ "$status_b" -ne 0 ]]; then grep -q "insufficient_coins" /tmp/coin-race-b.log; fi

psql -v ON_ERROR_STOP=1 <<'SQL'
do $$
declare b bigint; n integer; spent bigint;
begin
  select balance into b from public.coin_accounts where user_id='coin-race-user';
  select count(*) into n from public.coin_voucher_redemptions
    where user_id='coin-race-user' and voucher_id='coin-race-voucher';
  select coalesce(sum(-amount),0) into spent from public.coin_ledger
    where user_id='coin-race-user' and entry_type='SPEND'
      and reference_type='voucher' and reference_id='coin-race-voucher';
  if b<>40 or n<>1 or spent<>60 then
    raise exception 'concurrent voucher overspend detected: balance %, requests %, spend %',b,n,spent;
  end if;
end;
$$;
SQL

set +e
psql -v ON_ERROR_STOP=1 -c "select public.coin_reserve_purchase('main-race-user','main-race-tx-0001','PPOB',7000,0,'main-race-request-000001');" >/tmp/main-race-a.log 2>&1 &
pid_a=$!
psql -v ON_ERROR_STOP=1 -c "select public.coin_reserve_purchase('main-race-user','main-race-tx-0002','PPOB',7000,0,'main-race-request-000002');" >/tmp/main-race-b.log 2>&1 &
pid_b=$!
wait "$pid_a"; status_a=$?
wait "$pid_b"; status_b=$?
set -e

if [[ "$status_a" -eq "$status_b" ]]; then
  cat /tmp/main-race-a.log /tmp/main-race-b.log
  echo "Expected exactly one concurrent Rupiah reservation to succeed." >&2
  exit 1
fi
if [[ "$status_a" -ne 0 ]]; then grep -q "insufficient_available_balance" /tmp/main-race-a.log; fi
if [[ "$status_b" -ne 0 ]]; then grep -q "insufficient_available_balance" /tmp/main-race-b.log; fi

psql -v ON_ERROR_STOP=1 <<'SQL'
do $$
declare reserved bigint; n integer;
begin
  select reserved_balance into reserved from public.accounts where user_id='main-race-user';
  select count(*) into n from public.coin_purchase_reservations
    where user_id='main-race-user' and purchase_type='PPOB';
  if reserved<>7000 or n<>1 then
    raise exception 'concurrent Rupiah overspend detected: reserved %, reservations %',reserved,n;
  end if;
end;
$$;
SQL
