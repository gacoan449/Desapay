begin;

do $$
declare
  reserved jsonb;
  retry jsonb;
  failed jsonb;
  reservation uuid;
  balance bigint;
  rupiah_reserved bigint;
  lot_early bigint;
  lot_late bigint;
  ledger_net bigint;
begin
  update public.coin_economy_settings
    set coin_to_idr_rate=10,max_coin_usage_percent=20,coin_expiry_days=30
    where singleton=true;
  insert into public.accounts(user_id,ledger_balance,reserved_balance,account_status)
    values('coin-tender-user',10000,0,'active')
    on conflict(user_id) do update set ledger_balance=excluded.ledger_balance,
      reserved_balance=0,account_status='active';
  insert into public.coin_accounts(user_id,balance)
    values('coin-tender-user',100)
    on conflict(user_id) do update set balance=excluded.balance;
  insert into public.coin_lots(user_id,source,source_ref,original_amount,remaining_amount,expires_at)
    values
      ('coin-tender-user','GAME','tender-lot-early',30,30,now()+interval '1 day'),
      ('coin-tender-user','GAME','tender-lot-late',70,70,now()+interval '10 days')
    on conflict(user_id,source,source_ref) do update set
      original_amount=excluded.original_amount,remaining_amount=excluded.remaining_amount,
      expires_at=excluded.expires_at;
  insert into public.coin_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
    values('coin-tender-user',100,'ADJUSTMENT','test','tender-seed','coin-tender-seed-000001','{}'::jsonb)
    on conflict(idempotency_key) do nothing;

  reserved:=public.coin_reserve_purchase(
    'coin-tender-user','coin-tender-tx-0001','PPOB',10000,50,'coin-tender-request-000001'
  );
  retry:=public.coin_reserve_purchase(
    'coin-tender-user','coin-tender-tx-0001','PPOB',10000,50,'coin-tender-request-000001'
  );
  if (reserved->>'coins')::bigint<>50 or (reserved->>'discount_idr')::bigint<>500
    or (reserved->>'rupiah_amount')::bigint<>9500 or (retry->>'reused')::boolean is not true then
    raise exception 'coin_tender_reservation_or_idempotency_failed: %, %',reserved,retry;
  end if;
  reservation:=(reserved->>'reservation_id')::uuid;
  select lot_id into lot_early from public.coin_lots
    where user_id='coin-tender-user' and source_ref='tender-lot-early';
  select lot_id into lot_late from public.coin_lots
    where user_id='coin-tender-user' and source_ref='tender-lot-late';
  if (select remaining_amount from public.coin_lots where lot_id=lot_early)<>0
    or (select remaining_amount from public.coin_lots where lot_id=lot_late)<>50 then
    raise exception 'coin_tender_fifo_failed';
  end if;

  perform public.coin_settle_purchase(reservation,false);
  failed:=public.coin_refund_purchase(reservation,'provider-failure:'||reservation::text);
  if (failed->>'reused')::boolean is not true then
    raise exception 'coin_tender_failure_refund_not_idempotent: %',failed;
  end if;
  select balance into balance from public.coin_accounts where user_id='coin-tender-user';
  select reserved_balance into rupiah_reserved from public.accounts where user_id='coin-tender-user';
  select coalesce(sum(amount),0) into ledger_net from public.coin_ledger where user_id='coin-tender-user';
  if balance<>100 or rupiah_reserved<>0 or ledger_net<>100 then
    raise exception 'coin_tender_refund_reconciliation_failed: balance %, reserved %, ledger %',
      balance,rupiah_reserved,ledger_net;
  end if;

  begin
    perform public.coin_reserve_purchase(
      'coin-tender-user','coin-tender-tx-0001','PPOB',10000,49,'coin-tender-request-000001'
    );
    raise exception 'coin_tender_idempotency_payload_change_accepted';
  exception when unique_violation then null; end;

  begin
    perform public.coin_reserve_purchase(
      'coin-tender-user','coin-tender-tx-insufficient','PPOB',20000,50,'coin-tender-request-000002'
    );
    raise exception 'expected_insufficient_main_wallet';
  exception when sqlstate '22003' then null; end;
end;
$$;


do $
begin
  if has_function_privilege('anon','public.coin_reserve_purchase(text,text,text,bigint,bigint,text)','EXECUTE')
    or has_function_privilege('authenticated','public.coin_reserve_purchase(text,text,text,bigint,bigint,text)','EXECUTE')
    or not has_function_privilege('service_role','public.coin_reserve_purchase(text,text,text,bigint,bigint,text)','EXECUTE')
    or has_function_privilege('anon','public.coin_settle_purchase(uuid,boolean)','EXECUTE')
    or has_function_privilege('authenticated','public.coin_settle_purchase(uuid,boolean)','EXECUTE')
    or not has_function_privilege('service_role','public.coin_settle_purchase(uuid,boolean)','EXECUTE')
    or has_function_privilege('anon','public.coin_refund_purchase(uuid,text)','EXECUTE')
    or has_function_privilege('authenticated','public.coin_refund_purchase(uuid,text)','EXECUTE')
    or not has_function_privilege('service_role','public.coin_refund_purchase(uuid,text)','EXECUTE') then
    raise exception 'coin_purchase_rpc_execute_privileges_invalid';
  end if;
end;
$;


rollback;
