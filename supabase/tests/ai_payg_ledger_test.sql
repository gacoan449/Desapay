\set ON_ERROR_STOP on

-- The workflow applies wallet foundation and Sahabat base migrations first.
insert into public.ai_chat_config (id, default_daily_spend_limit_rp)
values (true, 5000)
on conflict (id) do update set default_daily_spend_limit_rp = 5000;

insert into public.accounts (user_id, ledger_balance, reserved_balance)
values ('ai-payg-user', 10000, 0), ('ai-payg-other', 10000, 0), ('ai-payg-lowbalance', 50, 0)
on conflict (user_id) do update
set ledger_balance = excluded.ledger_balance,
    reserved_balance = excluded.reserved_balance;

insert into public.ai_user_preferences (user_id, daily_spend_limit_rp)
values ('ai-payg-user', 5000)
on conflict (user_id) do update set daily_spend_limit_rp = excluded.daily_spend_limit_rp;

do $$
declare
  v jsonb;
  v_ledger bigint;
  v_reserved bigint;
begin
  v := public.hold_ai_usage('ai-payg-lowbalance', 'req-low-0001', 100, 'hemat', 'gemini-3.1-flash-lite', false, '{}'::jsonb);
  if v->>'ok' <> 'false' or v->>'error' <> 'insufficient_balance' then
    raise exception 'insufficient balance was not rejected: %', v;
  end if;
  select ledger_balance, reserved_balance into v_ledger, v_reserved
  from public.accounts where user_id = 'ai-payg-lowbalance';
  if v_ledger <> 50 or v_reserved <> 0 then
    raise exception 'insufficient balance changed wallet: ledger %, reserved %', v_ledger, v_reserved;
  end if;

  v := public.hold_ai_usage('ai-payg-user', 'req-one-0001', 1000, 'hemat', 'gemini-3.1-flash-lite', false, '{}'::jsonb);
  if v->>'ok' <> 'true' then raise exception 'first hold failed: %', v; end if;

  v := public.hold_ai_usage('ai-payg-user', 'req-one-0001', 1000, 'hemat', 'gemini-3.1-flash-lite', false, '{}'::jsonb);
  if v->>'ok' <> 'true' or v->>'status' <> 'held' then
    raise exception 'duplicate hold was not idempotent: %', v;
  end if;

  v := public.hold_ai_usage('ai-payg-user', 'req-one-0001', 900, 'hemat', 'gemini-3.1-flash-lite', false, '{}'::jsonb);
  if v->>'ok' <> 'false' or v->>'error' <> 'ai_idempotency_conflict' then
    raise exception 'changed billing payload was not rejected: %', v;
  end if;

  select ledger_balance, reserved_balance into v_ledger, v_reserved
  from public.accounts where user_id = 'ai-payg-user';
  if v_ledger <> 10000 or v_reserved <> 1000 then
    raise exception 'duplicate hold changed reservation unexpectedly: ledger %, reserved %', v_ledger, v_reserved;
  end if;

  v := public.settle_ai_usage('ai-payg-user', 'req-one-0001', 1200, 100, 200, 'metered', '{}'::jsonb);
  if v->>'ok' <> 'false' or v->>'error' <> 'ai_charge_exceeds_hold' then
    raise exception 'settlement above hold was not rejected: %', v;
  end if;

  select ledger_balance, reserved_balance into v_ledger, v_reserved
  from public.accounts where user_id = 'ai-payg-user';
  if v_ledger <> 10000 or v_reserved <> 1000 then
    raise exception 'rejected settlement changed balances: ledger %, reserved %', v_ledger, v_reserved;
  end if;

  v := public.settle_ai_usage('ai-payg-user', 'req-one-0001', 600, 100, 200, 'metered', '{}'::jsonb);
  if v->>'ok' <> 'true' or v->>'amount_rp' <> '600' then
    raise exception 'valid settlement failed: %', v;
  end if;

  -- A charge settled today still counts today even if its original hold was created yesterday.
  update public.ai_usage_ledger
    set created_at = now() - interval '1 day'
    where ref_id = 'req-one-0001' and user_id = 'ai-payg-user';

  select ledger_balance, reserved_balance into v_ledger, v_reserved
  from public.accounts where user_id = 'ai-payg-user';
  if v_ledger <> 9400 or v_reserved <> 0 then
    raise exception 'valid settlement balances incorrect: ledger %, reserved %', v_ledger, v_reserved;
  end if;
  if (select count(*) from public.wallet_ledger
      where idempotency_key = 'ai_usage:ai-payg-user:req-one-0001'
        and amount = -600 and entry_type = 'ai_chat_charge') <> 1 then
    raise exception 'AI charge was not recorded exactly once in the Rupiah wallet ledger';
  end if;

  v := public.hold_ai_usage('ai-payg-user', 'req-two-0002', 4500, 'pro', 'gemini-2.5-flash', true, '{}'::jsonb);
  if v->>'ok' <> 'false' or v->>'error' <> 'daily_spend_limit_exceeded' then
    raise exception 'daily spend cap ignored settled usage: %', v;
  end if;

  v := public.hold_ai_usage('ai-payg-user', 'req-failed-settle-0006', 100, 'hemat', 'gemini-3.1-flash-lite', false, '{}'::jsonb);
  if v->>'ok' <> 'true' then raise exception 'failed-settlement hold failed: %', v; end if;
  v := public.settle_ai_usage('ai-payg-user', 'req-failed-settle-0006', 101, 10, 10, 'metered', '{}'::jsonb);
  if v->>'ok' <> 'false' or v->>'error' <> 'ai_charge_exceeds_hold' then
    raise exception 'over-hold settlement was not rejected: %', v;
  end if;
  v := public.refund_ai_usage('ai-payg-user', 'req-failed-settle-0006', 'settlement_failed_test');
  if v->>'ok' <> 'true' or v->>'status' <> 'refunded' then
    raise exception 'refund after failed settlement failed: %', v;
  end if;

  v := public.hold_ai_usage('ai-payg-user', 'req-three-0003', 100, 'hemat', 'gemini-3.1-flash-lite', false, '{}'::jsonb);
  if v->>'ok' <> 'true' then raise exception 'refund hold failed: %', v; end if;
  update public.ai_usage_ledger
    set created_at = now() - interval '1 day'
    where ref_id = 'req-three-0003' and user_id = 'ai-payg-user';
  v := public.hold_ai_usage('ai-payg-user', 'req-five-0005', 4400, 'pro', 'gemini-2.5-flash', true, '{}'::jsonb);
  if v->>'ok' <> 'false' or v->>'error' <> 'daily_spend_limit_exceeded' then
    raise exception 'overnight held reservation was not counted: %', v;
  end if;
  v := public.refund_ai_usage('ai-payg-user', 'req-three-0003', 'test_refund');
  if v->>'ok' <> 'true' or v->>'status' <> 'refunded' then
    raise exception 'refund failed: %', v;
  end if;

  update public.ai_user_preferences set daily_spend_limit_rp = 0 where user_id = 'ai-payg-user';
  v := public.hold_ai_usage('ai-payg-user', 'req-four-0004', 1, 'hemat', 'gemini-3.1-flash-lite', false, '{}'::jsonb);
  if v->>'ok' <> 'false' or v->>'error' <> 'daily_spend_limit_exceeded' then
    raise exception 'zero daily spend limit did not block paid hold: %', v;
  end if;

  -- The same opaque reference is independent across users.
  v := public.hold_ai_usage('ai-payg-other', 'req-one-0001', 100, 'hemat', 'gemini-3.1-flash-lite', false, '{}'::jsonb);
  if v->>'ok' <> 'true' then raise exception 'reference id leaked across users: %', v; end if;
