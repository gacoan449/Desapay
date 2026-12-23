-- Atomic coin purchase reservations, FEFO allocations, deterministic locks and idempotent refunds.
-- Additive only. Existing Rupiah accounts/wallet_ledger remain canonical.
create table if not exists public.coin_purchase_reservations (
  reservation_id uuid primary key default gen_random_uuid(),
  user_id text not null,
  tx_ref text not null,
  purchase_type text not null check (purchase_type in ('PPOB','BELANJAKU')),
  gross_idr bigint not null check (gross_idr >= 0),
  coin_amount bigint not null default 0 check (coin_amount >= 0),
  requested_coin_amount bigint not null default 0 check (requested_coin_amount >= 0),
  discount_idr bigint not null default 0 check (discount_idr >= 0),
  rupiah_amount bigint not null check (rupiah_amount >= 0),
  status text not null check (status in ('RESERVED','SETTLED','REFUNDED','RELEASED')),
  idempotency_key text not null unique,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(purchase_type,tx_ref)
);
create table if not exists public.coin_lot_allocations (
  id bigint generated always as identity primary key,
  user_id text not null,
  purchase_type text not null check (purchase_type in ('PPOB','BELANJAKU')),
  tx_ref text not null,
  ledger_id bigint not null references public.coin_ledger(entry_id),
  lot_id bigint not null references public.coin_lots(lot_id),
  amount bigint not null check (amount > 0),
  refunded_amount bigint not null default 0 check (refunded_amount >= 0 and refunded_amount <= amount),
  created_at timestamptz not null default now(),
  unique(ledger_id,lot_id)
);
create index if not exists coin_lot_allocations_tx_idx on public.coin_lot_allocations(tx_ref,ledger_id);
create table if not exists public.coin_refund_requests (
  idempotency_key text primary key,
  reservation_id uuid not null references public.coin_purchase_reservations(reservation_id),
  restored_coins bigint not null default 0,
  created_at timestamptz not null default now()
);
create table if not exists public.coin_reward_requests (
  idempotency_key text primary key,
  user_id text not null,
  source text not null,
  source_ref text not null,
  awarded integer not null check (awarded >= 0),
  balance_after bigint not null check (balance_after >= 0),
  created_at timestamptz not null default now()
);
alter table public.coin_purchase_reservations enable row level security;
alter table public.coin_lot_allocations enable row level security;
alter table public.coin_reward_requests enable row level security;
alter table public.coin_refund_requests enable row level security;
revoke all on public.coin_purchase_reservations,public.coin_lot_allocations,public.coin_reward_requests,public.coin_refund_requests from anon,authenticated;
grant select,insert,update on public.coin_purchase_reservations,public.coin_lot_allocations,public.coin_reward_requests,public.coin_refund_requests to service_role;
grant usage,select on sequence public.coin_lot_allocations_id_seq to service_role;

create table if not exists public.coin_migration_requests (
  idempotency_key text primary key,
  user_id text not null,
  source_balance bigint not null,
  imported_amount bigint not null default 0,
  outcome text not null check (outcome in ('IMPORTED','SKIPPED_EXISTING','SKIPPED_ZERO')),
  created_at timestamptz not null default now()
);
alter table public.coin_migration_requests enable row level security;
revoke all on public.coin_migration_requests from anon,authenticated;
grant select,insert on public.coin_migration_requests to service_role;

