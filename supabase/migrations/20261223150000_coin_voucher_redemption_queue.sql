-- Final voucher redemption queue on the authoritative PostgreSQL coin ledger.
-- Firebase/Firestore is not used for debit, queue state, fulfilment or refunds.

create table if not exists public.coin_voucher_catalog (
  voucher_id text primary key check (length(voucher_id) between 2 and 80),
  title text not null check (length(title) between 2 and 160),
  description text not null default '' check (length(description) <= 500),
  coin_cost bigint not null check (coin_cost > 0),
  is_active boolean not null default true,
  updated_at timestamptz not null default now()
);

create table if not exists public.coin_voucher_redemptions (
  redemption_id uuid primary key default gen_random_uuid(),
  user_id text not null check (length(user_id) between 1 and 128),
  voucher_id text not null references public.coin_voucher_catalog(voucher_id),
  voucher_title text not null,
  coin_cost bigint not null check (coin_cost > 0),
  status text not null check (status in ('PENDING','FULFILLED','REJECTED','CANCELLED')),
  request_id text not null check (length(request_id) between 16 and 100),
  voucher_code text,
  admin_uid text,
  admin_reason text,
  refund_key text unique,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(user_id, request_id)
);
create index if not exists coin_voucher_redemptions_queue_idx
  on public.coin_voucher_redemptions(status, created_at);
create index if not exists coin_voucher_redemptions_user_idx
  on public.coin_voucher_redemptions(user_id, created_at desc);

create table if not exists public.coin_voucher_allocations (
  id bigint generated always as identity primary key,
  redemption_id uuid not null references public.coin_voucher_redemptions(redemption_id),
  lot_id bigint not null references public.coin_lots(lot_id),
  amount bigint not null check (amount > 0),
  unique(redemption_id, lot_id)
);

create table if not exists public.coin_voucher_action_requests (
  idempotency_key text primary key check (length(idempotency_key) between 16 and 160),
  redemption_id uuid not null references public.coin_voucher_redemptions(redemption_id),
  action text not null check (action in ('FULFILL','REJECT','CANCEL')),
  result jsonb not null,
  created_at timestamptz not null default now()
);

alter table public.coin_voucher_catalog enable row level security;
alter table public.coin_voucher_redemptions enable row level security;
alter table public.coin_voucher_allocations enable row level security;
alter table public.coin_voucher_action_requests enable row level security;
revoke all on public.coin_voucher_catalog, public.coin_voucher_redemptions,
  public.coin_voucher_allocations, public.coin_voucher_action_requests
  from public, anon, authenticated;
grant select, insert, update on public.coin_voucher_catalog,
  public.coin_voucher_redemptions, public.coin_voucher_allocations,
  public.coin_voucher_action_requests to service_role;
grant usage, select on sequence public.coin_voucher_allocations_id_seq to service_role;
grant select on public.coin_economy_settings to service_role;

create or replace function public.coin_upsert_voucher_catalog(
  p_voucher_id text, p_title text, p_description text, p_coin_cost bigint, p_is_active boolean
) returns jsonb language plpgsql security definer set search_path=''
as $$
begin
  if p_voucher_id is null or p_voucher_id !~ '^[A-Za-z0-9_-]{2,80}$'
    or p_title is null or length(p_title) not between 2 and 160
    or length(coalesce(p_description,'')) > 500
    or p_coin_cost is null or p_coin_cost not between 1 and 1000000000
    or p_is_active is null then
    raise exception 'invalid_voucher_catalog_item' using errcode='22023';
  end if;
  insert into public.coin_voucher_catalog(voucher_id,title,description,coin_cost,is_active)
  values(p_voucher_id,btrim(p_title),coalesce(p_description,''),p_coin_cost,p_is_active)
  on conflict(voucher_id) do update set title=excluded.title,
    description=excluded.description,coin_cost=excluded.coin_cost,
    is_active=excluded.is_active,updated_at=now();
  return jsonb_build_object('success',true,'voucher_id',p_voucher_id);
