-- Atomic DesaPay coin wallet foundation (PostgreSQL is the source of truth).
-- Additive migration: does not modify Belanjaku release settings or existing Rupiah balances.

create table if not exists public.coin_economy_settings (
  singleton boolean primary key default true check (singleton),
  daily_coin_cap integer not null default 20 check (daily_coin_cap between 0 and 100000),
  random_coin_min integer not null default 2 check (random_coin_min between 0 and 10000),
  random_coin_max integer not null default 5 check (random_coin_max between random_coin_min and 10000),
  coin_to_idr_rate bigint not null default 10 check (coin_to_idr_rate between 1 and 1000000),
  max_coin_usage_percent integer not null default 20 check (max_coin_usage_percent between 0 and 100),
  coin_expiry_days integer not null default 30 check (coin_expiry_days between 1 and 3650),
  updated_at timestamptz not null default now()
);
insert into public.coin_economy_settings(singleton) values(true) on conflict(singleton) do nothing;

create table if not exists public.coin_accounts (
  user_id text primary key check (length(user_id) between 1 and 128),
  balance bigint not null default 0 check (balance >= 0),
  updated_at timestamptz not null default now()
);
create table if not exists public.coin_lots (
  lot_id bigint generated always as identity primary key,
  user_id text not null references public.coin_accounts(user_id),
  source text not null check (source in ('GAME','CHECKIN','PROMO','REFUND')),
  source_ref text not null,
  original_amount bigint not null check (original_amount > 0),
  remaining_amount bigint not null check (remaining_amount >= 0 and remaining_amount <= original_amount),
  earned_at timestamptz not null default now(),
  expires_at timestamptz not null,
  unique(user_id,source,source_ref)
);
create index if not exists coin_lots_fefo_idx
  on public.coin_lots(user_id,expires_at,lot_id) where remaining_amount > 0;

