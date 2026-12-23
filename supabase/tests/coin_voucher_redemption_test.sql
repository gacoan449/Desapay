begin;

do $$
declare
  r jsonb;
  retry jsonb;
  rejected jsonb;
  v_redemption uuid;
  v_balance bigint;
  v_ledger bigint;
  v_first bigint;
  v_second bigint;
begin
  insert into public.coin_accounts(user_id,balance)
    values('voucher-test-user',120),('voucher-empty-user',0)
    on conflict(user_id) do update set balance=excluded.balance;
  insert into public.coin_lots(user_id,source,source_ref,original_amount,remaining_amount,expires_at)
    values
      ('voucher-test-user','GAME','voucher-test-lot-early',40,40,now()+interval '1 day'),
      ('voucher-test-user','GAME','voucher-test-lot-late',80,80,now()+interval '10 days')
    on conflict(user_id,source,source_ref) do update
      set original_amount=excluded.original_amount,
          remaining_amount=excluded.remaining_amount,expires_at=excluded.expires_at;
  insert into public.coin_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
    values('voucher-test-user',120,'ADJUSTMENT','test','voucher-seed','voucher-test-seed-000001','{}'::jsonb)
    on conflict(idempotency_key) do nothing;
  perform public.coin_upsert_voucher_catalog(
    'test-voucher-60','Voucher Test 60','Synthetic integration test',60,true
  );

  r:=public.coin_request_voucher('voucher-test-user','test-voucher-60','voucher-request-000001');
  retry:=public.coin_request_voucher('voucher-test-user','test-voucher-60','voucher-request-000001');
  if (r->>'success')::boolean is not true or (retry->>'reused')::boolean is not true then
    raise exception 'voucher_request_idempotency_failed: %, %',r,retry;
  end if;
  if (select count(*) from public.coin_voucher_redemptions
      where user_id='voucher-test-user' and request_id='voucher-request-000001')<>1 then
    raise exception 'duplicate_voucher_redemption_row';
  end if;

  select lot_id into v_first from public.coin_lots
    where user_id='voucher-test-user' and source_ref='voucher-test-lot-early';
  select lot_id into v_second from public.coin_lots
    where user_id='voucher-test-user' and source_ref='voucher-test-lot-late';
  if (select remaining_amount from public.coin_lots where lot_id=v_first)<>0
    or (select remaining_amount from public.coin_lots where lot_id=v_second)<>60 then
    raise exception 'voucher_fifo_allocation_failed';
  end if;

  v_redemption:=(r->>'redemption_id')::uuid;
  rejected:=public.coin_process_voucher_redemption(
    v_redemption,'REJECT','synthetic-admin','voucher-admin-action-000001',
    null,'synthetic rejection'
  );
  if (rejected->>'status')<>'REJECTED'
    or (rejected->>'refunded_coins')::bigint<>60 then
    raise exception 'voucher_rejection_refund_failed: %',rejected;
  end if;
  perform public.coin_process_voucher_redemption(
    v_redemption,'REJECT','synthetic-admin','voucher-admin-action-000001',
    null,'synthetic rejection'
  );
  begin
    perform public.coin_refund_voucher(v_redemption,'voucher-refund-different-key-0001','retry attack');
    raise exception 'voucher_refund_with_new_key_was_accepted';
  exception when sqlstate '55000' then null; end;

  select balance into v_balance from public.coin_accounts where user_id='voucher-test-user';
  select coalesce(sum(amount),0) into v_ledger from public.coin_ledger where user_id='voucher-test-user';
  if v_balance<>120 or v_ledger<>120 then
    raise exception 'voucher_refund_double_spend_or_ledger_mismatch: balance %, ledger %',v_balance,v_ledger;
  end if;

  perform public.coin_upsert_voucher_catalog(
    'test-voucher-30','Voucher Test 30','Synthetic cancellation test',30,true
  );
  r:=public.coin_request_voucher('voucher-test-user','test-voucher-30','voucher-request-000003');
  v_redemption:=(r->>'redemption_id')::uuid;
  perform public.coin_cancel_voucher_redemption(
    'voucher-test-user',v_redemption,'voucher-cancel-action-000001'
  );
  perform public.coin_cancel_voucher_redemption(
    'voucher-test-user',v_redemption,'voucher-cancel-action-000001'
  );
  select balance into v_balance from public.coin_accounts where user_id='voucher-test-user';
  if v_balance<>120 then raise exception 'user_cancel_refund_failed_or_doubled: %',v_balance; end if;

  perform public.coin_upsert_voucher_catalog(
    'test-voucher-20','Voucher Test 20','Synthetic fulfilment test',20,true
  );
  r:=public.coin_request_voucher('voucher-test-user','test-voucher-20','voucher-request-000004');
  v_redemption:=(r->>'redemption_id')::uuid;
  perform public.coin_process_voucher_redemption(
    v_redemption,'FULFILL','synthetic-admin','voucher-admin-action-000002',
    'TEST-VOUCHER-CODE',''
  );
  if (select status from public.coin_voucher_redemptions where redemption_id=v_redemption)<>'FULFILLED'
    or (select voucher_code from public.coin_voucher_redemptions where redemption_id=v_redemption)<>'TEST-VOUCHER-CODE' then
    raise exception 'voucher_fulfilment_failed';
  end if;
  select balance into v_balance from public.coin_accounts where user_id='voucher-test-user';
  if v_balance<>100 then raise exception 'fulfilled_voucher_coin_debit_missing: %',v_balance; end if;

  begin
    perform public.coin_request_voucher('voucher-empty-user','test-voucher-60','voucher-request-000002');
    raise exception 'expected_insufficient_coins';
  exception when sqlstate '22003' then null; end;

  if has_function_privilege('anon','public.coin_request_voucher(text,text,text)','EXECUTE')
    or has_function_privilege('authenticated','public.coin_request_voucher(text,text,text)','EXECUTE')
    or not has_function_privilege('service_role','public.coin_request_voucher(text,text,text)','EXECUTE')
    or has_function_privilege('anon','public.coin_process_voucher_redemption(uuid,text,text,text,text,text)','EXECUTE')
    or has_function_privilege('authenticated','public.coin_process_voucher_redemption(uuid,text,text,text,text,text)','EXECUTE')
    or not has_function_privilege('service_role','public.coin_process_voucher_redemption(uuid,text,text,text,text,text)','EXECUTE') then
    raise exception 'voucher_rpc_execute_privileges_invalid';
  end if;
end;
$$;

rollback;
