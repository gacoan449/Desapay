begin;

do $$
declare
  reserved jsonb;
  retry jsonb;
  failed jsonb;
  reservation uuid;
  v_coin_balance bigint;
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
  select ca.balance into v_coin_balance from public.coin_accounts ca where ca.user_id='coin-tender-user';
  select reserved_balance into rupiah_reserved from public.accounts where user_id='coin-tender-user';
  select coalesce(sum(amount),0) into ledger_net from public.coin_ledger where user_id='coin-tender-user';
  if v_coin_balance<>100 or rupiah_reserved<>0 or ledger_net<>100 then
    raise exception 'coin_tender_refund_reconciliation_failed: balance %, reserved %, ledger %',
      v_coin_balance,rupiah_reserved,ledger_net;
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



do $$
declare
  ppob_result jsonb;
  ppob_tx uuid;
  callback_result jsonb;
  duplicate_callback jsonb;
  order_result jsonb;
  order_result_after_cancel jsonb;
  order_id text := repeat('9',64);
  ppob_balance bigint;
  ppob_reserved bigint;
  ppob_coins bigint;
  belanjaku_balance bigint;
  belanjaku_coins bigint;
begin
  -- PPOB: coin debit + Rupiah reserve are atomic; FAILED provider result refunds both.
  insert into public.accounts(user_id,ledger_balance,reserved_balance,account_status)
    values('coin-ppob-user',10000,0,'active');
  insert into public.coin_accounts(user_id,balance) values('coin-ppob-user',100);
  insert into public.coin_lots(user_id,source,source_ref,original_amount,remaining_amount,expires_at)
    values('coin-ppob-user','GAME','coin-ppob-lot',100,100,now()+interval '10 days');
  insert into public.coin_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
    values('coin-ppob-user',100,'ADJUSTMENT','test','coin-ppob-seed','coin-ppob-seed-000001','{}'::jsonb);
  insert into public.purchase_pin_authorizations(token_hash,user_id,purpose,request_id,sku,customer_no,expires_at)
    values(repeat('c',64),'coin-ppob-user','ppob','ppob-coin-request-000001',
      'SKU-COIN','081234567890',now()+interval '2 minutes');

  ppob_result:=public.reserve_ppob_purchase(
    'coin-ppob-user','ppob-coin-request-000001',repeat('a',64),
    'dp-coin-user-ppob-000001','SKU-COIN','081234567890','PPOB Coin Test',
    10000,repeat('c',64),50
  );
  ppob_tx:=(ppob_result->>'id')::uuid;
  if (ppob_result->>'coinAmount')::bigint<>50
    or (ppob_result->>'coinDiscountIdr')::bigint<>500 then
    raise exception 'PPOB coin reservation result incorrect: %',ppob_result;
  end if;

  callback_result:=public.record_ppob_provider_result(
    ppob_tx,'coin-ppob-failed-event-0001',repeat('e',64),'FAILED',
    'FAILED',null,'synthetic provider failure','{}'::jsonb
  );
  duplicate_callback:=public.record_ppob_provider_result(
    ppob_tx,'coin-ppob-failed-event-0001',repeat('e',64),'FAILED',
    'FAILED',null,'synthetic provider failure','{}'::jsonb
  );
  select ledger_balance,reserved_balance into ppob_balance,ppob_reserved
    from public.accounts where user_id='coin-ppob-user';
  select balance into ppob_coins from public.coin_accounts where user_id='coin-ppob-user';
  if callback_result->>'status'<>'FAILED'
    or (duplicate_callback->>'duplicate')::boolean is not true
    or ppob_balance<>10000 or ppob_reserved<>0 or ppob_coins<>100 then
    raise exception 'PPOB failure auto-refund/idempotency failed: %, %, wallet %, reserved %, coins %',
      callback_result,duplicate_callback,ppob_balance,ppob_reserved,ppob_coins;
  end if;

  -- Belanjaku: server-side coin discount is reflected in total and cancelled orders refund both ledgers.
  insert into public.belanjaku_settings(singleton,release_enabled,shipping_fee)
    values(true,true,0)
    on conflict(singleton) do update set release_enabled=true,shipping_fee=0;
  insert into public.belanjaku_delivery_areas(id,name,subdistrict,is_active)
    values('coin-test-area','Area Test','Desa Test',true);
  insert into public.belanjaku_products(id,name,unit,price,stock,is_active,status)
    values('coin-test-product','Produk Test','pcs',10000,5,true,'available');
  insert into public.accounts(user_id,ledger_balance,reserved_balance,account_status)
    values('coin-belanjaku-user',15000,0,'active');
  insert into public.coin_accounts(user_id,balance) values('coin-belanjaku-user',100);
  insert into public.coin_lots(user_id,source,source_ref,original_amount,remaining_amount,expires_at)
    values('coin-belanjaku-user','GAME','coin-belanjaku-lot',100,100,now()+interval '10 days');
  insert into public.coin_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
    values('coin-belanjaku-user',100,'ADJUSTMENT','test','coin-belanjaku-seed','coin-belanjaku-seed-000001','{}'::jsonb);
  insert into public.purchase_pin_authorizations(token_hash,user_id,purpose,request_id,sku,customer_no,expires_at)
    values(repeat('f',64),'coin-belanjaku-user','belanjaku',
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa','BELANJAKU_BALANCE',repeat('b',64),now()+interval '2 minutes');

  order_result:=public.belanjaku_create_order(
    'coin-belanjaku-user','aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',repeat('b',64),order_id,
    'BALANCE','coin-test-area','Jalan Uji Nomor 1','081234567890',null,
    '[{"productId":"coin-test-product","quantity":1}]'::jsonb,
    repeat('f',64),'Synthetic User',50,'belanjaku-coin-request-000001'
  );
  select ledger_balance into belanjaku_balance from public.accounts where user_id='coin-belanjaku-user';
  select balance into belanjaku_coins from public.coin_accounts where user_id='coin-belanjaku-user';
  if (order_result->>'total')::bigint<>9500
    or (order_result->>'discount')::bigint<>500
    or belanjaku_balance<>5500 or belanjaku_coins<>50 then
    raise exception 'Belanjaku coin tender amount/discount incorrect: %, wallet %, coins %',
      order_result,belanjaku_balance,belanjaku_coins;
  end if;

  perform public.belanjaku_admin_process_order(
    order_id,'CANCEL','synthetic-admin','super_admin',
    'belanjaku-cancel-key-000001','synthetic cancellation'
  );
  order_result_after_cancel:=public.belanjaku_admin_process_order(
    order_id,'CANCEL','synthetic-admin','super_admin',
    'belanjaku-cancel-key-000001','synthetic cancellation'
  );
  select ledger_balance into belanjaku_balance from public.accounts where user_id='coin-belanjaku-user';
  select balance into belanjaku_coins from public.coin_accounts where user_id='coin-belanjaku-user';
  if belanjaku_balance<>15000 or belanjaku_coins<>100
    or (select payment_status from public.belanjaku_orders where id=order_id)<>'REFUNDED'
    or (select status from public.coin_purchase_reservations
        where purchase_type='BELANJAKU' and tx_ref=order_id)<>'REFUNDED' then
    raise exception 'Belanjaku cancellation auto-refund failed: %, wallet %, coins %',
      order_result_after_cancel,belanjaku_balance,belanjaku_coins;
  end if;
end;
$$;


do $$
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
$$;


rollback;
