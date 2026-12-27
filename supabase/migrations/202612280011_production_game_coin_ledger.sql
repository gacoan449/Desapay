-- Production game rewards: Postgres is the sole authority for coin balance,
-- per-game daily limits, global daily caps, expiry lots and idempotent awards.
create table if not exists public.coin_game_daily_usage (
  user_id text not null check (length(user_id) between 1 and 128),
  game_id text not null check (length(game_id) between 2 and 80),
  played_on date not null,
  play_count integer not null default 0 check (play_count >= 0),
  updated_at timestamptz not null default now(),
  primary key (user_id, game_id, played_on)
);

create table if not exists public.coin_game_action_requests (
  user_id text not null check (length(user_id) between 1 and 128),
  request_id text not null check (length(request_id) between 16 and 100),
  game_id text not null,
  source text not null check (source in ('GAME','CHECKIN')),
  awarded integer not null check (awarded >= 0),
  balance_after bigint not null check (balance_after >= 0),
  today_earned integer not null check (today_earned >= 0),
  daily_cap integer not null check (daily_cap >= 0),
  daily_used integer not null check (daily_used > 0),
  daily_limit integer not null check (daily_limit > 0),
  fish text,
  created_at timestamptz not null default now(),
  primary key (user_id, request_id)
);

alter table public.coin_game_daily_usage enable row level security;
alter table public.coin_game_action_requests enable row level security;
revoke all on public.coin_game_daily_usage, public.coin_game_action_requests from public, anon, authenticated;
grant select, insert, update on public.coin_game_daily_usage, public.coin_game_action_requests to service_role;

create or replace function public.coin_game_award(
  p_user_id text,
  p_game_id text,
  p_source text,
  p_request_id text,
  p_daily_limit integer,
  p_multiplier numeric default 1,
  p_fish text default null
) returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  v_today date := (now() at time zone 'Asia/Jakarta')::date;
  v_settings public.coin_economy_settings%rowtype;
  v_usage public.coin_game_daily_usage%rowtype;
  v_old public.coin_game_action_requests%rowtype;
  v_base integer;
  v_requested integer;
  v_awarded integer;
  v_balance bigint;
  v_today_earned integer;
  v_limit integer;
  v_snapshot jsonb;
