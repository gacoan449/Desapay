-- Atomic integration of PostgreSQL coin wallet into PPOB and Belanjaku.
-- All coin/Rupiah mutations execute in the calling PostgreSQL transaction.
drop function if exists public.reserve_ppob_purchase(text,text,text,text,text,text,text,bigint,text);
create or replace function public.reserve_ppob_purchase(
  p_user_id text,
  p_idempotency_key text,
  p_request_hash text,
  p_ref_id text,
  p_sku text,
  p_customer_no text,
  p_product_name text,
  p_amount bigint,
  p_authorization_hash text,p_coin_amount bigint default 0
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_existing public.wallet_provider_transactions%rowtype;
  v_auth public.purchase_pin_authorizations%rowtype;
  v_account public.accounts%rowtype;
  v_coin jsonb;
  v_rupiah bigint;
  v_tx public.wallet_provider_transactions%rowtype;
begin
  if p_user_id is null or length(p_user_id) not between 1 and 128
    or p_request_hash is null or p_authorization_hash is null
    or p_idempotency_key is null or length(p_idempotency_key) not between 1 and 128
    or p_request_hash !~ '^[a-f0-9]{64}$'
    or p_ref_id !~ '^[A-Za-z0-9_-]{8,180}$'
    or p_sku is null or length(p_sku) not between 1 and 100
    or p_customer_no is null or length(p_customer_no) not between 1 and 100
    or p_amount is null or p_amount <= 0 or p_amount > 100000000
    or coalesce(p_coin_amount,0)<0
    or p_authorization_hash !~ '^[a-f0-9]{64}$' then
    raise exception 'invalid_ppob_purchase' using errcode = '22023';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(p_user_id || ':' || p_idempotency_key, 0)
  );
  select * into v_existing from public.wallet_provider_transactions
    where user_id=p_user_id and idempotency_key=p_idempotency_key for update;
  if found then
    if v_existing.request_hash <> p_request_hash then
      raise exception 'idempotency_conflict' using errcode = '23505';
    end if;
    return jsonb_build_object(
      'id',v_existing.id,'ref_id',v_existing.ref_id,'status',v_existing.status,
      'amount',v_existing.amount,'debit_applied',v_existing.debit_applied,
      'reused',true,'provider_response',v_existing.provider_response
    );
  end if;

  select * into v_auth from public.purchase_pin_authorizations
    where token_hash=p_authorization_hash for update;
  if not found or v_auth.user_id <> p_user_id or v_auth.purpose <> 'ppob'
    or v_auth.request_id <> p_idempotency_key or v_auth.sku <> p_sku
    or v_auth.customer_no <> p_customer_no or v_auth.expires_at <= now()
    or v_auth.consumed_at is not null then
    raise exception 'pin_authorization_invalid_or_consumed' using errcode = '42501';
  end if;

  select * into v_account from public.accounts where user_id=p_user_id for update;
  if not found then raise exception 'wallet_account_not_found' using errcode = 'P0002'; end if;
  if v_account.account_status <> 'active' then
    raise exception 'wallet_account_not_active' using errcode = '42501';
  end if;
  v_coin:=public.coin_reserve_purchase(p_user_id,p_ref_id,'PPOB',p_amount,coalesce(p_coin_amount,0),'ppob:'||encode(public.digest(p_idempotency_key,'sha256'),'hex'));
  v_rupiah:=(v_coin->>'rupiah_amount')::bigint;

  insert into public.wallet_provider_transactions(
    user_id,idempotency_key,request_hash,ref_id,sku,customer_no,product_name,
    amount,reserved_amount,status
  ) values (
    p_user_id,p_idempotency_key,p_request_hash,p_ref_id,p_sku,p_customer_no,
    left(coalesce(p_product_name,''),200),p_amount,v_rupiah,'RESERVED'
  ) returning * into v_tx;

  update public.purchase_pin_authorizations set consumed_at=now()
    where token_hash=p_authorization_hash and consumed_at is null;
  if not found then raise exception 'pin_authorization_invalid_or_consumed' using errcode = '42501'; end if;

  return jsonb_build_object(
    'id',v_tx.id,'ref_id',v_tx.ref_id,'status',v_tx.status,'amount',v_tx.amount,
    'debit_applied',false,'reused',false,
    'saldoAkhir',v_account.ledger_balance-v_account.reserved_balance-v_rupiah,
    'coinAmount',(v_coin->>'coins')::bigint,'coinDiscountIdr',(v_coin->>'discount_idr')::bigint
  );
