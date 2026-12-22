-- Supabase-native Belanjaku order, stock and courier state. Wallet debit/refund shares accounts + wallet_ledger.
create extension if not exists pgcrypto;
create table if not exists public.belanjaku_settings (
  singleton boolean primary key default true check(singleton),
  release_enabled boolean not null default false,
  shipping_fee bigint not null default 0 check(shipping_fee>=0),
  updated_at timestamptz not null default now()
);
insert into public.belanjaku_settings(singleton,release_enabled,shipping_fee)
values(true,false,0) on conflict(singleton) do nothing;

create table if not exists public.belanjaku_products (
  id text primary key,
  name text not null,
  unit text not null default 'pcs',
  price bigint not null check(price>0),
  stock bigint not null check(stock>=0),
  is_active boolean not null default true,
  status text not null default 'available',
  source_updated_at timestamptz,
  updated_at timestamptz not null default now()
);
create table if not exists public.belanjaku_delivery_areas (
  id text primary key,
  name text not null,
  subdistrict text not null default '',
  is_active boolean not null default true,
  source_updated_at timestamptz,
  updated_at timestamptz not null default now()
);
create table if not exists public.belanjaku_vouchers (
  code text primary key,
  discount_type text not null check(discount_type in ('AMOUNT','PERCENT')),
  value bigint not null check(value>0),
  max_discount bigint,
  min_subtotal bigint not null default 0,
  usage_limit bigint not null,
  used_count bigint not null default 0,
  starts_at timestamptz,
  ends_at timestamptz,
  is_active boolean not null default true,
  source_updated_at timestamptz,
  updated_at timestamptz not null default now(),
  check(usage_limit>=0 and used_count>=0)
);
create table if not exists public.belanjaku_couriers (
  user_id text primary key,
  display_name text not null default '',
  service_area_ids text[] not null default '{}',
  is_active boolean not null default true,
  updated_at timestamptz not null default now()
);
create table if not exists public.belanjaku_orders (
  id text primary key,
  user_id text not null,
  request_id text not null,
  request_fingerprint text not null check(request_fingerprint ~ '^[a-f0-9]{64}$'),
  items jsonb not null,
  item_count bigint not null,
  subtotal bigint not null,
  shipping_fee bigint not null,
  discount bigint not null default 0,
  voucher_code text,
  total bigint not null,
  payment_method text not null check(payment_method in ('COD','BALANCE')),
  payment_status text not null check(payment_status in ('PAID','UNPAID','REFUNDED')),
  status text not null default 'NEW' check(status in ('NEW','CONFIRMED','ASSIGNED','ACCEPTED','PICKED_UP','ON_DELIVERY','DELIVERED','COMPLETED','CANCELLED')),
  area_id text not null,
  area_name text not null,
  subdistrict text not null default '',
  address text not null,
  phone text not null,
  customer_name text not null default '',
  courier_uid text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(user_id,request_id)
);
create index if not exists belanjaku_orders_courier_status_idx on public.belanjaku_orders(courier_uid,status);
create table if not exists public.belanjaku_order_audit (
  id bigint generated always as identity primary key,
  order_id text not null references public.belanjaku_orders(id),
  action text not null,
  actor_uid text not null,
  actor_role text not null,
  idempotency_key text not null,
  request_hash text not null check(request_hash ~ '^[a-f0-9]{64}$'),
  before_state jsonb not null default '{}'::jsonb,
  after_state jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  unique(actor_uid,idempotency_key)
);

