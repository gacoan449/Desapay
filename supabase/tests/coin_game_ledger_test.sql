\\ir ../migrations/202612270007_coin_game_explicit_idempotency_key.sql\n\nbegin;

do $$
declare
  first_result jsonb;
  retry_result jsonb;
  checkin_result jsonb;
  account_balance bigint;
  lots_balance bigint;
  ledger_balance bigint;
begin
  first_result := public.coin_game_award_idempotent(
    'synthetic-game-user','desamart','GAME','synthetic-game-idem-000001',1,1,null
  );
  retry_result := public.coin_game_award_idempotent(
    'synthetic-game-user','desamart','GAME','synthetic-game-idem-000001',1,1,null
  );

  if coalesce((first_result->>'awarded')::integer,-1) not between 0 and 5 then
    raise exception 'award_out_of_expected_range: %', first_result;
  end if;
  if (retry_result->>'reused')::boolean is not true
    or (retry_result->>'awarded')::integer<>(first_result->>'awarded')::integer then
    raise exception 'idempotent_retry_failed: %', retry_result;
  end if;

  begin
    perform public.coin_game_award(
      'synthetic-game-user','desamart','GAME','synthetic-request-000002',1,1,null
    );
    raise exception 'expected_daily_limit_reached';
  exception when others then
    if sqlerrm <> 'daily_limit_reached' then raise; end if;
  end;

  checkin_result := public.coin_game_award(
    'synthetic-game-user','daily_checkin','CHECKIN','synthetic-checkin-000001',1,1,null
  );
  if coalesce((checkin_result->>'daily_used')::integer,0)<>1 then
    raise exception 'checkin_daily_limit_not_recorded: %', checkin_result;
  end if;

  select balance into account_balance from public.coin_accounts
    where user_id='synthetic-game-user';
  select coalesce(sum(remaining_amount),0) into lots_balance from public.coin_lots
    where user_id='synthetic-game-user';
  select coalesce(sum(amount),0) into ledger_balance from public.coin_ledger
    where user_id='synthetic-game-user';

  if account_balance is distinct from lots_balance then
    raise exception 'coin_account_lot_mismatch: account %, lots %',account_balance,lots_balance;
  end if;
  if account_balance is distinct from ledger_balance then
    raise exception 'coin_account_ledger_mismatch: account %, ledger %',account_balance,ledger_balance;
  end if;
  if (select count(*) from public.coin_game_action_requests
      where user_id='synthetic-game-user')<>2 then
    raise exception 'game_action_idempotency_rows_mismatch';
  end if;
  if has_function_privilege('anon',
       'public.coin_game_award_idempotent(text,text,text,text,integer,numeric,text)','EXECUTE')
    or has_function_privilege('authenticated',
       'public.coin_game_award_idempotent(text,text,text,text,integer,numeric,text)','EXECUTE')
    or not has_function_privilege('service_role',
       'public.coin_game_award_idempotent(text,text,text,text,integer,numeric,text)','EXECUTE') then
    raise exception 'game_award_idempotency_rpc_privileges_invalid';
  end if;
end;
$;

rollback;