end;
$$;
create or replace function public.record_ppob_provider_result(
  p_transaction_id uuid,
  p_event_id text,
  p_payload_hash text,
  p_outcome text,
  p_provider_status text default null,
  p_provider_reference text default null,
  p_message text default null,
  p_response jsonb default '{}'::jsonb
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_tx public.wallet_provider_transactions%rowtype;
  v_account public.accounts%rowtype;
  v_inserted bigint;
  v_next_status text;
  v_saldo bigint;
  v_coin_reservation uuid;
begin
  if p_event_id is null or length(p_event_id) not between 1 and 200
    or p_payload_hash !~ '^[a-f0-9]{64}$'
    or p_outcome not in ('SUCCESS','FAILED','PENDING','UNKNOWN') then
    raise exception 'invalid_provider_event' using errcode='22023';
  end if;
  select * into v_tx from public.wallet_provider_transactions
    where id=p_transaction_id for update;
  if not found then raise exception 'transaction_not_found' using errcode='P0002'; end if;

  insert into public.provider_event_inbox(provider,transaction_id,event_id,payload_hash)
    values(v_tx.provider,p_transaction_id,p_event_id,p_payload_hash)
    on conflict(provider,event_id) do nothing returning id into v_inserted;
  if v_inserted is null then
    return jsonb_build_object('success',true,'duplicate',true,'status',v_tx.status);
  end if;

  if v_tx.status in ('SUCCEEDED','FAILED','REVERSED') then
    return jsonb_build_object('success',true,'ignoredTerminal',true,'status',v_tx.status);
  end if;

  if p_outcome in ('PENDING','UNKNOWN') then
    v_next_status := case when p_outcome='PENDING' then 'PENDING_PROVIDER' else 'UNKNOWN' end;
    update public.wallet_provider_transactions set status=v_next_status,
      provider_status=left(coalesce(p_provider_status,''),80),
      provider_reference=left(coalesce(p_provider_reference,''),180),
      provider_message=left(coalesce(p_message,''),500),
      provider_response=coalesce(p_response,'{}'::jsonb),updated_at=now()
      where id=p_transaction_id;
    return jsonb_build_object('success',true,'status',v_next_status,'reserved',true);
  end if;

  select * into v_account from public.accounts where user_id=v_tx.user_id for update;
  if not found then
    update public.wallet_provider_transactions set status='MANUAL_REVIEW',provider_message='wallet_account_not_found',updated_at=now() where id=p_transaction_id;
    return jsonb_build_object('success',false,'status','MANUAL_REVIEW');
  end if;
  select reservation_id into v_coin_reservation from public.coin_purchase_reservations where purchase_type='PPOB' and tx_ref=v_tx.ref_id;
  if v_account.reserved_balance < v_tx.reserved_amount then
    update public.wallet_provider_transactions set status='MANUAL_REVIEW',
      provider_status=left(coalesce(p_provider_status,''),80),
      provider_message='wallet_reservation_inconsistent',updated_at=now()
      where id=p_transaction_id;
    return jsonb_build_object('success',false,'status','MANUAL_REVIEW');
  end if;

  if p_outcome='SUCCESS' then
    if v_coin_reservation is not null then
      perform public.coin_settle_purchase(v_coin_reservation,true);
      select ledger_balance into v_saldo from public.accounts where user_id=v_tx.user_id;
    else
    if v_account.ledger_balance < v_tx.amount then
      update public.wallet_provider_transactions set status='MANUAL_REVIEW',
        provider_message='wallet_balance_below_reserved_amount',updated_at=now()
        where id=p_transaction_id;
      return jsonb_build_object('success',false,'status','MANUAL_REVIEW');
    end if;
    update public.accounts set ledger_balance=ledger_balance-v_tx.amount,
      reserved_balance=reserved_balance-v_tx.reserved_amount,
      version=version+1,updated_at=now() where user_id=v_tx.user_id
      returning ledger_balance into v_saldo;
    insert into public.wallet_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
      values(v_tx.user_id,-v_tx.amount,'PPOB_PURCHASE','provider_transaction',v_tx.id::text,
        'ppob-debit:'||v_tx.id::text,
        jsonb_build_object('provider',v_tx.provider,'ref_id',v_tx.ref_id,'sku',v_tx.sku));
    end if;
    update public.wallet_provider_transactions set status='SUCCEEDED',debit_applied=true,
      reserved_amount=0,provider_status=left(coalesce(p_provider_status,''),80),
      provider_reference=left(coalesce(p_provider_reference,''),180),
      provider_message=left(coalesce(p_message,''),500),
      provider_response=coalesce(p_response,'{}'::jsonb),
      completed_at=now(),updated_at=now() where id=p_transaction_id;
    return jsonb_build_object('success',true,'status','SUCCEEDED','saldoAkhir',v_saldo);
  end if;

  if v_coin_reservation is not null then
    perform public.coin_refund_purchase(v_coin_reservation,'ppob-failure:'||v_tx.id::text);
  else
    update public.accounts set reserved_balance=reserved_balance-v_tx.reserved_amount,
      version=version+1,updated_at=now() where user_id=v_tx.user_id;
  end if;
  update public.wallet_provider_transactions set status='FAILED',reserved_amount=0,
    provider_status=left(coalesce(p_provider_status,''),80),
    provider_reference=left(coalesce(p_provider_reference,''),180),
    provider_message=left(coalesce(p_message,''),500),
    provider_response=coalesce(p_response,'{}'::jsonb),
    completed_at=now(),updated_at=now() where id=p_transaction_id;
  return jsonb_build_object('success',true,'status','FAILED','reserved',false);
end;
$$;
drop function if exists public.belanjaku_create_order(text,text,text,text,text,text,text,text,text,jsonb,text,text);
create or replace function public.coin_refund_purchase(p_reservation_id uuid,p_refund_key text)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare r public.coin_purchase_reservations%rowtype; a record; v_ledger bigint; v_restore bigint; v_balance bigint; v_account public.accounts%rowtype; v_existing public.coin_refund_requests%rowtype; v_existing public.coin_refund_requests%rowtype;
begin
 if p_refund_key is null or length(p_refund_key) not between 8 and 160 then raise exception 'invalid_refund_key' using errcode='22023'; end if;
 select * into r from public.coin_purchase_reservations where reservation_id=p_reservation_id for update;
 if not found then raise exception 'coin_reservation_not_found' using errcode='P0002'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('refund:'||p_refund_key,0));
 select * into v_existing from public.coin_refund_requests where idempotency_key=p_refund_key;
 if found then
  if v_existing.reservation_id<>p_reservation_id then
    raise exception 'coin_refund_idempotency_conflict' using errcode='23505';
  end if;
  return jsonb_build_object('success',true,'reused',true,'status','REFUNDED','restored_coins',v_existing.restored_coins);
 end if;
 select * into v_account from public.accounts where user_id=r.user_id for update;
 if not found then raise exception 'wallet_account_not_found' using errcode='P0002'; end if;
 insert into public.coin_accounts(user_id) values(r.user_id) on conflict do nothing;
 perform 1 from public.coin_accounts where user_id=r.user_id for update;
 if r.status='RESERVED' then
  update public.accounts set reserved_balance=reserved_balance-r.rupiah_amount,version=version+1,updated_at=now()
   where user_id=r.user_id and reserved_balance>=r.rupiah_amount;
  if not found then raise exception 'wallet_reservation_inconsistent' using errcode='23514'; end if;
 elsif r.status='SETTLED' then
  update public.accounts set ledger_balance=ledger_balance+r.rupiah_amount,version=version+1,updated_at=now()
   where user_id=r.user_id;
  insert into public.wallet_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
   values(r.user_id,r.rupiah_amount,case r.purchase_type when 'PPOB' then 'PPOB_REFUND' else 'BELANJAKU_REFUND' end,
    lower(r.purchase_type),r.tx_ref,'coin-rupiah-refund:'||p_refund_key,jsonb_build_object('reservation_id',p_reservation_id));
 end if;
 v_restore:=0;
 for a in select x.*,l.expires_at from public.coin_lot_allocations x join public.coin_lots l on l.lot_id=x.lot_id
   where x.user_id=r.user_id and x.purchase_type=r.purchase_type and x.tx_ref=r.tx_ref
   and x.refunded_amount<x.amount order by l.expires_at,x.lot_id for update of l,x
 loop
  if a.expires_at>now() then
   update public.coin_lots set remaining_amount=remaining_amount+(a.amount-a.refunded_amount) where lot_id=a.lot_id;
   v_restore:=v_restore+(a.amount-a.refunded_amount);
  end if;
  update public.coin_lot_allocations set refunded_amount=amount where id=a.id;
 end loop;
 if v_restore>0 then
  update public.coin_accounts set balance=balance+v_restore,updated_at=now() where user_id=r.user_id returning balance into v_balance;
  insert into public.coin_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
   values(r.user_id,v_restore,'REFUND',lower(r.purchase_type),r.tx_ref,'coin-refund:'||p_refund_key,
    jsonb_build_object('reservation_id',p_reservation_id,'expired_lot_coins_not_restored',r.coin_amount-v_restore));
 end if;
 insert into public.coin_refund_requests(idempotency_key,reservation_id,restored_coins)
 values(p_refund_key,p_reservation_id,v_restore);
 update public.coin_purchase_reservations set status='REFUNDED',updated_at=now() where reservation_id=p_reservation_id;
 return jsonb_build_object('success',true,'reused',false,'restored_coins',v_restore,'balance',coalesce(v_balance,0));