create table if not exists public.belanjaku_admin_audit (
  id bigint generated always as identity primary key,
  action text not null,
  actor_uid text not null,
  actor_role text not null,
  target_id text not null,
  idempotency_key text not null,
  request_hash text not null check(request_hash ~ '^[a-f0-9]{64}
alter table public.belanjaku_products enable row level security;
alter table public.belanjaku_delivery_areas enable row level security;
alter table public.belanjaku_vouchers enable row level security;
alter table public.belanjaku_couriers enable row level security;
alter table public.belanjaku_orders enable row level security;
alter table public.belanjaku_order_audit enable row level security;\nalter table public.belanjaku_admin_audit enable row level security;
revoke all on public.belanjaku_settings,public.belanjaku_products,public.belanjaku_delivery_areas,
  public.belanjaku_vouchers,public.belanjaku_couriers,public.belanjaku_orders,public.belanjaku_order_audit
  from anon,authenticated;
grant select on public.belanjaku_orders to authenticated;
grant all on public.belanjaku_settings,public.belanjaku_products,public.belanjaku_delivery_areas,
  public.belanjaku_vouchers,public.belanjaku_couriers,public.belanjaku_orders,public.belanjaku_order_audit
  to service_role;
drop policy if exists belanjaku_orders_select_own on public.belanjaku_orders;
create policy belanjaku_orders_select_own on public.belanjaku_orders for select to authenticated
using((select auth.jwt()->>'iss')='https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt()->>'aud')='desapay-9918f'
  and (select auth.jwt()->>'sub')=user_id);


create or replace function public.sync_belanjaku_product(
  p_id text,p_name text,p_unit text,p_price bigint,p_stock bigint,p_is_active boolean,p_status text,p_source_updated_at timestamptz
) returns void language plpgsql security definer set search_path=''
as $
begin
  if p_id is null or p_name is null or p_price is null or p_price<=0 or p_stock is null or p_stock<0 then
    raise exception 'invalid_belanjaku_product' using errcode='22023';
  end if;
  insert into public.belanjaku_products(id,name,unit,price,stock,is_active,status,source_updated_at)
    values(p_id,left(p_name,200),coalesce(nullif(p_unit,''),'pcs'),p_price,p_stock,coalesce(p_is_active,false),coalesce(p_status,'unavailable'),p_source_updated_at)
    on conflict(id) do update set name=excluded.name,unit=excluded.unit,price=excluded.price,stock=excluded.stock,
      is_active=excluded.is_active,status=excluded.status,source_updated_at=excluded.source_updated_at,updated_at=now()
      where public.belanjaku_products.source_updated_at is null
        or excluded.source_updated_at>public.belanjaku_products.source_updated_at;
end;
$;

create or replace function public.sync_belanjaku_area(
  p_id text,p_name text,p_subdistrict text,p_is_active boolean,p_source_updated_at timestamptz
) returns void language plpgsql security definer set search_path=''
as $
begin
  if p_id is null or p_name is null then raise exception 'invalid_belanjaku_area' using errcode='22023'; end if;
  insert into public.belanjaku_delivery_areas(id,name,subdistrict,is_active,source_updated_at)
    values(p_id,left(p_name,150),left(coalesce(p_subdistrict,''),150),coalesce(p_is_active,false),p_source_updated_at)
    on conflict(id) do update set name=excluded.name,subdistrict=excluded.subdistrict,is_active=excluded.is_active,
      source_updated_at=excluded.source_updated_at,updated_at=now()
      where public.belanjaku_delivery_areas.source_updated_at is null
        or excluded.source_updated_at>public.belanjaku_delivery_areas.source_updated_at;
end;
$;

create or replace function public.sync_belanjaku_voucher(
  p_code text,p_discount_type text,p_value bigint,p_max_discount bigint,p_min_subtotal bigint,
  p_usage_limit bigint,p_used_count bigint,p_starts_at timestamptz,p_ends_at timestamptz,
  p_is_active boolean,p_source_updated_at timestamptz
) returns void language plpgsql security definer set search_path=''
as $
begin
  if p_code is null or p_discount_type not in ('AMOUNT','PERCENT') or p_value is null or p_value<1
    or p_usage_limit is null or p_usage_limit<0 or p_used_count is null or p_used_count<0 then
    raise exception 'invalid_belanjaku_voucher' using errcode='22023';
  end if;
  insert into public.belanjaku_vouchers(code,discount_type,value,max_discount,min_subtotal,usage_limit,used_count,starts_at,ends_at,is_active,source_updated_at)
    values(p_code,p_discount_type,p_value,p_max_discount,coalesce(p_min_subtotal,0),p_usage_limit,p_used_count,p_starts_at,p_ends_at,coalesce(p_is_active,false),p_source_updated_at)
    on conflict(code) do update set discount_type=excluded.discount_type,value=excluded.value,max_discount=excluded.max_discount,
      min_subtotal=excluded.min_subtotal,usage_limit=excluded.usage_limit,used_count=excluded.used_count,
      starts_at=excluded.starts_at,ends_at=excluded.ends_at,is_active=excluded.is_active,
      source_updated_at=excluded.source_updated_at,updated_at=now()
      where public.belanjaku_vouchers.source_updated_at is null
        or excluded.source_updated_at>public.belanjaku_vouchers.source_updated_at;
end;
$;

create or replace function public.belanjaku_create_order(
  p_user_id text,p_request_id text,p_request_fingerprint text,p_order_id text,
  p_payment_method text,p_area_id text,p_address text,p_phone text,p_voucher_code text,
  p_items jsonb,p_authorization_hash text,p_customer_name text
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_existing public.belanjaku_orders%rowtype; v_settings public.belanjaku_settings%rowtype;
  v_area public.belanjaku_delivery_areas%rowtype; v_product public.belanjaku_products%rowtype;
  v_voucher public.belanjaku_vouchers%rowtype; v_auth public.purchase_pin_authorizations%rowtype;
  v_account public.accounts%rowtype; v_item jsonb; v_clean jsonb:='[]'::jsonb;
  v_qty bigint; v_subtotal bigint:=0; v_shipping bigint; v_discount bigint:=0;
  v_gross bigint; v_total bigint; v_item_count bigint:=0; v_balance_after bigint;
  v_sku text; v_pin_hash text; v_product_id text; v_line bigint;
begin
  if p_user_id is null or length(p_user_id) not between 1 and 128
    or p_request_id !~ '^[A-Fa-f0-9]{32}$'
    or p_request_fingerprint is null or p_request_fingerprint !~ '^[a-f0-9]{64}$'
    or p_order_id is null or length(p_order_id) not between 32 and 64
    or p_payment_method is null or p_payment_method not in ('COD','BALANCE')
    or p_area_id is null or p_address is null or length(p_address)<8
    or p_phone is null or length(p_phone)<5
    or p_items is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)<1 or jsonb_array_length(p_items)>30 then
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
    if v_account.ledger_balance-v_account.reserved_balance<v_total then
      raise exception 'insufficient_available_balance' using errcode='22003';
    end if;
    update public.accounts set ledger_balance=ledger_balance-v_total,version=version+1,updated_at=now()
      where user_id=p_user_id returning ledger_balance into v_balance_after;
    insert into public.wallet_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
      values(p_user_id,-v_total,'BELANJAKU_ORDER','belanjaku_order',p_order_id,
        'belanjaku-debit:'||p_order_id,jsonb_build_object('request_id',p_request_id));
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

create or replace function public.belanjaku_set_release(p_enabled boolean,p_shipping_fee bigint,p_actor_uid text,p_actor_role text,p_idempotency_key text)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_hash text; v_existing public.belanjaku_admin_audit%rowtype;
begin
  if p_actor_uid is null or p_actor_role is null or p_actor_role not in ('ops','super_admin') or p_idempotency_key is null or p_shipping_fee is null or p_shipping_fee<0 then
    raise exception 'forbidden' using errcode='42501';
  end if;
  v_hash:=encode(digest(p_enabled::text||':'||p_shipping_fee::text,'sha256'),'hex');
  select * into v_existing from public.belanjaku_admin_audit where actor_uid=p_actor_uid and idempotency_key=p_idempotency_key;
  if found then
    if v_existing.request_hash<>v_hash then raise exception 'idempotency_conflict' using errcode='23505'; end if;
    return jsonb_build_object('success',true,'releaseEnabled',(v_existing.after_state->>'releaseEnabled')::boolean,'reused',true);
  end if;
  update public.belanjaku_settings set release_enabled=p_enabled,shipping_fee=p_shipping_fee,updated_at=now() where singleton=true;
  insert into public.belanjaku_admin_audit(action,actor_uid,actor_role,target_id,idempotency_key,request_hash,after_state)
    values('SET_RELEASE',p_actor_uid,p_actor_role,'settings/belanjaku',p_idempotency_key,v_hash,jsonb_build_object('releaseEnabled',p_enabled,'shippingFee',p_shipping_fee));
  return jsonb_build_object('success',true,'releaseEnabled',p_enabled,'shippingFee',p_shipping_fee,'reused',false);
end;
$$;

create or replace function public.belanjaku_set_courier_role(
  p_user_id text,p_make_courier boolean,p_service_area_ids text[],p_display_name text,
  p_actor_uid text,p_actor_role text,p_idempotency_key text
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_hash text; v_existing public.belanjaku_admin_audit%rowtype;
begin
  if p_user_id is null or p_user_id=p_actor_uid or p_actor_role is null
    or p_actor_role not in ('ops','super_admin') or p_idempotency_key is null then
    raise exception 'invalid_courier_role_change' using errcode='42501';
  end if;
  v_hash:=encode(digest(jsonb_build_object('uid',p_user_id,'makeCourier',p_make_courier,'areas',coalesce(p_service_area_ids,'{}'::text[]))::text,'sha256'),'hex');
  select * into v_existing from public.belanjaku_admin_audit where actor_uid=p_actor_uid and idempotency_key=p_idempotency_key;
  if found then
    if v_existing.request_hash<>v_hash then raise exception 'idempotency_conflict' using errcode='23505'; end if;
    return jsonb_build_object('success',true,'uid',p_user_id,'isCourier',p_make_courier,'reused',true);
  end if;
  if p_make_courier then
    if coalesce(array_length(p_service_area_ids,1),0)=0 then raise exception 'courier_service_area_required' using errcode='22023'; end if;
    insert into public.belanjaku_couriers(user_id,display_name,service_area_ids,is_active)
      values(p_user_id,left(coalesce(p_display_name,''),150),p_service_area_ids,true)
      on conflict(user_id) do update set display_name=excluded.display_name,
        service_area_ids=excluded.service_area_ids,is_active=true,updated_at=now();
  else
    update public.belanjaku_couriers set is_active=false,service_area_ids='{}',updated_at=now() where user_id=p_user_id;
  end if;
  insert into public.belanjaku_admin_audit(action,actor_uid,actor_role,target_id,idempotency_key,request_hash,after_state)
    values(case when p_make_courier then 'COURIER_ROLE_GRANTED' else 'COURIER_ROLE_REVOKED' end,
      p_actor_uid,p_actor_role,p_user_id,p_idempotency_key,v_hash,
      jsonb_build_object('isCourier',p_make_courier,'serviceAreaIds',coalesce(p_service_area_ids,'{}'::text[])));
  return jsonb_build_object('success',true,'uid',p_user_id,'isCourier',p_make_courier,'reused',false);
end;
$$;

create or replace function public.belanjaku_admin_process_order(
  p_order_id text,p_action text,p_actor_uid text,p_actor_role text,p_idempotency_key text,p_reason text default ''
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_order public.belanjaku_orders%rowtype; v_courier_uid text; v_workload bigint;
  v_after jsonb; v_hash text; v_audit public.belanjaku_order_audit%rowtype; v_account public.accounts%rowtype;
begin
  if p_order_id is null or p_action is null or p_action not in ('CONFIRM','ASSIGN_AUTO','CANCEL')
    or p_actor_uid is null or p_actor_role is null or p_actor_role not in ('ops','super_admin')
    or p_idempotency_key is null or length(p_idempotency_key) not between 16 and 128 then
    raise exception 'invalid_belanjaku_admin_action' using errcode='22023';
  end if;
  v_hash:=encode(digest(p_order_id||':'||p_action||':'||coalesce(p_reason,''),'sha256'),'hex');
  select * into v_audit from public.belanjaku_order_audit where actor_uid=p_actor_uid and idempotency_key=p_idempotency_key;
  if found then
    if v_audit.request_hash<>v_hash then raise exception 'idempotency_conflict' using errcode='23505'; end if;
    return jsonb_build_object('success',true,'status',v_audit.after_state->>'status','reused',true,
      'orderId',p_order_id,'courierUid',v_audit.after_state->>'courierUid');
  end if;
  select * into v_order from public.belanjaku_orders where id=p_order_id for update;
  if not found then raise exception 'belanjaku_order_not_found' using errcode='P0002'; end if;
  if p_action='CONFIRM' then
    if v_order.status='CONFIRMED' then return jsonb_build_object('success',true,'reused',true,'status','CONFIRMED'); end if;
    if v_order.status<>'NEW' then raise exception 'belanjaku_order_not_confirmable' using errcode='55000'; end if;
    update public.belanjaku_orders set status='CONFIRMED',updated_at=now() where id=p_order_id;
    v_after:=jsonb_build_object('status','CONFIRMED');
  elsif p_action='ASSIGN_AUTO' then
    if v_order.status='ASSIGNED' then return jsonb_build_object('success',true,'reused',true,'orderId',p_order_id,'courierUid',v_order.courier_uid); end if;
    if v_order.status<>'CONFIRMED' then raise exception 'belanjaku_order_not_assignable' using errcode='55000'; end if;
    select c.user_id,
      (select count(*) from public.belanjaku_orders o
        where o.courier_uid=c.user_id and o.status in ('ASSIGNED','ACCEPTED','PICKED_UP','ON_DELIVERY'))
      into v_courier_uid,v_workload
      from public.belanjaku_couriers c
      where c.is_active and (cardinality(c.service_area_ids)=0 or v_order.area_id=any(c.service_area_ids))
      order by case when v_order.area_id=any(c.service_area_ids) then 0 else 1 end,
        (select count(*) from public.belanjaku_orders o
          where o.courier_uid=c.user_id and o.status in ('ASSIGNED','ACCEPTED','PICKED_UP','ON_DELIVERY')),
        c.user_id limit 1 for update;
    if not found then raise exception 'no_active_courier' using errcode='55000'; end if;
    update public.belanjaku_orders set courier_uid=v_courier_uid,status='ASSIGNED',updated_at=now() where id=p_order_id;
    v_after:=jsonb_build_object('status','ASSIGNED','courierUid',v_courier_uid);
  else
    if v_order.status='CANCELLED' then return jsonb_build_object('success',true,'reused',true,'status','CANCELLED'); end if;
    if v_order.status in ('DELIVERED','COMPLETED') then raise exception 'belanjaku_order_not_cancellable' using errcode='55000'; end if;
    if v_order.payment_method='BALANCE' and v_order.payment_status='PAID' and v_order.total>0 then
      select * into v_account from public.accounts where user_id=v_order.user_id for update;
      if not found or v_account.ledger_balance>9000000000000000-v_order.total then
        raise exception 'belanjaku_refund_account_invalid' using errcode='22003';
      end if;
      update public.accounts set ledger_balance=ledger_balance+v_order.total,version=version+1,updated_at=now()
        where user_id=v_order.user_id;
      insert into public.wallet_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
        values(v_order.user_id,v_order.total,'BELANJAKU_REFUND','belanjaku_order',p_order_id,
          'belanjaku-refund:'||p_order_id,jsonb_build_object('actor_uid',p_actor_uid,'reason',left(coalesce(p_reason,''),500)));
    end if;
    update public.belanjaku_orders set status='CANCELLED',
      payment_status=case when payment_method='BALANCE' and payment_status='PAID' then 'REFUNDED' else payment_status end,
      updated_at=now() where id=p_order_id;
    v_after:=jsonb_build_object('status','CANCELLED');
  end if;
  insert into public.belanjaku_order_audit(order_id,action,actor_uid,actor_role,idempotency_key,request_hash,before_state,after_state)
    values(p_order_id,p_action,p_actor_uid,p_actor_role,p_idempotency_key,v_hash,
      jsonb_build_object('status',v_order.status),coalesce(v_after,'{}'::jsonb));
  if p_action='ASSIGN_AUTO' then
    return jsonb_build_object('success',true,'orderId',p_order_id,'courierUid',v_courier_uid,'workloadBeforeAssignment',v_workload,'reused',false);
  end if;
  return jsonb_build_object('success',true,'status',case when p_action='CONFIRM' then 'CONFIRMED' else 'CANCELLED' end,'reused',false);
end;
$$;

create or replace function public.belanjaku_courier_update_order(
  p_order_id text,p_courier_uid text,p_action text,p_cod_collected boolean,p_idempotency_key text
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_order public.belanjaku_orders%rowtype; v_next text; v_expected text; v_hash text;
begin
  if p_order_id is null or p_courier_uid is null or p_action is null
    or p_action not in ('ACCEPT','PICK_UP','START_DELIVERY','DELIVER')
    or p_idempotency_key is null or length(p_idempotency_key) not between 16 and 128 then
    raise exception 'invalid_courier_order_action' using errcode='22023';
  end if;
  v_hash:=encode(digest(p_order_id||':'||p_courier_uid||':'||p_action||':'||coalesce(p_cod_collected,false)::text,'sha256'),'hex');
  select * into v_order from public.belanjaku_orders where id=p_order_id for update;
  if not found then raise exception 'belanjaku_order_not_found' using errcode='P0002'; end if;
  if exists(select 1 from public.belanjaku_order_audit where actor_uid=p_courier_uid and idempotency_key=p_idempotency_key) then
    if not exists(select 1 from public.belanjaku_order_audit where actor_uid=p_courier_uid and idempotency_key=p_idempotency_key and request_hash=v_hash) then
      raise exception 'idempotency_conflict' using errcode='23505';
    end if;
    return jsonb_build_object('success',true,'reused',true,'status',v_order.status);
  end if;
  if not exists(select 1 from public.belanjaku_couriers where user_id=p_courier_uid and is_active) then
    raise exception 'courier_not_active' using errcode='42501';
  end if;
  if v_order.courier_uid<>p_courier_uid then raise exception 'courier_not_assigned' using errcode='42501'; end if;
  v_expected:=case p_action when 'ACCEPT' then 'ASSIGNED' when 'PICK_UP' then 'ACCEPTED' when 'START_DELIVERY' then 'PICKED_UP' else 'ON_DELIVERY' end;
  v_next:=case p_action when 'ACCEPT' then 'ACCEPTED' when 'PICK_UP' then 'PICKED_UP' when 'START_DELIVERY' then 'ON_DELIVERY' else 'DELIVERED' end;
  if v_order.status=v_next then return jsonb_build_object('success',true,'reused',true,'status',v_next); end if;
  if v_order.status<>v_expected then raise exception 'invalid_courier_order_transition' using errcode='55000'; end if;
  if p_action='DELIVER' and v_order.payment_method='COD' and p_cod_collected is not true then
    raise exception 'cod_collection_confirmation_required' using errcode='55000';
  end if;
  update public.belanjaku_orders set status=v_next,
    payment_status=case when p_action='DELIVER' and payment_method='COD' then 'PAID' else payment_status end,
    updated_at=now() where id=p_order_id;
  insert into public.belanjaku_order_audit(order_id,action,actor_uid,actor_role,idempotency_key,request_hash,before_state,after_state)
    values(p_order_id,'COURIER_'||p_action,p_courier_uid,'courier',p_idempotency_key,v_hash,
      jsonb_build_object('status',v_order.status),jsonb_build_object('status',v_next));
  return jsonb_build_object('success',true,'status',v_next,
    'paymentStatus',case when p_action='DELIVER' and v_order.payment_method='COD' then 'PAID' else v_order.payment_status end);
end;
$$;

revoke all on function public.belanjaku_create_order(text,text,text,text,text,text,text,text,text,jsonb,text,text) from public,anon,authenticated;
revoke all on function public.sync_belanjaku_product(text,text,text,bigint,bigint,boolean,text,timestamptz) from public,anon,authenticated;
revoke all on function public.sync_belanjaku_area(text,text,text,boolean,timestamptz) from public,anon,authenticated;
revoke all on function public.sync_belanjaku_voucher(text,text,bigint,bigint,bigint,bigint,bigint,timestamptz,timestamptz,boolean,timestamptz) from public,anon,authenticated;
revoke all on function public.belanjaku_set_release(boolean,bigint,text,text,text) from public,anon,authenticated;
revoke all on function public.belanjaku_set_courier_role(text,boolean,text[],text,text,text,text) from public,anon,authenticated;
revoke all on function public.belanjaku_admin_process_order(text,text,text,text,text,text) from public,anon,authenticated;
revoke all on function public.belanjaku_courier_update_order(text,text,text,boolean,text) from public,anon,authenticated;
grant execute on function public.belanjaku_create_order(text,text,text,text,text,text,text,text,text,jsonb,text,text) to service_role;
grant execute on function public.sync_belanjaku_product(text,text,text,bigint,bigint,boolean,text,timestamptz) to service_role;
grant execute on function public.sync_belanjaku_area(text,text,text,boolean,timestamptz) to service_role;
grant execute on function public.sync_belanjaku_voucher(text,text,bigint,bigint,bigint,bigint,bigint,timestamptz,timestamptz,boolean,timestamptz) to service_role;
grant execute on function public.belanjaku_set_release(boolean,bigint,text,text,text) to service_role;
grant execute on function public.belanjaku_set_courier_role(text,boolean,text[],text,text,text,text) to service_role;
grant execute on function public.belanjaku_admin_process_order(text,text,text,text,text,text) to service_role;
grant execute on function public.belanjaku_courier_update_order(text,text,text,boolean,text) to service_role;
),
  before_state jsonb not null default '{}'::jsonb,
  after_state jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  unique(actor_uid,idempotency_key)
);
\nalter table public.belanjaku_settings enable row level security;
alter table public.belanjaku_products enable row level security;
alter table public.belanjaku_delivery_areas enable row level security;
alter table public.belanjaku_vouchers enable row level security;
alter table public.belanjaku_couriers enable row level security;
alter table public.belanjaku_orders enable row level security;
alter table public.belanjaku_order_audit enable row level security;
revoke all on public.belanjaku_settings,public.belanjaku_products,public.belanjaku_delivery_areas,
  public.belanjaku_vouchers,public.belanjaku_couriers,public.belanjaku_orders,public.belanjaku_order_audit
  from anon,authenticated;
grant select on public.belanjaku_orders to authenticated;
grant all on public.belanjaku_settings,public.belanjaku_products,public.belanjaku_delivery_areas,
  public.belanjaku_vouchers,public.belanjaku_couriers,public.belanjaku_orders,public.belanjaku_order_audit
  to service_role;
drop policy if exists belanjaku_orders_select_own on public.belanjaku_orders;
create policy belanjaku_orders_select_own on public.belanjaku_orders for select to authenticated
using((select auth.jwt()->>'iss')='https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt()->>'aud')='desapay-9918f'
  and (select auth.jwt()->>'sub')=user_id);

create or replace function public.belanjaku_create_order(
  p_user_id text,p_request_id text,p_request_fingerprint text,p_order_id text,
  p_payment_method text,p_area_id text,p_address text,p_phone text,p_voucher_code text,
  p_items jsonb,p_authorization_hash text,p_customer_name text
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_existing public.belanjaku_orders%rowtype; v_settings public.belanjaku_settings%rowtype;
  v_area public.belanjaku_delivery_areas%rowtype; v_product public.belanjaku_products%rowtype;
  v_voucher public.belanjaku_vouchers%rowtype; v_auth public.purchase_pin_authorizations%rowtype;
  v_account public.accounts%rowtype; v_item jsonb; v_clean jsonb:='[]'::jsonb;
  v_qty bigint; v_subtotal bigint:=0; v_shipping bigint; v_discount bigint:=0;
  v_gross bigint; v_total bigint; v_item_count bigint:=0; v_balance_after bigint;
  v_sku text; v_pin_hash text; v_product_id text; v_line bigint;
begin
  if p_user_id is null or length(p_user_id) not between 1 and 128
    or p_request_id !~ '^[A-Fa-f0-9]{32}$'
    or p_request_fingerprint is null or p_request_fingerprint !~ '^[a-f0-9]{64}$'
    or p_order_id is null or length(p_order_id) not between 32 and 64
    or p_payment_method not in ('COD','BALANCE')
    or p_area_id is null or p_address is null or length(p_address)<8
    or p_phone is null or length(p_phone)<5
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
    if v_account.ledger_balance-v_account.reserved_balance<v_total then
      raise exception 'insufficient_available_balance' using errcode='22003';
    end if;
    update public.accounts set ledger_balance=ledger_balance-v_total,version=version+1,updated_at=now()
      where user_id=p_user_id returning ledger_balance into v_balance_after;
    insert into public.wallet_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
      values(p_user_id,-v_total,'BELANJAKU_ORDER','belanjaku_order',p_order_id,
        'belanjaku-debit:'||p_order_id,jsonb_build_object('request_id',p_request_id));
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

create or replace function public.belanjaku_set_release(p_enabled boolean,p_actor_uid text,p_actor_role text,p_idempotency_key text)
returns jsonb language plpgsql security definer set search_path=''
as $$
begin
  if p_actor_uid is null or p_actor_role not in ('ops','super_admin') or p_idempotency_key is null then
    raise exception 'forbidden' using errcode='42501';
  end if;
  update public.belanjaku_settings set release_enabled=p_enabled,updated_at=now() where singleton=true;
  insert into public.belanjaku_order_audit(order_id,action,actor_uid,actor_role,idempotency_key,request_hash,after_state)
    values('settings','SET_RELEASE',p_actor_uid,p_actor_role,p_idempotency_key,
      encode(digest(p_enabled::text,'sha256'),'hex'),jsonb_build_object('releaseEnabled',p_enabled))
    on conflict(action,actor_uid,idempotency_key) do nothing;
  return jsonb_build_object('success',true,'releaseEnabled',p_enabled);
end;
$$;

create or replace function public.belanjaku_set_courier_role(
  p_user_id text,p_make_courier boolean,p_service_area_ids text[],p_display_name text,
  p_actor_uid text,p_actor_role text,p_idempotency_key text
) returns jsonb language plpgsql security definer set search_path=''
as $$
begin
  if p_user_id is null or p_user_id=p_actor_uid or p_actor_role not in ('ops','super_admin')
    or p_idempotency_key is null then raise exception 'invalid_courier_role_change' using errcode='42501'; end if;
  if p_make_courier then
    if coalesce(array_length(p_service_area_ids,1),0)=0 then raise exception 'courier_service_area_required' using errcode='22023'; end if;
    insert into public.belanjaku_couriers(user_id,display_name,service_area_ids,is_active)
      values(p_user_id,left(coalesce(p_display_name,''),150),p_service_area_ids,true)
      on conflict(user_id) do update set display_name=excluded.display_name,
        service_area_ids=excluded.service_area_ids,is_active=true,updated_at=now();
  else
    update public.belanjaku_couriers set is_active=false,service_area_ids='{}',updated_at=now() where user_id=p_user_id;
  end if;
  return jsonb_build_object('success',true,'uid',p_user_id,'isCourier',p_make_courier);
end;
$$;

create or replace function public.belanjaku_admin_process_order(
  p_order_id text,p_action text,p_actor_uid text,p_actor_role text,p_idempotency_key text,p_reason text default ''
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_order public.belanjaku_orders%rowtype; v_courier public.belanjaku_couriers%rowtype;
  v_workload bigint; v_before jsonb; v_after jsonb; v_refund_id text;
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
    select c.*, (select count(*) from public.belanjaku_orders o
      where o.courier_uid=c.user_id and o.status in ('ASSIGNED','ACCEPTED','PICKED_UP','ON_DELIVERY')) as workload
      into v_courier,v_workload
      from public.belanjaku_couriers c
      where c.is_active and (cardinality(c.service_area_ids)=0 or v_order.area_id=any(c.service_area_ids))
      order by case when v_order.area_id=any(c.service_area_ids) then 0 else 1 end,
        (select count(*) from public.belanjaku_orders o
          where o.courier_uid=c.user_id and o.status in ('ASSIGNED','ACCEPTED','PICKED_UP','ON_DELIVERY')),
        c.user_id limit 1 for update;
    if not found then raise exception 'no_active_courier' using errcode='55000'; end if;
    update public.belanjaku_orders set courier_uid=v_courier.user_id,status='ASSIGNED',updated_at=now() where id=p_order_id;
    v_after:=jsonb_build_object('status','ASSIGNED','courierUid',v_courier.user_id);
  else
    if v_order.status='CANCELLED' then return jsonb_build_object('success',true,'reused',true,'status','CANCELLED'); end if;
    if v_order.status in ('DELIVERED','COMPLETED') then raise exception 'belanjaku_order_not_cancellable' using errcode='55000'; end if;
    if v_order.payment_method='BALANCE' and v_order.payment_status='PAID' then
      update public.accounts set ledger_balance=ledger_balance+v_order.total,version=version+1,updated_at=now()
        where user_id=v_order.user_id;
      insert into public.wallet_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
        values(v_order.user_id,v_order.total,'BELANJAKU_REFUND','belanjaku_order',p_order_id,
          'belanjaku-refund:'||p_order_id,jsonb_build_object('actor_uid',p_actor_uid,'reason',left(coalesce(p_reason,''),500)));
    end if;
    update public.belanjaku_orders set status='CANCELLED',
      payment_status=case when payment_method='BALANCE' and payment_status='PAID' then 'REFUNDED' else payment_status end,
      updated_at=now() where id=p_order_id;
    v_after:=jsonb_build_object('status','CANCELLED');
  end if;
  insert into public.belanjaku_order_audit(order_id,action,actor_uid,actor_role,idempotency_key,request_hash,before_state,after_state)
    values(p_order_id,p_action,p_actor_uid,p_actor_role,p_idempotency_key,
      encode(digest(p_order_id||':'||p_action||':'||coalesce(p_reason,''),'sha256'),'hex'),
      jsonb_build_object('status',v_order.status),coalesce(v_after,'{}'::jsonb))
    on conflict(action,actor_uid,idempotency_key) do nothing;
  if p_action='ASSIGN_AUTO' then
    return jsonb_build_object('success',true,'orderId',p_order_id,'courierUid',v_courier.user_id,'workloadBeforeAssignment',v_workload);
  end if;
  return jsonb_build_object('success',true,'status',case when p_action='CONFIRM' then 'CONFIRMED' else 'CANCELLED' end,'reused',false);
end;
$$;

create or replace function public.belanjaku_courier_update_order(
  p_order_id text,p_courier_uid text,p_action text,p_cod_collected boolean,p_idempotency_key text
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_order public.belanjaku_orders%rowtype; v_next text; v_expected text;
begin
  if p_order_id is null or p_courier_uid is null or p_action not in ('ACCEPT','PICK_UP','START_DELIVERY','DELIVER') then
    raise exception 'invalid_courier_order_action' using errcode='22023';
  end if;
  if not exists(select 1 from public.belanjaku_couriers where user_id=p_courier_uid and is_active) then
    raise exception 'courier_not_active' using errcode='42501';
  end if;
  select * into v_order from public.belanjaku_orders where id=p_order_id for update;
  if not found then raise exception 'belanjaku_order_not_found' using errcode='P0002'; end if;
  if v_order.courier_uid<>p_courier_uid then raise exception 'courier_not_assigned' using errcode='42501'; end if;
  v_expected:=case p_action when 'ACCEPT' then 'ASSIGNED' when 'PICK_UP' then 'ACCEPTED' when 'START_DELIVERY' then 'PICKED_UP' else 'ON_DELIVERY' end;
  v_next:=case p_action when 'ACCEPT' then 'ACCEPTED' when 'PICK_UP' then 'PICKED_UP' when 'START_DELIVERY' then 'ON_DELIVERY' else 'DELIVERED' end;
  if v_order.status=v_next then return jsonb_build_object('success',true,'reused',true,'status',v_next); end if;
  if v_order.status<>v_expected then raise exception 'invalid_courier_order_transition' using errcode='55000'; end if;
  if p_action='DELIVER' and v_order.payment_method='COD' and p_cod_collected is not true then
    raise exception 'cod_collection_confirmation_required' using errcode='55000';
  end if;
  update public.belanjaku_orders set status=v_next,
    payment_status=case when p_action='DELIVER' and payment_method='COD' then 'PAID' else payment_status end,
    updated_at=now() where id=p_order_id;
  return jsonb_build_object('success',true,'status',v_next,
    'paymentStatus',case when p_action='DELIVER' and v_order.payment_method='COD' then 'PAID' else v_order.payment_status end);
end;
$$;

revoke all on function public.belanjaku_create_order(text,text,text,text,text,text,text,text,text,jsonb,text,text) from public,anon,authenticated;
revoke all on function public.belanjaku_set_release(boolean,text,text,text) from public,anon,authenticated;
revoke all on function public.belanjaku_set_courier_role(text,boolean,text[],text,text,text,text) from public,anon,authenticated;
revoke all on function public.belanjaku_admin_process_order(text,text,text,text,text,text) from public,anon,authenticated;
revoke all on function public.belanjaku_courier_update_order(text,text,text,boolean,text) from public,anon,authenticated;
grant execute on function public.belanjaku_create_order(text,text,text,text,text,text,text,text,text,jsonb,text,text) to service_role;
grant execute on function public.belanjaku_set_release(boolean,text,text,text) to service_role;
grant execute on function public.belanjaku_set_courier_role(text,boolean,text[],text,text,text,text) to service_role;
grant execute on function public.belanjaku_admin_process_order(text,text,text,text,text,text) to service_role;
grant execute on function public.belanjaku_courier_update_order(text,text,text,boolean,text) to service_role;