end;
$$;

create or replace function public.coin_request_voucher(
  p_user_id text, p_voucher_id text, p_request_id text
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare
  v_old public.coin_voucher_redemptions%rowtype;
  v_voucher public.coin_voucher_catalog%rowtype;
  v_redemption public.coin_voucher_redemptions%rowtype;
  v_lot record;
  v_left bigint;
  v_take bigint;
  v_balance bigint;
  v_ledger_id bigint;
begin
  if p_user_id is null or length(p_user_id) not between 1 and 128
    or p_voucher_id is null or length(p_voucher_id) not between 2 and 80
    or p_request_id is null or length(p_request_id) not between 16 and 100 then
    raise exception 'invalid_voucher_redemption' using errcode='22023';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('voucher-request:'||p_user_id||':'||p_request_id,0)
  );
  select * into v_old from public.coin_voucher_redemptions
    where user_id=p_user_id and request_id=p_request_id;
  if found then
    if v_old.voucher_id<>p_voucher_id then
      raise exception 'voucher_request_id_conflict' using errcode='23505';
    end if;
    select balance into v_balance from public.coin_accounts where user_id=p_user_id;
    return jsonb_build_object('success',true,'reused',true,
      'redemption_id',v_old.redemption_id,'status',v_old.status,
      'coin_cost',v_old.coin_cost,'balance',coalesce(v_balance,0));
  end if;

  select * into v_voucher from public.coin_voucher_catalog
    where voucher_id=p_voucher_id and is_active=true for share;
  if not found then raise exception 'voucher_unavailable' using errcode='P0002'; end if;

  perform public.coin_wallet_snapshot(p_user_id);
  select balance into v_balance from public.coin_accounts where user_id=p_user_id for update;
  if coalesce(v_balance,0)<v_voucher.coin_cost then
    raise exception 'insufficient_coins' using errcode='22003';
  end if;

  insert into public.coin_voucher_redemptions(
    user_id,voucher_id,voucher_title,coin_cost,status,request_id
  ) values (
    p_user_id,p_voucher_id,v_voucher.title,v_voucher.coin_cost,'PENDING',p_request_id
  ) returning * into v_redemption;

  v_left:=v_voucher.coin_cost;
  for v_lot in
    select lot_id,remaining_amount from public.coin_lots
    where user_id=p_user_id and remaining_amount>0 and expires_at>now()
    order by expires_at,lot_id for update
  loop
    exit when v_left=0;
    v_take:=least(v_left,v_lot.remaining_amount);
    update public.coin_lots set remaining_amount=remaining_amount-v_take
      where lot_id=v_lot.lot_id;
    insert into public.coin_voucher_allocations(redemption_id,lot_id,amount)
      values(v_redemption.redemption_id,v_lot.lot_id,v_take);
    v_left:=v_left-v_take;
  end loop;
  if v_left<>0 then raise exception 'coin_lot_balance_inconsistent' using errcode='23514'; end if;

  update public.coin_accounts set balance=balance-v_voucher.coin_cost,updated_at=now()
    where user_id=p_user_id and balance>=v_voucher.coin_cost returning balance into v_balance;
  if not found then raise exception 'insufficient_coins' using errcode='22003'; end if;

  insert into public.coin_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
    values(p_user_id,-v_voucher.coin_cost,'SPEND','voucher',p_voucher_id,
      'voucher-spend:'||p_user_id||':'||p_request_id,
      jsonb_build_object('voucher_id',p_voucher_id,'request_id',p_request_id))
    returning entry_id into v_ledger_id;

  return jsonb_build_object('success',true,'reused',false,
    'redemption_id',v_redemption.redemption_id,'status',v_redemption.status,
    'coin_cost',v_redemption.coin_cost,'balance',v_balance,'ledger_id',v_ledger_id);
end;
$$;