create or replace function public.coin_import_legacy_balance(
 p_user_id text,p_amount bigint,p_idempotency_key text
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare old public.coin_migration_requests%rowtype; b bigint; outcome text; lid bigint;
begin
 if p_user_id is null or length(p_user_id) not between 1 and 128 or p_amount is null or p_amount<0
 or p_amount>9000000000000000 or p_idempotency_key is null or length(p_idempotency_key) not between 16 and 200 then
 raise exception 'invalid_coin_migration' using errcode='22023'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_idempotency_key,0));
 select * into old from public.coin_migration_requests where idempotency_key=p_idempotency_key;
 if found then
  if old.user_id<>p_user_id or old.source_balance<>p_amount then raise exception 'coin_migration_idempotency_conflict' using errcode='23505'; end if;
  return jsonb_build_object('success',true,'reused',true,'outcome',old.outcome,'imported',old.imported_amount);
 end if;
 insert into public.coin_accounts(user_id) values(p_user_id) on conflict do nothing;
 select balance into b from public.coin_accounts where user_id=p_user_id for update;
 if p_amount=0 then outcome:='SKIPPED_ZERO';
 elsif b<>0 then outcome:='SKIPPED_EXISTING';
 else
  update public.coin_accounts set balance=p_amount,updated_at=now() where user_id=p_user_id;
  insert into public.coin_lots(user_id,source,source_ref,original_amount,remaining_amount,expires_at)
   values(p_user_id,'PROMO',p_idempotency_key,p_amount,p_amount,now()+(select make_interval(days=>coin_expiry_days) from public.coin_economy_settings where singleton=true));
  insert into public.coin_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
   values(p_user_id,p_amount,'ADJUSTMENT','firestore_migration',p_user_id,p_idempotency_key,
    jsonb_build_object('source','legacy_firestore','imported_amount',p_amount));
  outcome:='IMPORTED';
 end if;
 insert into public.coin_migration_requests(idempotency_key,user_id,source_balance,imported_amount,outcome)
 values(p_idempotency_key,p_user_id,p_amount,case when outcome='IMPORTED' then p_amount else 0 end,outcome);
 return jsonb_build_object('success',true,'reused',false,'outcome',outcome,'imported',case when outcome='IMPORTED' then p_amount else 0 end,'balance',b);
end; $$;

-- Replace snapshot with one expiry ledger entry per lot. The account row serializes expiry.
create or replace function public.coin_wallet_snapshot(p_user_id text)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_balance bigint; v_active bigint; v_next timestamptz; r record;
begin
 if p_user_id is null or length(p_user_id) not between 1 and 128 then raise exception 'invalid_user' using errcode='22023'; end if;
 insert into public.coin_accounts(user_id) values(p_user_id) on conflict(user_id) do nothing;
 perform 1 from public.coin_accounts where user_id=p_user_id for update;
 for r in select lot_id,remaining_amount from public.coin_lots
   where user_id=p_user_id and remaining_amount>0 and expires_at<=now()
   order by expires_at,lot_id for update
 loop
   update public.coin_lots set remaining_amount=0 where lot_id=r.lot_id;
   update public.coin_accounts set balance=balance-r.remaining_amount,updated_at=now()
     where user_id=p_user_id and balance>=r.remaining_amount;
   if not found then raise exception 'coin_lot_balance_inconsistent' using errcode='23514'; end if;
   insert into public.coin_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
   values(p_user_id,-r.remaining_amount,'EXPIRED','coin_lot',r.lot_id::text,
     'expiry:'||r.lot_id::text,jsonb_build_object('lot_id',r.lot_id));
 end loop;
 select balance into v_balance from public.coin_accounts where user_id=p_user_id;
 select coalesce(sum(remaining_amount),0),min(expires_at) into v_active,v_next
 from public.coin_lots where user_id=p_user_id and remaining_amount>0 and expires_at>now();
 return jsonb_build_object('balance',v_balance,'active_coins',v_active,'next_expiry',v_next);
end; $$;