create table if not exists public.coin_ledger (
  entry_id bigint generated always as identity primary key,
  user_id text not null,
  amount bigint not null check (amount <> 0),
  entry_type text not null check (entry_type in ('GAME','CHECKIN','SPEND','REFUND','EXPIRED','ADJUSTMENT')),
  reference_type text,
  reference_id text,
  idempotency_key text not null unique,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists coin_ledger_user_created_idx
  on public.coin_ledger(user_id,created_at desc,entry_id desc);

create table if not exists public.coin_daily_earned (
  user_id text not null,
  earned_on date not null,
  earned_amount integer not null default 0 check (earned_amount >= 0),
  updated_at timestamptz not null default now(),
  primary key(user_id,earned_on)
);

create or replace function public.reject_coin_ledger_mutation()
returns trigger language plpgsql set search_path='' as $$
begin
  raise exception 'coin_ledger is append-only' using errcode='55000';
end; $$;
drop trigger if exists coin_ledger_no_mutation on public.coin_ledger;
create trigger coin_ledger_no_mutation before update or delete on public.coin_ledger
for each row execute function public.reject_coin_ledger_mutation();

alter table public.coin_accounts enable row level security;
alter table public.coin_lots enable row level security;
alter table public.coin_ledger enable row level security;
alter table public.coin_daily_earned enable row level security;
alter table public.coin_economy_settings enable row level security;
revoke all on public.coin_accounts,public.coin_lots,public.coin_ledger,public.coin_daily_earned,public.coin_economy_settings from anon,authenticated;
grant select on public.coin_accounts,public.coin_lots,public.coin_ledger to authenticated;
drop policy if exists coin_accounts_select_own on public.coin_accounts;
create policy coin_accounts_select_own on public.coin_accounts for select to authenticated
using ((select auth.jwt()->>'iss')='https://securetoken.google.com/desapay-staging'
 and (select auth.jwt()->>'aud')='desapay-staging'
 and (select auth.jwt()->>'sub')=user_id);
drop policy if exists coin_lots_select_own on public.coin_lots;
create policy coin_lots_select_own on public.coin_lots for select to authenticated
using ((select auth.jwt()->>'iss')='https://securetoken.google.com/desapay-staging'
 and (select auth.jwt()->>'aud')='desapay-staging'
 and (select auth.jwt()->>'sub')=user_id);
drop policy if exists coin_ledger_select_own on public.coin_ledger;
create policy coin_ledger_select_own on public.coin_ledger for select to authenticated
using ((select auth.jwt()->>'iss')='https://securetoken.google.com/desapay-staging'
 and (select auth.jwt()->>'aud')='desapay-staging'
 and (select auth.jwt()->>'sub')=user_id);

create or replace function public.coin_wallet_snapshot(p_user_id text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_balance bigint; v_expired bigint; v_next timestamptz; v_active bigint;
begin
 if p_user_id is null or length(p_user_id) not between 1 and 128 then raise exception 'invalid_user' using errcode='22023'; end if;
 insert into public.coin_accounts(user_id) values(p_user_id) on conflict(user_id) do nothing;
 perform 1 from public.coin_accounts where user_id=p_user_id for update;
 select coalesce(sum(remaining_amount),0) into v_expired
 from public.coin_lots where user_id=p_user_id and remaining_amount>0 and expires_at<=now();
 update public.coin_lots set remaining_amount=0
 where user_id=p_user_id and remaining_amount>0 and expires_at<=now();
 if v_expired>0 then
   update public.coin_accounts set balance=greatest(0,balance-v_expired),updated_at=now()
   where user_id=p_user_id returning balance into v_balance;
   insert into public.coin_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
   values(p_user_id,-v_expired,'EXPIRED','expiry',to_char(now(),'YYYY-MM-DD'),
     'coin-expiry:'||p_user_id||':'||to_char(now() at time zone 'UTC','YYYY-MM-DD'),
     jsonb_build_object('expired_coins',v_expired));
 else
   select balance into v_balance from public.coin_accounts where user_id=p_user_id;
 end if;
 select coalesce(sum(remaining_amount),0),min(expires_at)
 into v_active,v_next from public.coin_lots
 where user_id=p_user_id and remaining_amount>0 and expires_at>now();
 return jsonb_build_object('balance',coalesce(v_balance,0),'active_coins',v_active,'next_expiry',v_next);
end; $$;

create or replace function public.coin_award(
 p_user_id text,p_source text,p_source_ref text,p_idempotency_key text,p_requested_amount integer
) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_settings public.coin_economy_settings%rowtype; v_today date; v_earned integer; v_award integer; v_balance bigint;
 v_existing public.coin_ledger%rowtype;
begin
 if p_user_id is null or length(p_user_id) not between 1 and 128
   or p_source not in ('GAME','CHECKIN') or p_source_ref is null or length(p_source_ref) not between 1 and 160
   or p_idempotency_key is null or length(p_idempotency_key) not between 16 and 160
   or p_requested_amount is null or p_requested_amount<0 then raise exception 'invalid_coin_award' using errcode='22023'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user_id||':'||p_idempotency_key,0));
 select * into v_existing from public.coin_ledger where idempotency_key=p_idempotency_key;
 if found then
   if v_existing.user_id<>p_user_id or v_existing.entry_type<>p_source then raise exception 'coin_idempotency_conflict' using errcode='23505'; end if;
   select balance into v_balance from public.coin_accounts where user_id=p_user_id;
   return jsonb_build_object('ok',true,'reused',true,'awarded',v_existing.amount,'balance',v_balance);
 end if;
 select * into v_settings from public.coin_economy_settings where singleton=true;
 if p_requested_amount < v_settings.random_coin_min or p_requested_amount > v_settings.random_coin_max then
   raise exception 'coin_reward_out_of_range' using errcode='22023';
 end if;
 v_today:=(now() at time zone 'Asia/Jakarta')::date;
 insert into public.coin_accounts(user_id) values(p_user_id) on conflict(user_id) do nothing;
 perform 1 from public.coin_accounts where user_id=p_user_id for update;
 insert into public.coin_daily_earned(user_id,earned_on) values(p_user_id,v_today) on conflict do nothing;
 select earned_amount into v_earned from public.coin_daily_earned where user_id=p_user_id and earned_on=v_today for update;
 v_award:=least(least(p_requested_amount,v_settings.daily_coin_cap-v_earned),v_settings.random_coin_max);
 v_award:=greatest(0,v_award);
 if v_award>0 then
   update public.coin_accounts set balance=balance+v_award,updated_at=now() where user_id=p_user_id returning balance into v_balance;
   insert into public.coin_lots(user_id,source,source_ref,original_amount,remaining_amount,expires_at)
   values(p_user_id,p_source,p_source_ref,v_award,v_award,now()+make_interval(days=>v_settings.coin_expiry_days));
   insert into public.coin_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
   values(p_user_id,v_award,p_source,lower(p_source),p_source_ref,p_idempotency_key,
     jsonb_build_object('daily_cap',v_settings.daily_coin_cap,'earned_on',v_today));
   update public.coin_daily_earned set earned_amount=earned_amount+v_award,updated_at=now()
   where user_id=p_user_id and earned_on=v_today;
 else
   select balance into v_balance from public.coin_accounts where user_id=p_user_id;
 end if;
 return jsonb_build_object('ok',true,'awarded',v_award,'balance',coalesce(v_balance,0),
   'today_earned',v_earned+v_award,'daily_cap',v_settings.daily_coin_cap,'cap_reached',v_earned+v_award>=v_settings.daily_coin_cap);
end; $$;

revoke all on function public.reject_coin_ledger_mutation() from public,anon,authenticated;
revoke all on function public.coin_wallet_snapshot(text),public.coin_award(text,text,text,text,integer) from public,anon,authenticated;
grant execute on function public.coin_wallet_snapshot(text),public.coin_award(text,text,text,text,integer) to service_role;
grant select,insert,update on public.coin_accounts,public.coin_lots,public.coin_daily_earned to service_role;
grant select,insert on public.coin_ledger to service_role;