begin
  if p_user_id is null or length(p_user_id) not between 1 and 128
    or p_game_id is null or length(p_game_id) not between 2 and 80
    or p_source is null or p_source not in ('GAME','CHECKIN')
    or p_request_id is null or length(p_request_id) not between 16 and 100
    or p_daily_limit is null or p_daily_limit not between 1 and 500
    or p_multiplier is null or p_multiplier < 1 or p_multiplier > 10 then
    raise exception 'invalid_game_award' using errcode='22023';
  end if;
  if p_source='CHECKIN' and (p_game_id<>'daily_checkin' or p_daily_limit<>1 or p_multiplier<>1) then
    raise exception 'invalid_checkin' using errcode='22023';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('game:'||p_user_id||':'||p_game_id||':'||v_today::text,0)
  );
  select * into v_old from public.coin_game_action_requests
    where user_id=p_user_id and request_id=p_request_id;
  if found then
    if v_old.game_id<>p_game_id or v_old.source<>p_source then
      raise exception 'game_request_id_conflict' using errcode='23505';
    end if;
    v_snapshot := public.coin_wallet_snapshot(p_user_id);
    select balance into v_balance from public.coin_accounts where user_id=p_user_id;
    select coalesce(earned_amount,0) into v_today_earned from public.coin_daily_earned
      where user_id=p_user_id and earned_on=v_today;
    return jsonb_build_object(
      'ok',true,'reused',true,'awarded',v_old.awarded,'balance',coalesce(v_balance,0),
      'today_earned',coalesce(v_today_earned,0),'daily_cap',v_old.daily_cap,
      'daily_used',v_old.daily_used,'daily_limit',v_old.daily_limit,'fish',v_old.fish
    );
  end if;

  -- This locks the coin account and posts any due lot expirations before awarding.
  v_snapshot := public.coin_wallet_snapshot(p_user_id);
  select * into v_settings from public.coin_economy_settings where singleton=true;
  if not found then raise exception 'coin_economy_not_configured' using errcode='55000'; end if;

  insert into public.coin_game_daily_usage(user_id,game_id,played_on)
    values(p_user_id,p_game_id,v_today) on conflict do nothing;
  select * into v_usage from public.coin_game_daily_usage
    where user_id=p_user_id and game_id=p_game_id and played_on=v_today for update;
  v_limit := p_daily_limit;
  if v_usage.play_count >= v_limit then
    raise exception 'daily_limit_reached' using errcode='P0001';
  end if;

  insert into public.coin_daily_earned(user_id,earned_on)
    values(p_user_id,v_today) on conflict do nothing;
  select earned_amount into v_today_earned from public.coin_daily_earned
    where user_id=p_user_id and earned_on=v_today for update;

  v_base := floor(random() * (v_settings.random_coin_max-v_settings.random_coin_min+1))::integer
    + v_settings.random_coin_min;
  v_requested := least(5000,round(v_base*p_multiplier)::integer);
  v_awarded := greatest(0,least(v_requested,v_settings.daily_coin_cap-v_today_earned));

  if v_awarded>0 then
    update public.coin_accounts set balance=balance+v_awarded,updated_at=now()
      where user_id=p_user_id returning balance into v_balance;
    insert into public.coin_lots(user_id,source,source_ref,original_amount,remaining_amount,expires_at)
      values(p_user_id,p_source,p_game_id||':'||v_today::text||':'||p_request_id,
        v_awarded,v_awarded,now()+make_interval(days=>v_settings.coin_expiry_days));
    insert into public.coin_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
      values(p_user_id,v_awarded,p_source,'game',p_game_id,
        'game-action:'||p_user_id||':'||p_request_id,
        jsonb_build_object('game_id',p_game_id,'request_id',p_request_id,'multiplier',p_multiplier,'fish',p_fish));
    update public.coin_daily_earned set earned_amount=earned_amount+v_awarded,updated_at=now()
      where user_id=p_user_id and earned_on=v_today
      returning earned_amount into v_today_earned;
  else
    select balance into v_balance from public.coin_accounts where user_id=p_user_id;
  end if;

  update public.coin_game_daily_usage set play_count=play_count+1,updated_at=now()
    where user_id=p_user_id and game_id=p_game_id and played_on=v_today
    returning play_count into v_usage.play_count;

  insert into public.coin_game_action_requests(
    user_id,request_id,game_id,source,awarded,balance_after,today_earned,daily_cap,
    daily_used,daily_limit,fish
  ) values (
    p_user_id,p_request_id,p_game_id,p_source,v_awarded,coalesce(v_balance,0),
    coalesce(v_today_earned,0),v_settings.daily_coin_cap,v_usage.play_count,v_limit,p_fish
  );

  return jsonb_build_object(
    'ok',true,'reused',false,'awarded',v_awarded,'balance',coalesce(v_balance,0),
    'today_earned',coalesce(v_today_earned,0),'daily_cap',v_settings.daily_coin_cap,
    'daily_used',v_usage.play_count,'daily_limit',v_limit,
    'cap_reached',coalesce(v_today_earned,0)>=v_settings.daily_coin_cap,'fish',p_fish,
    'coin_to_idr_rate',v_settings.coin_to_idr_rate,
    'max_coin_usage_percent',v_settings.max_coin_usage_percent,
    'coin_expiry_days',v_settings.coin_expiry_days
  );
end;
$$;

revoke all on function public.coin_game_award(text,text,text,text,integer,numeric,text) from public,anon,authenticated;
grant execute on function public.coin_game_award(text,text,text,text,integer,numeric,text) to service_role;
