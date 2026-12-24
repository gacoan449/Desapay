-- Fix PPOB coin idempotency hashing when pgcrypto is installed in extensions schema.
-- Preserve the existing atomic wallet reservation and PIN authorization behavior.

create or replace function public.reserve_ppob_purchase(
  p_user_id text,
  p_idempotency_key text,
  p_request_hash text,
  p_ref_id text,
  p_sku text,
  p_customer_no text,
  p_product_name text,
  p_amount bigint,
  p_authorization_hash text,
  p_coin_amount bigint default 0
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

  -- pgcrypto is installed in the extensions schema, not public.
  v_coin:=public.coin_reserve_purchase(
    p_user_id,p_ref_id,'PPOB',p_amount,coalesce(p_coin_amount,0),
    'ppob:'||encode(extensions.digest(p_idempotency_key,'sha256'),'hex')
  );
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

revoke all on function public.reserve_ppob_purchase(text,text,text,text,text,text,text,bigint,text,bigint)
  from public, anon, authenticated;
grant execute on function public.reserve_ppob_purchase(text,text,text,text,text,text,text,bigint,text,bigint)
  to service_role;

-- Fail the migration if the extension schema is not callable as expected.
do $$
begin
  if encode(extensions.digest('desapay-ppob-check','sha256'),'hex')
    <> '40a97d1cc50db2479b5e44095f92e9e403e517077750b1c05dd7541fa3165d5e' then
    raise exception 'pgcrypto_digest_self_check_failed';
  end if;
end;
$$;
