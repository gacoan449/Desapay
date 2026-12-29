-- PR-3: Sweeper for orphaned ai_usage_ledger holds left behind if an Edge isolate
-- terminates before settle_ai_usage / refund_ai_usage runs.
-- Reuses the existing atomic refund_ai_usage RPC so accounts/wallet_ledger are
-- never mutated directly outside established ledger logic.

create index if not exists idx_ai_usage_ledger_held_created
  on public.ai_usage_ledger (created_at)
  where status = 'held';

create or replace function public.sweep_stale_ai_usage_holds(
  p_max_age_minutes integer default 15,
  p_limit integer default 100
) returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_cutoff timestamptz := now() - make_interval(mins => greatest(5, least(coalesce(p_max_age_minutes, 15), 1440)));
  v_limit integer := greatest(1, least(coalesce(p_limit, 100), 500));
  v_rec record;
  v_res jsonb;
  v_refunded integer := 0;
  v_skipped integer := 0;
begin
  for v_rec in
    select user_id, ref_id
    from public.ai_usage_ledger
    where status = 'held'
      and created_at < v_cutoff
    order by created_at asc
    limit v_limit
    for update skip locked
  loop
    v_res := public.refund_ai_usage(v_rec.user_id, v_rec.ref_id, 'stale_hold_sweeper');
    if coalesce((v_res ->> 'ok')::boolean, false) then
      v_refunded := v_refunded + 1;
    else
      v_skipped := v_skipped + 1;
    end if;
  end loop;

  return jsonb_build_object(
    'ok', true,
    'cutoff', v_cutoff,
    'refunded', v_refunded,
    'skipped', v_skipped
  );
end;
$$;

revoke all on function public.sweep_stale_ai_usage_holds(integer, integer) from public, anon, authenticated;
grant execute on function public.sweep_stale_ai_usage_holds(integer, integer) to service_role;