-- Reward idempotency is persisted even when the daily cap makes the reward zero.
create or replace function public.coin_award(
 p_user_id text,p_source text,p_source_ref text,p_idempotency_key text,p_requested_amount integer
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare s public.coin_economy_settings%rowtype; e integer; a integer; b bigint; old public.coin_reward_requests%rowtype;
begin
 if p_user_id is null or length(p_user_id) not between 1 and 128 or p_source not in ('GAME','CHECKIN')
 or p_source_ref is null or length(p_source_ref) not between 1 and 160
 or p_idempotency_key is null or length(p_idempotency_key) not between 16 and 160
 or p_requested_amount is null then raise exception 'invalid_coin_award' using errcode='22023'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user_id||':'||p_idempotency_key,0));
 select * into old from public.coin_reward_requests where idempotency_key=p_idempotency_key;
 if found then
   if old.user_id<>p_user_id or old.source<>p_source or old.source_ref<>p_source_ref then raise exception 'coin_idempotency_conflict' using errcode='23505'; end if;
   return jsonb_build_object('ok',true,'reused',true,'awarded',old.awarded,'balance',old.balance_after);
 end if;
 select * into s from public.coin_economy_settings where singleton=true;
 if p_requested_amount<s.random_coin_min or p_requested_amount>s.random_coin_max then raise exception 'coin_reward_out_of_range' using errcode='22023'; end if;
 insert into public.coin_accounts(user_id) values(p_user_id) on conflict do nothing;
 perform 1 from public.coin_accounts where user_id=p_user_id for update;
 insert into public.coin_daily_earned(user_id,earned_on) values(p_user_id,(now() at time zone 'Asia/Jakarta')::date) on conflict do nothing;
 select earned_amount into e from public.coin_daily_earned where user_id=p_user_id and earned_on=(now() at time zone 'Asia/Jakarta')::date for update;
 a:=greatest(0,least(p_requested_amount,s.daily_coin_cap-e));
 if a>0 then
   update public.coin_accounts set balance=balance+a,updated_at=now() where user_id=p_user_id returning balance into b;
   insert into public.coin_lots(user_id,source,source_ref,original_amount,remaining_amount,expires_at)
   values(p_user_id,p_source,p_source_ref,a,a,now()+make_interval(days=>s.coin_expiry_days));
   insert into public.coin_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
   values(p_user_id,a,p_source,lower(p_source),p_source_ref,p_idempotency_key,jsonb_build_object('daily_cap',s.daily_coin_cap));
   update public.coin_daily_earned set earned_amount=earned_amount+a,updated_at=now()
    where user_id=p_user_id and earned_on=(now() at time zone 'Asia/Jakarta')::date;
 else
   select balance into b from public.coin_accounts where user_id=p_user_id;
 end if;
 insert into public.coin_reward_requests values(p_idempotency_key,p_user_id,p_source,p_source_ref,a,b,now());
 return jsonb_build_object('ok',true,'reused',false,'awarded',a,'balance',b,'cap_reached',a=0);
end; $$;