end $$;

do $$
begin
  if not has_table_privilege('service_role', 'public.accounts', 'SELECT')
     or not has_table_privilege('service_role', 'public.accounts', 'UPDATE')
     or not has_table_privilege('service_role', 'public.ai_user_preferences', 'INSERT')
     or not has_table_privilege('service_role', 'public.ai_usage_ledger', 'UPDATE')
     or not has_table_privilege('service_role', 'public.wallet_ledger', 'INSERT') then
    raise exception 'service_role is missing required AI billing table privileges';
  end if;

  if has_table_privilege('anon', 'public.ai_usage_ledger', 'INSERT')
     or has_table_privilege('anon', 'public.ai_usage_ledger', 'UPDATE')
     or has_table_privilege('authenticated', 'public.ai_usage_ledger', 'INSERT')
     or has_table_privilege('authenticated', 'public.ai_usage_ledger', 'UPDATE')
     or has_table_privilege('anon', 'public.wallet_ledger', 'INSERT')
     or has_table_privilege('authenticated', 'public.wallet_ledger', 'INSERT')
     or has_table_privilege('authenticated', 'public.accounts', 'UPDATE') then
    raise exception 'client roles have unexpected direct wallet or AI ledger write privileges';
  end if;

  if has_function_privilege('anon', 'public.hold_ai_usage(text,text,bigint,text,text,boolean,jsonb)', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.hold_ai_usage(text,text,bigint,text,text,boolean,jsonb)', 'EXECUTE')
     or not has_function_privilege('service_role', 'public.hold_ai_usage(text,text,bigint,text,text,boolean,jsonb)', 'EXECUTE')
     or has_function_privilege('anon', 'public.settle_ai_usage(text,text,bigint,integer,integer,text,jsonb)', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.settle_ai_usage(text,text,bigint,integer,integer,text,jsonb)', 'EXECUTE')
     or not has_function_privilege('service_role', 'public.settle_ai_usage(text,text,bigint,integer,integer,text,jsonb)', 'EXECUTE')
     or has_function_privilege('anon', 'public.refund_ai_usage(text,text,text)', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.refund_ai_usage(text,text,text)', 'EXECUTE')
     or not has_function_privilege('service_role', 'public.refund_ai_usage(text,text,text)', 'EXECUTE') then
    raise exception 'AI PAYG RPC privileges are not service_role-only';
  end if;
end $$;

-- Verify Firebase users can read only their own billing rows.
begin;
set local role authenticated;
select set_config('request.jwt.claims',
  '{"iss":"https://securetoken.google.com/desapay-9918f","aud":"desapay-9918f","sub":"ai-payg-user"}', true);
do $$
begin
  if (select count(*) from public.ai_usage_ledger) <> 3 then
    raise exception 'Firebase user can read an unexpected number of own AI ledger rows';
  end if;
end $$;
rollback;

select 'AI PAYG ledger integration tests passed' as result;