end; $$;

create or replace function public.belanjaku_create_order(
  p_user_id text,p_request_id text,p_request_fingerprint text,p_order_id text,
  p_payment_method text,p_area_id text,p_address text,p_phone text,p_voucher_code text,
  p_items jsonb,p_authorization_hash text,p_customer_name text,p_coin_amount bigint default 0,p_idempotency_key text default null
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_existing public.belanjaku_orders%rowtype; v_settings public.belanjaku_settings%rowtype;
  v_area public.belanjaku_delivery_areas%rowtype; v_product public.belanjaku_products%rowtype;
  v_voucher public.belanjaku_vouchers%rowtype; v_auth public.purchase_pin_authorizations%rowtype;
  v_account public.accounts%rowtype; v_item jsonb; v_clean jsonb:='[]'::jsonb;
  v_qty bigint; v_subtotal bigint:=0; v_shipping bigint; v_discount bigint:=0;
  v_gross bigint; v_total bigint; v_item_count bigint:=0; v_balance_after bigint;
  v_sku text; v_pin_hash text; v_product_id text; v_line bigint;
  v_coin jsonb; v_coin_reservation uuid; v_coin_key text;
begin
  if p_user_id is null or length(p_user_id) not between 1 and 128
    or p_request_id !~ '^[A-Fa-f0-9]{32}$'
    or p_request_fingerprint is null or p_request_fingerprint !~ '^[a-f0-9]{64}$'
    or p_order_id is null or length(p_order_id) not between 32 and 64
    or p_payment_method not in ('COD','BALANCE')
    or p_area_id is null or p_address is null or length(p_address)<8
    or p_phone is null or length(p_phone)<5 or coalesce(p_coin_amount,0)<0
    or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)<1 or jsonb_array_length(p_items)>30 then
    raise exception 'invalid_belanjaku_order' using errcode='22023';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user_id||':'||p_request_id,0));
  select * into v_existing from public.belanjaku_orders where user_id=p_user_id and request_id=p_request_id for update;
  if found then
    if v_existing.request_fingerprint<>p_request_fingerprint then
      raise exception 'checkout_idempotency_conflict' using errcode='23505';
    end if;
    return jsonb_build_object('success',true,'orderId',v_existing.id,'subtotal',v_existing.subtotal,
      'shippingFee',v_existing.shipping_fee,'discount',v_existing.discount,'voucherCode',coalesce(v_existing.voucher_code,''),
      'total',v_existing.total,'paymentStatus',v_existing.payment_status,'status',v_existing.status,'reused',true);
  end if;
  select * into v_settings from public.belanjaku_settings where singleton=true for update;
  if not found or not v_settings.release_enabled then raise exception 'belanjaku_not_released' using errcode='55000'; end if;
  select * into v_area from public.belanjaku_delivery_areas where id=p_area_id for share;
  if not found or not v_area.is_active then raise exception 'belanjaku_area_unavailable' using errcode='55000'; end if;

  for v_item in select value from jsonb_array_elements(p_items) loop
    v_product_id:=nullif(btrim(v_item->>'productId'),'');
    v_qty:=nullif(v_item->>'quantity','')::bigint;
    if v_product_id is null or v_qty is null or v_qty<1 or v_qty>100 then
      raise exception 'invalid_belanjaku_item' using errcode='22023';
    end if;
    select * into v_product from public.belanjaku_products where id=v_product_id for update;
    if not found then raise exception 'belanjaku_product_not_found' using errcode='P0002'; end if;
    if not v_product.is_active or v_product.status<>'available' or v_product.stock<v_qty then
      raise exception 'belanjaku_product_unavailable' using errcode='55000';
    end if;
    v_line:=v_product.price*v_qty;
    if v_line>9000000000000000 or v_subtotal>9000000000000000-v_line then
      raise exception 'belanjaku_total_overflow' using errcode='22003';
    end if;
    v_subtotal:=v_subtotal+v_line;
    v_item_count:=v_item_count+v_qty;
    v_clean:=v_clean||jsonb_build_array(jsonb_build_object('productId',v_product.id,'name',v_product.name,
      'unit',v_product.unit,'price',v_product.price,'quantity',v_qty,'lineTotal',v_line));
    update public.belanjaku_products set stock=stock-v_qty,
      status=case when stock-v_qty=0 then 'out_of_stock' else status end,updated_at=now()
      where id=v_product.id;
  end loop;

  if coalesce(p_voucher_code,'')<>'' then
    select * into v_voucher from public.belanjaku_vouchers where code=p_voucher_code for update;
    if not found or not v_voucher.is_active or v_voucher.used_count>=v_voucher.usage_limit
      or v_subtotal<v_voucher.min_subtotal
      or (v_voucher.starts_at is not null and now()<v_voucher.starts_at)
      or (v_voucher.ends_at is not null and now()>v_voucher.ends_at) then
      raise exception 'belanjaku_voucher_unavailable' using errcode='55000';
    end if;
    if v_voucher.discount_type='AMOUNT' then
      v_discount:=least(v_subtotal,v_voucher.value);
    else
      if v_voucher.value>100 or v_voucher.max_discount is null or v_voucher.max_discount<1 then
        raise exception 'belanjaku_voucher_invalid' using errcode='22023';
      end if;
      v_discount:=least(v_subtotal,(v_subtotal*v_voucher.value)/100,v_voucher.max_discount);
    end if;
    update public.belanjaku_vouchers set used_count=used_count+1,updated_at=now() where code=p_voucher_code;
  end if;
  v_shipping:=v_settings.shipping_fee;
  v_gross:=v_subtotal+v_shipping;
  if v_gross>9000000000000000 then raise exception 'belanjaku_total_overflow' using errcode='22003'; end if;
  v_total:=v_gross-v_discount;
  if v_total<0 then raise exception 'invalid_belanjaku_total' using errcode='22003'; end if;

  if p_payment_method='BALANCE' then
    if p_authorization_hash is null or p_authorization_hash !~ '^[a-f0-9]{64}$' then
      raise exception 'pin_authorization_invalid_or_consumed' using errcode='42501';
    end if;
    select * into v_auth from public.purchase_pin_authorizations where token_hash=p_authorization_hash for update;
    if not found or v_auth.user_id<>p_user_id or v_auth.purpose<>'belanjaku'
      or v_auth.request_id<>p_request_id or v_auth.sku<>'BELANJAKU_BALANCE'
      or v_auth.customer_no<>p_request_fingerprint or v_auth.expires_at<=now() or v_auth.consumed_at is not null then
      raise exception 'pin_authorization_invalid_or_consumed' using errcode='42501';
    end if;
    select * into v_account from public.accounts where user_id=p_user_id for update;
    if not found then raise exception 'wallet_account_not_found' using errcode='P0002'; end if;
    if v_account.account_status<>'active' then raise exception 'wallet_account_not_active' using errcode='42501'; end if;
    v_coin_key:=coalesce(nullif(p_idempotency_key,''),'belanjaku:'||p_order_id);
    v_coin:=public.coin_reserve_purchase(p_user_id,p_order_id,'BELANJAKU',v_total,coalesce(p_coin_amount,0),v_coin_key);
    v_coin_reservation:=(v_coin->>'reservation_id')::uuid;
    -- Persist the actual Rupiah amount charged and include the coin discount in the order summary.
    v_total:=(v_coin->>'rupiah_amount')::bigint;
    v_discount:=v_discount+(v_coin->>'discount_idr')::bigint;
    perform public.coin_settle_purchase(v_coin_reservation,true);
    select ledger_balance into v_balance_after from public.accounts where user_id=p_user_id;
    update public.purchase_pin_authorizations set consumed_at=now()
      where token_hash=p_authorization_hash and consumed_at is null;
    if not found then raise exception 'pin_authorization_invalid_or_consumed' using errcode='42501'; end if;
  else
    v_balance_after:=null;
  end if;

  insert into public.belanjaku_orders(
    id,user_id,request_id,request_fingerprint,items,item_count,subtotal,shipping_fee,discount,voucher_code,total,
    payment_method,payment_status,status,area_id,area_name,subdistrict,address,phone,customer_name
  ) values(
    p_order_id,p_user_id,p_request_id,p_request_fingerprint,v_clean,v_item_count,v_subtotal,v_shipping,v_discount,
    nullif(p_voucher_code,''),v_total,p_payment_method,case when p_payment_method='BALANCE' then 'PAID' else 'UNPAID' end,
    'NEW',p_area_id,v_area.name,v_area.subdistrict,p_address,p_phone,left(coalesce(p_customer_name,''),150)
  );
  return jsonb_build_object('success',true,'orderId',p_order_id,'subtotal',v_subtotal,'shippingFee',v_shipping,
    'discount',v_discount,'voucherCode',coalesce(p_voucher_code,''),'total',v_total,
    'paymentStatus',case when p_payment_method='BALANCE' then 'PAID' else 'UNPAID' end,'status','NEW',
    'balanceAfter',v_balance_after,'reused',false);