-- Reserve a purchase: Rupiah and coin debit/allocation commit or roll back together.
-- p_use_coins is an upper bound/request; server caps discount at configured percentage.
create or replace function public.coin_reserve_purchase(
 p_user_id text,p_tx_ref text,p_purchase_type text,p_gross_idr bigint,
 p_use_coins bigint,p_idempotency_key text
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare acc public.accounts%rowtype; ca public.coin_accounts%rowtype; s public.coin_economy_settings%rowtype;
 r public.coin_purchase_reservations%rowtype; l record; v_coins bigint:=0; v_discount bigint:=0;
 v_rupiah bigint; v_left bigint; v_take bigint; v_ledger bigint; v_balance bigint; v_alloc jsonb:='[]'::jsonb; x jsonb;
begin
 if p_user_id is null or p_tx_ref is null or p_purchase_type not in ('PPOB','BELANJAKU')
 or p_gross_idr is null or p_gross_idr<0 or p_use_coins is null or p_use_coins<0
 or p_idempotency_key is null or length(p_idempotency_key) not between 16 and 160 then
 raise exception 'invalid_coin_purchase' using errcode='22023'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('coin-idem:'||p_idempotency_key,0));
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('coin-purchase:'||p_purchase_type||':'||p_tx_ref,0));
 select * into r from public.coin_purchase_reservations where idempotency_key=p_idempotency_key;
 if found then
   if r.user_id<>p_user_id or r.tx_ref<>p_tx_ref or r.purchase_type<>p_purchase_type
     or r.gross_idr<>p_gross_idr or r.requested_coin_amount<>p_use_coins then raise exception 'coin_idempotency_conflict' using errcode='23505'; end if;
   return jsonb_build_object('success',true,'reused',true,'reservation_id',r.reservation_id,'coins',r.coin_amount,'discount_idr',r.discount_idr,'rupiah_amount',r.rupiah_amount,'status',r.status);
 end if;
 -- Mandatory lock order: Rupiah account, coin account, then FEFO lots.
 select * into acc from public.accounts where user_id=p_user_id for update;
 if not found then raise exception 'wallet_account_not_found' using errcode='P0002'; end if;
 if acc.account_status<>'active' then raise exception 'wallet_account_not_active' using errcode='42501'; end if;
 insert into public.coin_accounts(user_id) values(p_user_id) on conflict do nothing;
 -- Expire stale lots while holding the Rupiah-account lock first, then coin-account lock.
 perform public.coin_wallet_snapshot(p_user_id);
 select * into ca from public.coin_accounts where user_id=p_user_id for update;
 select * into s from public.coin_economy_settings where singleton=true;
 v_discount:=least((p_gross_idr*s.max_coin_usage_percent)/100,p_use_coins*s.coin_to_idr_rate);
 v_coins:=case when s.coin_to_idr_rate>0 then least(p_use_coins,(v_discount+s.coin_to_idr_rate-1)/s.coin_to_idr_rate) else 0 end;
 v_discount:=v_coins*s.coin_to_idr_rate;
 v_discount:=least(v_discount,(p_gross_idr*s.max_coin_usage_percent)/100);
 v_coins:=least(v_coins,ca.balance);
 v_discount:=least(v_coins*s.coin_to_idr_rate,(p_gross_idr*s.max_coin_usage_percent)/100);
 v_coins:=least(v_coins,(p_gross_idr*s.max_coin_usage_percent)/100/s.coin_to_idr_rate);
 v_discount:=v_coins*s.coin_to_idr_rate;
 v_rupiah:=p_gross_idr-v_discount;
 if acc.ledger_balance-acc.reserved_balance<v_rupiah then raise exception 'insufficient_available_balance' using errcode='22003'; end if;
 v_left:=v_coins;
 if v_left>0 then
   for l in select lot_id,remaining_amount from public.coin_lots
     where user_id=p_user_id and remaining_amount>0 and expires_at>now()
     order by expires_at,lot_id for update
   loop
     exit when v_left=0;
     v_take:=least(v_left,l.remaining_amount);
     update public.coin_lots set remaining_amount=remaining_amount-v_take where lot_id=l.lot_id;
     v_alloc:=v_alloc||jsonb_build_array(jsonb_build_object('lot_id',l.lot_id,'amount',v_take));
     v_left:=v_left-v_take;
   end loop;
   if v_left>0 then raise exception 'coin_lot_balance_inconsistent' using errcode='23514'; end if;
   update public.coin_accounts set balance=balance-v_coins,updated_at=now() where user_id=p_user_id and balance>=v_coins returning balance into v_balance;
   if not found then raise exception 'insufficient_coins' using errcode='22003'; end if;
   insert into public.coin_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
    values(p_user_id,-v_coins,'SPEND',lower(p_purchase_type),p_tx_ref,'coin-spend:'||p_idempotency_key,
      jsonb_build_object('discount_idr',v_discount)) returning entry_id into v_ledger;
   for x in select value from jsonb_array_elements(v_alloc)
   loop
     insert into public.coin_lot_allocations(user_id,purchase_type,tx_ref,ledger_id,lot_id,amount)
     values(p_user_id,p_purchase_type,p_tx_ref,v_ledger,(x->>'lot_id')::bigint,(x->>'amount')::bigint);
   end loop;
   v_left:=v_coins-(select coalesce(sum((value->>'amount')::bigint),0) from jsonb_array_elements(v_alloc));
   if v_left<>0 then raise exception 'coin_allocation_failed' using errcode='23514'; end if;
 end if;
 update public.accounts set reserved_balance=reserved_balance+v_rupiah,version=version+1,updated_at=now() where user_id=p_user_id;
 insert into public.coin_purchase_reservations(user_id,tx_ref,purchase_type,gross_idr,coin_amount,requested_coin_amount,discount_idr,rupiah_amount,status,idempotency_key)
 values(p_user_id,p_tx_ref,p_purchase_type,p_gross_idr,v_coins,p_use_coins,v_discount,v_rupiah,'RESERVED',p_idempotency_key)
 returning * into r;
 return jsonb_build_object('success',true,'reused',false,'reservation_id',r.reservation_id,'coins',v_coins,'discount_idr',v_discount,'rupiah_amount',v_rupiah,'status',r.status);