create or replace function public.coin_refund_voucher(
  p_redemption_id uuid, p_refund_key text, p_reason text default ''
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare
  v_redemption public.coin_voucher_redemptions%rowtype;
  v_existing public.coin_voucher_action_requests%rowtype;
  v_balance bigint;
  v_expiry_days integer;
begin
  if p_refund_key is null or length(p_refund_key) not between 16 and 160 then
    raise exception 'invalid_voucher_refund_key' using errcode='22023';
  end if;
  select * into v_redemption from public.coin_voucher_redemptions
    where redemption_id=p_redemption_id for update;
  if not found then raise exception 'voucher_redemption_not_found' using errcode='P0002'; end if;
  select * into v_existing from public.coin_voucher_action_requests
    where idempotency_key=p_refund_key;
  if found then
    if v_existing.redemption_id<>p_redemption_id then
      raise exception 'voucher_refund_key_conflict' using errcode='23505';
    end if;
    select balance into v_balance from public.coin_accounts where user_id=v_redemption.user_id;
    return jsonb_build_object('success',true,'reused',true,'status',v_redemption.status,
      'refunded_coins',v_redemption.coin_cost,'balance',coalesce(v_balance,0));
  end if;
  if v_redemption.status not in ('REJECTED','CANCELLED') then
    raise exception 'voucher_not_refundable' using errcode='55000';
  end if;
  if v_redemption.refund_key is not null then
    raise exception 'voucher_already_refunded' using errcode='55000';
  end if;
  insert into public.coin_accounts(user_id) values(v_redemption.user_id) on conflict do nothing;
  perform 1 from public.coin_accounts where user_id=v_redemption.user_id for update;
  select coin_expiry_days into v_expiry_days from public.coin_economy_settings where singleton=true;
  update public.coin_accounts set balance=balance+v_redemption.coin_cost,updated_at=now()
    where user_id=v_redemption.user_id returning balance into v_balance;
  insert into public.coin_lots(user_id,source,source_ref,original_amount,remaining_amount,expires_at)
    values(v_redemption.user_id,'REFUND','voucher:'||p_redemption_id::text,
      v_redemption.coin_cost,v_redemption.coin_cost,
      now()+make_interval(days=>coalesce(v_expiry_days,30)));
  insert into public.coin_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
    values(v_redemption.user_id,v_redemption.coin_cost,'REFUND','voucher',p_redemption_id::text,
      'voucher-refund:'||p_refund_key,
      jsonb_build_object('redemption_id',p_redemption_id,'reason',left(coalesce(p_reason,''),500),
        'policy','new_refund_lot_expiry'));
  update public.coin_voucher_redemptions set refund_key=p_refund_key,updated_at=now()
    where redemption_id=p_redemption_id;
  insert into public.coin_voucher_action_requests(idempotency_key,redemption_id,action,result)
    values(p_refund_key,p_redemption_id,
      case when v_redemption.status='CANCELLED' then 'CANCEL' else 'REJECT' end,
      jsonb_build_object('success',true,'refunded_coins',v_redemption.coin_cost));
  return jsonb_build_object('success',true,'reused',false,'refunded_coins',
    v_redemption.coin_cost,'balance',v_balance);
end;
$$;

create or replace function public.coin_process_voucher_redemption(
  p_redemption_id uuid, p_action text, p_actor_uid text,
  p_idempotency_key text, p_voucher_code text default null, p_reason text default ''
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare
  v_redemption public.coin_voucher_redemptions%rowtype;
  v_existing public.coin_voucher_action_requests%rowtype;
begin
  if p_action not in ('FULFILL','REJECT') or p_actor_uid is null
    or length(p_actor_uid) not between 1 and 128
    or p_idempotency_key is null or length(p_idempotency_key) not between 16 and 160
    or (p_action='FULFILL' and (p_voucher_code is null or length(btrim(p_voucher_code)) not between 3 and 160))
    or (p_action='REJECT' and length(coalesce(p_reason,''))<3) then
    raise exception 'invalid_voucher_admin_action' using errcode='22023';
  end if;
  select * into v_redemption from public.coin_voucher_redemptions
    where redemption_id=p_redemption_id for update;
  if not found then raise exception 'voucher_redemption_not_found' using errcode='P0002'; end if;
  select * into v_existing from public.coin_voucher_action_requests where idempotency_key=p_idempotency_key;
  if found then
    if v_existing.redemption_id<>p_redemption_id or v_existing.action<>p_action then
      raise exception 'voucher_admin_idempotency_conflict' using errcode='23505';
    end if;
    return v_existing.result || jsonb_build_object('reused',true);
  end if;
  if v_redemption.status<>'PENDING' then
    raise exception 'voucher_redemption_not_pending' using errcode='55000';
  end if;
  if p_action='FULFILL' then
    update public.coin_voucher_redemptions set status='FULFILLED',
      voucher_code=btrim(p_voucher_code),admin_uid=p_actor_uid,
      admin_reason=null,updated_at=now() where redemption_id=p_redemption_id;
    insert into public.coin_voucher_action_requests(idempotency_key,redemption_id,action,result)
      values(p_idempotency_key,p_redemption_id,p_action,
        jsonb_build_object('success',true,'status','FULFILLED'));
    return jsonb_build_object('success',true,'status','FULFILLED','reused',false);
  end if;
  update public.coin_voucher_redemptions set status='REJECTED',
    admin_uid=p_actor_uid,admin_reason=left(p_reason,500),updated_at=now()
    where redemption_id=p_redemption_id;
  return public.coin_refund_voucher(p_redemption_id,p_idempotency_key,p_reason)
    || jsonb_build_object('status','REJECTED','reused',false);
end;
$$;

create or replace function public.coin_cancel_voucher_redemption(
  p_user_id text, p_redemption_id uuid, p_idempotency_key text
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_redemption public.coin_voucher_redemptions%rowtype;
begin
  if p_user_id is null or length(p_user_id) not between 1 and 128
    or p_redemption_id is null or p_idempotency_key is null
    or length(p_idempotency_key) not between 16 and 160 then
    raise exception 'invalid_voucher_cancel' using errcode='22023';
  end if;
  select * into v_redemption from public.coin_voucher_redemptions
    where redemption_id=p_redemption_id and user_id=p_user_id for update;
  if not found then raise exception 'voucher_redemption_not_found' using errcode='P0002'; end if;
  if v_redemption.status='CANCELLED' then
    return jsonb_build_object('success',true,'reused',true,'status','CANCELLED');
  end if;
  if v_redemption.status<>'PENDING' then
    raise exception 'voucher_redemption_not_cancellable' using errcode='55000';
  end if;
  update public.coin_voucher_redemptions set status='CANCELLED',updated_at=now()
    where redemption_id=p_redemption_id;
  return public.coin_refund_voucher(p_redemption_id,p_idempotency_key,'cancelled_by_user')
    || jsonb_build_object('status','CANCELLED');
end;
$$;

revoke all on function public.coin_upsert_voucher_catalog(text,text,text,bigint,boolean),
  public.coin_request_voucher(text,text,text), public.coin_refund_voucher(uuid,text,text),
  public.coin_process_voucher_redemption(uuid,text,text,text,text,text),
  public.coin_cancel_voucher_redemption(text,uuid,text)
  from public, anon, authenticated;
grant execute on function public.coin_upsert_voucher_catalog(text,text,text,bigint,boolean),
  public.coin_request_voucher(text,text,text), public.coin_refund_voucher(uuid,text,text),
  public.coin_process_voucher_redemption(uuid,text,text,text,text,text),
  public.coin_cancel_voucher_redemption(text,uuid,text)
  to service_role;

    or p_title is null or length(p_title) not between 2 and 160
    or length(coalesce(p_description,'')) > 500
    or p_coin_cost is null or p_coin_cost not between 1 and 1000000000
    or p_is_active is null then
    raise exception 'invalid_voucher_catalog_item' using errcode='22023';
  end if;
  insert into public.coin_voucher_catalog(voucher_id,title,description,coin_cost,is_active)
  values(p_voucher_id,btrim(p_title),coalesce(p_description,''),p_coin_cost,p_is_active)
  on conflict(voucher_id) do update set title=excluded.title,
    description=excluded.description,coin_cost=excluded.coin_cost,
    is_active=excluded.is_active,updated_at=now();
  return jsonb_build_object('success',true,'voucher_id',p_voucher_id);
end;
$$;

create or replace function public.coin_request_voucher(
  p_user_id text, p_voucher_id text, p_request_id text
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare
  v_old public.coin_voucher_redemptions%rowtype;
  v_voucher public.coin_voucher_catalog%rowtype;
  v_redemption public.coin_voucher_redemptions%rowtype;
  v_lot record;
  v_left bigint;
  v_take bigint;
  v_balance bigint;
  v_ledger_id bigint;
begin
  if p_user_id is null or length(p_user_id) not between 1 and 128
    or p_voucher_id is null or length(p_voucher_id) not between 2 and 80
    or p_request_id is null or length(p_request_id) not between 16 and 100 then
    raise exception 'invalid_voucher_redemption' using errcode='22023';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('voucher-request:'||p_user_id||':'||p_request_id,0)
  );
  select * into v_old from public.coin_voucher_redemptions
    where user_id=p_user_id and request_id=p_request_id;
  if found then
    if v_old.voucher_id<>p_voucher_id then
      raise exception 'voucher_request_id_conflict' using errcode='23505';
    end if;
    select balance into v_balance from public.coin_accounts where user_id=p_user_id;
    return jsonb_build_object('success',true,'reused',true,
      'redemption_id',v_old.redemption_id,'status',v_old.status,
      'coin_cost',v_old.coin_cost,'balance',coalesce(v_balance,0));
  end if;

  select * into v_voucher from public.coin_voucher_catalog
    where voucher_id=p_voucher_id and is_active=true for share;
  if not found then raise exception 'voucher_unavailable' using errcode='P0002'; end if;

  perform public.coin_wallet_snapshot(p_user_id);
  select balance into v_balance from public.coin_accounts where user_id=p_user_id for update;
  if coalesce(v_balance,0)<v_voucher.coin_cost then
    raise exception 'insufficient_coins' using errcode='22003';
  end if;

  insert into public.coin_voucher_redemptions(
    user_id,voucher_id,voucher_title,coin_cost,status,request_id
  ) values (
    p_user_id,p_voucher_id,v_voucher.title,v_voucher.coin_cost,'PENDING',p_request_id
  ) returning * into v_redemption;

  v_left:=v_voucher.coin_cost;
  for v_lot in
    select lot_id,remaining_amount from public.coin_lots
    where user_id=p_user_id and remaining_amount>0 and expires_at>now()
    order by expires_at,lot_id for update
  loop
    exit when v_left=0;
    v_take:=least(v_left,v_lot.remaining_amount);
    update public.coin_lots set remaining_amount=remaining_amount-v_take
      where lot_id=v_lot.lot_id;
    insert into public.coin_voucher_allocations(redemption_id,lot_id,amount)
      values(v_redemption.redemption_id,v_lot.lot_id,v_take);
    v_left:=v_left-v_take;
  end loop;
  if v_left<>0 then raise exception 'coin_lot_balance_inconsistent' using errcode='23514'; end if;

  update public.coin_accounts set balance=balance-v_voucher.coin_cost,updated_at=now()
    where user_id=p_user_id and balance>=v_voucher.coin_cost returning balance into v_balance;
  if not found then raise exception 'insufficient_coins' using errcode='22003'; end if;

  insert into public.coin_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
    values(p_user_id,-v_voucher.coin_cost,'SPEND','voucher',p_voucher_id,
      'voucher-spend:'||p_user_id||':'||p_request_id,
      jsonb_build_object('voucher_id',p_voucher_id,'request_id',p_request_id))
    returning entry_id into v_ledger_id;

  return jsonb_build_object('success',true,'reused',false,
    'redemption_id',v_redemption.redemption_id,'status',v_redemption.status,
    'coin_cost',v_redemption.coin_cost,'balance',v_balance,'ledger_id',v_ledger_id);
end;
$$;

create or replace function public.coin_refund_voucher(
  p_redemption_id uuid, p_refund_key text, p_reason text default ''
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare
  v_redemption public.coin_voucher_redemptions%rowtype;
  v_existing public.coin_voucher_action_requests%rowtype;
  v_balance bigint;
  v_expiry_days integer;
begin
  if p_refund_key is null or length(p_refund_key) not between 16 and 160 then
    raise exception 'invalid_voucher_refund_key' using errcode='22023';
  end if;
  select * into v_redemption from public.coin_voucher_redemptions
    where redemption_id=p_redemption_id for update;
  if not found then raise exception 'voucher_redemption_not_found' using errcode='P0002'; end if;
  select * into v_existing from public.coin_voucher_action_requests
    where idempotency_key=p_refund_key;
  if found then
    if v_existing.redemption_id<>p_redemption_id then
      raise exception 'voucher_refund_key_conflict' using errcode='23505';
    end if;
    select balance into v_balance from public.coin_accounts where user_id=v_redemption.user_id;
    return jsonb_build_object('success',true,'reused',true,'status',v_redemption.status,
      'refunded_coins',v_redemption.coin_cost,'balance',coalesce(v_balance,0));
  end if;
  if v_redemption.status not in ('REJECTED','CANCELLED') then
    raise exception 'voucher_not_refundable' using errcode='55000';
  end if;
  if v_redemption.refund_key is not null then
    raise exception 'voucher_already_refunded' using errcode='55000';
  end if;
  insert into public.coin_accounts(user_id) values(v_redemption.user_id) on conflict do nothing;
  perform 1 from public.coin_accounts where user_id=v_redemption.user_id for update;
  select coin_expiry_days into v_expiry_days from public.coin_economy_settings where singleton=true;
  update public.coin_accounts set balance=balance+v_redemption.coin_cost,updated_at=now()
    where user_id=v_redemption.user_id returning balance into v_balance;
  insert into public.coin_lots(user_id,source,source_ref,original_amount,remaining_amount,expires_at)
    values(v_redemption.user_id,'REFUND','voucher:'||p_redemption_id::text,
      v_redemption.coin_cost,v_redemption.coin_cost,
      now()+make_interval(days=>coalesce(v_expiry_days,30)));
  insert into public.coin_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
    values(v_redemption.user_id,v_redemption.coin_cost,'REFUND','voucher',p_redemption_id::text,
      'voucher-refund:'||p_refund_key,
      jsonb_build_object('redemption_id',p_redemption_id,'reason',left(coalesce(p_reason,''),500),
        'policy','new_refund_lot_expiry'));
  update public.coin_voucher_redemptions set refund_key=p_refund_key,updated_at=now()
    where redemption_id=p_redemption_id;
  insert into public.coin_voucher_action_requests(idempotency_key,redemption_id,action,result)
    values(p_refund_key,p_redemption_id,
      case when v_redemption.status='CANCELLED' then 'CANCEL' else 'REJECT' end,
      jsonb_build_object('success',true,'refunded_coins',v_redemption.coin_cost));
  return jsonb_build_object('success',true,'reused',false,'refunded_coins',
    v_redemption.coin_cost,'balance',v_balance);
end;
$$;

create or replace function public.coin_process_voucher_redemption(
  p_redemption_id uuid, p_action text, p_actor_uid text,
  p_idempotency_key text, p_voucher_code text default null, p_reason text default ''
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare
  v_redemption public.coin_voucher_redemptions%rowtype;
  v_existing public.coin_voucher_action_requests%rowtype;
begin
  if p_action not in ('FULFILL','REJECT') or p_actor_uid is null
    or length(p_actor_uid) not between 1 and 128
    or p_idempotency_key is null or length(p_idempotency_key) not between 16 and 160
    or (p_action='FULFILL' and (p_voucher_code is null or length(btrim(p_voucher_code)) not between 3 and 160))
    or (p_action='REJECT' and length(coalesce(p_reason,''))<3) then
    raise exception 'invalid_voucher_admin_action' using errcode='22023';
  end if;
  select * into v_redemption from public.coin_voucher_redemptions
    where redemption_id=p_redemption_id for update;
  if not found then raise exception 'voucher_redemption_not_found' using errcode='P0002'; end if;
  select * into v_existing from public.coin_voucher_action_requests where idempotency_key=p_idempotency_key;
  if found then
    if v_existing.redemption_id<>p_redemption_id or v_existing.action<>p_action then
      raise exception 'voucher_admin_idempotency_conflict' using errcode='23505';
    end if;
    return v_existing.result || jsonb_build_object('reused',true);
  end if;
  if v_redemption.status<>'PENDING' then
    raise exception 'voucher_redemption_not_pending' using errcode='55000';
  end if;
  if p_action='FULFILL' then
    update public.coin_voucher_redemptions set status='FULFILLED',
      voucher_code=btrim(p_voucher_code),admin_uid=p_actor_uid,
      admin_reason=null,updated_at=now() where redemption_id=p_redemption_id;
    insert into public.coin_voucher_action_requests(idempotency_key,redemption_id,action,result)
      values(p_idempotency_key,p_redemption_id,p_action,
        jsonb_build_object('success',true,'status','FULFILLED'));
    return jsonb_build_object('success',true,'status','FULFILLED','reused',false);
  end if;
  update public.coin_voucher_redemptions set status='REJECTED',
    admin_uid=p_actor_uid,admin_reason=left(p_reason,500),updated_at=now()
    where redemption_id=p_redemption_id;
  return public.coin_refund_voucher(p_redemption_id,p_idempotency_key,p_reason)
    || jsonb_build_object('status','REJECTED','reused',false);
end;
$$;

create or replace function public.coin_cancel_voucher_redemption(
  p_user_id text, p_redemption_id uuid, p_idempotency_key text
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_redemption public.coin_voucher_redemptions%rowtype;
begin
  if p_user_id is null or length(p_user_id) not between 1 and 128
    or p_redemption_id is null or p_idempotency_key is null
    or length(p_idempotency_key) not between 16 and 160 then
    raise exception 'invalid_voucher_cancel' using errcode='22023';
  end if;
  select * into v_redemption from public.coin_voucher_redemptions
    where redemption_id=p_redemption_id and user_id=p_user_id for update;
  if not found then raise exception 'voucher_redemption_not_found' using errcode='P0002'; end if;
  if v_redemption.status='CANCELLED' then
    return jsonb_build_object('success',true,'reused',true,'status','CANCELLED');
  end if;
  if v_redemption.status<>'PENDING' then
    raise exception 'voucher_redemption_not_cancellable' using errcode='55000';
  end if;
  update public.coin_voucher_redemptions set status='CANCELLED',updated_at=now()
    where redemption_id=p_redemption_id;
  return public.coin_refund_voucher(p_redemption_id,p_idempotency_key,'cancelled_by_user')
    || jsonb_build_object('status','CANCELLED');
end;
$$;

revoke all on function public.coin_upsert_voucher_catalog(text,text,text,bigint,boolean),
  public.coin_request_voucher(text,text,text), public.coin_refund_voucher(uuid,text,text),
  public.coin_process_voucher_redemption(uuid,text,text,text,text,text),
  public.coin_cancel_voucher_redemption(text,uuid,text)
  from public, anon, authenticated;
grant execute on function public.coin_upsert_voucher_catalog(text,text,text,bigint,boolean),
  public.coin_request_voucher(text,text,text), public.coin_refund_voucher(uuid,text,text),
  public.coin_process_voucher_redemption(uuid,text,text,text,text,text),
  public.coin_cancel_voucher_redemption(text,uuid,text)
  to service_role;