end;
$$;
create or replace function public.belanjaku_admin_process_order(
  p_order_id text,p_action text,p_actor_uid text,p_actor_role text,p_idempotency_key text,p_reason text default ''
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_order public.belanjaku_orders%rowtype; v_courier public.belanjaku_couriers%rowtype;
  v_workload bigint; v_before jsonb; v_after jsonb; v_refund_id text;
  v_coin_reservation uuid;
begin
  if p_order_id is null or p_action not in ('CONFIRM','ASSIGN_AUTO','CANCEL')
    or p_actor_uid is null or p_actor_role not in ('ops','super_admin') or p_idempotency_key is null then
    raise exception 'invalid_belanjaku_admin_action' using errcode='22023';
  end if;
  select * into v_order from public.belanjaku_orders where id=p_order_id for update;
  if not found then raise exception 'belanjaku_order_not_found' using errcode='P0002'; end if;
  if p_action='CONFIRM' then
    if v_order.status='CONFIRMED' then return jsonb_build_object('success',true,'reused',true,'status',v_order.status); end if;
    if v_order.status<>'NEW' then raise exception 'belanjaku_order_not_confirmable' using errcode='55000'; end if;
    update public.belanjaku_orders set status='CONFIRMED',updated_at=now() where id=p_order_id;
    v_after:=jsonb_build_object('status','CONFIRMED');
  elsif p_action='ASSIGN_AUTO' then
    if v_order.status='ASSIGNED' then return jsonb_build_object('success',true,'reused',true,'orderId',p_order_id,'courierUid',v_order.courier_uid); end if;
    if v_order.status<>'CONFIRMED' then raise exception 'belanjaku_order_not_assignable' using errcode='55000'; end if;
    select c.* into v_courier
      from public.belanjaku_couriers c
      where c.is_active and (cardinality(c.service_area_ids)=0 or v_order.area_id=any(c.service_area_ids))
      order by case when v_order.area_id=any(c.service_area_ids) then 0 else 1 end,
        (select count(*) from public.belanjaku_orders o
          where o.courier_uid=c.user_id and o.status in ('ASSIGNED','ACCEPTED','PICKED_UP','ON_DELIVERY')),
        c.user_id limit 1 for update;
    if not found then raise exception 'no_active_courier' using errcode='55000'; end if;
    select count(*) into v_workload from public.belanjaku_orders o
      where o.courier_uid=v_courier.user_id and o.status in ('ASSIGNED','ACCEPTED','PICKED_UP','ON_DELIVERY');
    update public.belanjaku_orders set courier_uid=v_courier.user_id,status='ASSIGNED',updated_at=now() where id=p_order_id;
    v_after:=jsonb_build_object('status','ASSIGNED','courierUid',v_courier.user_id);
  else
    if v_order.status='CANCELLED' then return jsonb_build_object('success',true,'reused',true,'status','CANCELLED'); end if;
    if v_order.status in ('DELIVERED','COMPLETED') then raise exception 'belanjaku_order_not_cancellable' using errcode='55000'; end if;
    if v_order.payment_method='BALANCE' and v_order.payment_status='PAID' then
      select reservation_id into v_coin_reservation from public.coin_purchase_reservations
        where purchase_type='BELANJAKU' and tx_ref=p_order_id;
      if v_coin_reservation is not null then
        perform public.coin_refund_purchase(v_coin_reservation,'belanjaku-refund:'||p_order_id);
      else
        update public.accounts set ledger_balance=ledger_balance+v_order.total,version=version+1,updated_at=now()
          where user_id=v_order.user_id;
        insert into public.wallet_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
          values(v_order.user_id,v_order.total,'BELANJAKU_REFUND','belanjaku_order',p_order_id,
            'belanjaku-refund:'||p_order_id,jsonb_build_object('actor_uid',p_actor_uid,'reason',left(coalesce(p_reason,''),500)));
      end if;
    end if;
    update public.belanjaku_orders set status='CANCELLED',
      payment_status=case when payment_method='BALANCE' and payment_status='PAID' then 'REFUNDED' else payment_status end,
      updated_at=now() where id=p_order_id;
    v_after:=jsonb_build_object('status','CANCELLED');
  end if;
  insert into public.belanjaku_order_audit(order_id,action,actor_uid,actor_role,idempotency_key,request_hash,before_state,after_state)
    values(p_order_id,p_action,p_actor_uid,p_actor_role,p_idempotency_key,
      encode(public.digest(p_order_id||':'||p_action||':'||coalesce(p_reason,''),'sha256'),'hex'),
      jsonb_build_object('status',v_order.status),coalesce(v_after,'{}'::jsonb))
    on conflict(actor_uid,idempotency_key) do nothing;
  if p_action='ASSIGN_AUTO' then
    return jsonb_build_object('success',true,'orderId',p_order_id,'courierUid',v_courier.user_id,'workloadBeforeAssignment',v_workload);
  end if;
  return jsonb_build_object('success',true,'status',case when p_action='CONFIRM' then 'CONFIRMED' else 'CANCELLED' end,'reused',false);
end;
$$;
revoke all on function public.reserve_ppob_purchase(text,text,text,text,text,text,text,bigint,text,bigint) from public,anon,authenticated;
grant execute on function public.reserve_ppob_purchase(text,text,text,text,text,text,text,bigint,text,bigint) to service_role;
revoke all on function public.belanjaku_create_order(text,text,text,text,text,text,text,text,text,jsonb,text,text,bigint,text) from public,anon,authenticated;
grant execute on function public.belanjaku_create_order(text,text,text,text,text,text,text,text,text,jsonb,text,text,bigint,text) to service_role;
revoke all on function public.record_ppob_provider_result(uuid,text,text,text,text,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.record_ppob_provider_result(uuid,text,text,text,text,text,text,jsonb) to service_role;
revoke all on function public.belanjaku_admin_process_order(text,text,text,text,text,text) from public,anon,authenticated;
grant execute on function public.belanjaku_admin_process_order(text,text,text,text,text,text) to service_role;
