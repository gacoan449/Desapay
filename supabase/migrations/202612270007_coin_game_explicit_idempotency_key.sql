-- Explicit idempotency-key contract for PostgreSQL-backed game rewards.
-- The legacy coin_game_award(request_id) RPC remains available for old clients.
create or replace function public.coin_game_award_idempotent(
  p_user_id text,
  p_game_id text,
  p_source text,
  p_idempotency_key text,
  p_daily_limit integer,
  p_multiplier numeric default 1,
  p_fish text default null
) returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if p_idempotency_key is null
    or length(p_idempotency_key) not between 16 and 100
    or p_idempotency_key !~ '^[A-Za-z0-9_-]+$' then
    raise exception 'invalid_game_award_idempotency_key' using errcode = '22023';
  end if;

  return public.coin_game_award(
    p_user_id,
    p_game_id,
    p_source,
    p_idempotency_key,
    p_daily_limit,
    p_multiplier,
    p_fish
  );
end;
$$;

revoke all on function public.coin_game_award_idempotent(text,text,text,text,integer,numeric,text)
  from public, anon, authenticated;
grant execute on function public.coin_game_award_idempotent(text,text,text,text,integer,numeric,text)
  to service_role;
