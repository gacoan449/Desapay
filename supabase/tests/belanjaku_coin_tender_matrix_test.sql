begin;

do $$
declare
  cod_plain jsonb;
  cod_coin jsonb;
  balance_plain jsonb;
  balance_coin jsonb;
  balance_after bigint;
  coins_after bigint;
  oid_cod_coin text:=encode(public.digest('belanjaku-matrix-cod-coin','sha256'),'hex');
  oid_cod_plain text:=encode(public.digest('belanjaku-matrix-cod-plain','sha256'),'hex');
  oid_balance_plain text:=encode(public.digest('belanjaku-matrix-balance-plain','sha256'),'hex');
begin
  update public.coin_economy_settings
    set coin_to_idr_rate=10,max_coin_usage_percent=20,coin_expiry_days=30
    where singleton=true;
  insert into public.belanjaku_settings(singleton,release_enabled,shipping_fee)
    values(true,true,0)
    on conflict(singleton) do update set release_enabled=true,shipping_fee=0;
  insert into public.belanjaku_delivery_areas(id,name,subdistrict,is_active)
    values('tender-matrix-area','Area Matrix','Desa Matrix',true)
    on conflict(id) do update set is_active=true;

  insert into public.belanjaku_products(id,name,unit,price,stock,is_active,status) values
    ('tender-cod-plain','COD Plain','pcs',10000,5,true,'available'),
    ('tender-cod-coin','COD Coin','pcs',10000,5,true,'available'),
    ('tender-balance-plain','Balance Plain','pcs',10000,5,true,'available'),
    ('tender-balance-coin','Balance Coin','pcs',10000,5,true,'available')
    on conflict(id) do update set price=excluded.price,stock=5,is_active=true,status='available';

  -- COD without coins: no wallet debit and no coin redemption row.
  insert into public.accounts(user_id,ledger_balance,reserved_balance,account_status)
    values('matrix-cod-plain',20000,0,'active')
    on conflict(user_id) do update set ledger_balance=excluded.ledger_balance,reserved_balance=0,account_status='active';
  cod_plain:=public.belanjaku_create_order(
    'matrix-cod-plain','eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee',repeat('1',64),oid_cod_plain,
    'COD','tender-matrix-area','Jalan Matrix Nomor 1','081234567890',null,
    '[{"productId":"tender-cod-plain","quantity":1}]'::jsonb,null,'COD Plain',0,'belanjaku:matrix-cod-plain-0001'
  );
  select ledger_balance into balance_after from public.accounts where user_id='matrix-cod-plain';
  if (cod_plain->>'total')::bigint<>10000 or balance_after<>20000
    or exists(select 1 from public.coin_cod_redemptions where tx_ref=oid_cod_plain) then
    raise exception 'COD without coins failed: %, balance %',cod_plain,balance_after;
  end if;

  -- COD with coins: only coins are spent; Rupiah balance remains untouched.
  insert into public.accounts(user_id,ledger_balance,reserved_balance,account_status)
    values('matrix-cod-coin',20000,0,'active')
    on conflict(user_id) do update set ledger_balance=excluded.ledger_balance,reserved_balance=0,account_status='active';
  insert into public.coin_accounts(user_id,balance) values('matrix-cod-coin',100)
    on conflict(user_id) do update set balance=100;
  insert into public.coin_lots(user_id,source,source_ref,original_amount,remaining_amount,expires_at)
    values('matrix-cod-coin','GAME','matrix-cod-lot',100,100,now()+interval '10 days')
    on conflict(user_id,source,source_ref) do update set original_amount=100,remaining_amount=100,expires_at=now()+interval '10 days';
  insert into public.coin_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
    values('matrix-cod-coin',100,'ADJUSTMENT','test','matrix-cod-seed','matrix-cod-seed-000001','{}'::jsonb)
    on conflict(idempotency_key) do nothing;
  cod_coin:=public.belanjaku_create_order(
    'matrix-cod-coin','dddddddddddddddddddddddddddddddd',repeat('2',64),oid_cod_coin,
    'COD','tender-matrix-area','Jalan Matrix Nomor 2','081234567890',null,
    '[{"productId":"tender-cod-coin","quantity":1}]'::jsonb,null,'COD Coin',50,'belanjaku:matrix-cod-coin-0001'
  );
  select ledger_balance into balance_after from public.accounts where user_id='matrix-cod-coin';
  select balance into coins_after from public.coin_accounts where user_id='matrix-cod-coin';
  if (cod_coin->>'total')::bigint<>9500 or (cod_coin->>'discount')::bigint<>500
    or balance_after<>20000 or coins_after<>50 then
    raise exception 'COD with coins failed: %, Rupiah %, coins %',cod_coin,balance_after,coins_after;
  end if;
  perform public.belanjaku_admin_process_order(
    oid_cod_coin,'CANCEL','matrix-admin','super_admin','matrix-cod-cancel-0001','test refund'
  );
  select balance into coins_after from public.coin_accounts where user_id='matrix-cod-coin';
  if coins_after<>100 or (select status from public.coin_cod_redemptions where tx_ref=oid_cod_coin)<>'REFUNDED' then
    raise exception 'COD coin refund failed: coins %',coins_after;
  end if;
  perform public.coin_refund_cod_purchase(oid_cod_coin,'belanjaku-cod-refund-retry:'||oid_cod_coin);
  select balance into coins_after from public.coin_accounts where user_id='matrix-cod-coin';
  if coins_after<>100 then
    raise exception 'COD coin retry refund duplicated: coins %',coins_after;
  end if;

  -- BALANCE without coins: Rupiah wallet pays the full total.
  insert into public.accounts(user_id,ledger_balance,reserved_balance,account_status)
    values('matrix-balance-plain',20000,0,'active')
    on conflict(user_id) do update set ledger_balance=excluded.ledger_balance,reserved_balance=0,account_status='active';
  insert into public.purchase_pin_authorizations(token_hash,user_id,purpose,request_id,sku,customer_no,expires_at)
    values(repeat('3',64),'matrix-balance-plain','belanjaku','cccccccccccccccccccccccccccccccc',
      'BELANJAKU_BALANCE',repeat('4',64),now()+interval '2 minutes');
  balance_plain:=public.belanjaku_create_order(
    'matrix-balance-plain','cccccccccccccccccccccccccccccccc',repeat('4',64),oid_balance_plain,
    'BALANCE','tender-matrix-area','Jalan Matrix Nomor 3','081234567890',null,
    '[{"productId":"tender-balance-plain","quantity":1}]'::jsonb,repeat('3',64),'Balance Plain',0,'belanjaku:matrix-balance-plain-0001'
  );
  select ledger_balance into balance_after from public.accounts where user_id='matrix-balance-plain';
  if (balance_plain->>'total')::bigint<>10000 or balance_after<>10000
    or (select payment_status from public.belanjaku_orders where id=oid_balance_plain)<>'PAID' then
    raise exception 'BALANCE without coins failed: %, wallet %',balance_plain,balance_after;
  end if;

  -- BALANCE with coins is covered by coin_purchase_tender_test.sql, including
  -- atomic Rupiah+coin debit and cancellation refund.
end;
$$;

rollback;