end; $$;

create or replace function public.coin_settle_purchase(p_reservation_id uuid,p_success boolean)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare r public.coin_purchase_reservations%rowtype;
begin
 select * into r from public.coin_purchase_reservations where reservation_id=p_reservation_id for update;
 if not found then raise exception 'coin_reservation_not_found' using errcode='P0002'; end if;
 if r.status in ('SETTLED','REFUNDED','RELEASED') then return jsonb_build_object('success',true,'reused',true,'status',r.status); end if;
 perform 1 from public.accounts where user_id=r.user_id for update;
 perform 1 from public.coin_accounts where user_id=r.user_id for update;
 if p_success then
   update public.accounts set ledger_balance=ledger_balance-r.rupiah_amount,reserved_balance=reserved_balance-r.rupiah_amount,version=version+1,updated_at=now()
    where user_id=r.user_id and ledger_balance>=r.rupiah_amount and reserved_balance>=r.rupiah_amount;
   if not found then raise exception 'wallet_reservation_inconsistent' using errcode='23514'; end if;
   insert into public.wallet_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
    values(r.user_id,-r.rupiah_amount,case r.purchase_type when 'PPOB' then 'PPOB_PURCHASE' else 'BELANJAKU_ORDER' end,
      lower(r.purchase_type),r.tx_ref,'coin-rupiah-debit:'||r.reservation_id,jsonb_build_object('coin_discount',r.discount_idr));
   update public.coin_purchase_reservations set status='SETTLED',updated_at=now() where reservation_id=p_reservation_id;
 else
   perform public.coin_refund_purchase(p_reservation_id,'provider-failure:'||r.reservation_id::text);
   update public.coin_purchase_reservations set status='RELEASED',updated_at=now() where reservation_id=p_reservation_id;
 end if;
 return jsonb_build_object('success',true,'reused',false,'status',case when p_success then 'SETTLED' else 'RELEASED' end);
end; $$;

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

create or replace function public.coin_reconcile(p_user_id text)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare b bigint; lots bigint; ledger bigint;
begin
 select balance into b from public.coin_accounts where user_id=p_user_id;
 select coalesce(sum(remaining_amount),0) into lots from public.coin_lots where user_id=p_user_id and expires_at>now();
 select coalesce(sum(amount),0) into ledger from public.coin_ledger where user_id=p_user_id;
 return jsonb_build_object('user_id',p_user_id,'account_balance',coalesce(b,0),'active_lots',lots,'ledger_net',ledger,
  'lots_match',coalesce(b,0)=lots,'ledger_match',coalesce(b,0)=ledger);
end; $$;

revoke all on function public.coin_wallet_snapshot(text),public.coin_award(text,text,text,text,integer),
 public.coin_reserve_purchase(text,text,text,bigint,bigint,text),public.coin_settle_purchase(uuid,boolean),
 public.coin_refund_purchase(uuid,text),public.coin_reconcile(text),public.coin_import_legacy_balance(text,bigint,text) from public,anon,authenticated;
grant execute on function public.coin_wallet_snapshot(text),public.coin_award(text,text,text,text,integer),
 public.coin_reserve_purchase(text,text,text,bigint,bigint,text),public.coin_settle_purchase(uuid,boolean),
 public.coin_refund_purchase(uuid,text),public.coin_reconcile(text),public.coin_import_legacy_balance(text,bigint,text) to service_role;
