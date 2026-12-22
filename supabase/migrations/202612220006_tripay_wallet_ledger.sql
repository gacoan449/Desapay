-- TriPay paid callbacks credit the Supabase wallet exactly once through the append-only ledger.
create or replace function public.record_payment_callback(
  p_provider_ref text,
  p_event_id text,
  p_status text,
  p_message text,
  p_sn text,
  p_amount bigint
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_tx public.transactions%rowtype;
  v_account public.accounts%rowtype;
  v_claimed_event text;
  v_changed boolean:=false;
  v_wallet_credited boolean:=false;
  v_new_balance bigint;
begin
  if p_provider_ref is null or length(p_provider_ref) not between 1 and 128
    or p_event_id is null or length(p_event_id) not between 1 and 200
    or p_status is null or p_status not in ('PENDING','PROCESSING','SUCCESS','FAILED')
    or p_amount is null or p_amount<=0 then
    raise exception 'invalid_callback_payload' using errcode='22023';
  end if;

  select * into v_tx from public.transactions
    where provider_ref=p_provider_ref for update;
  if not found then return jsonb_build_object('found',false); end if;
  if v_tx.amount<>p_amount then return jsonb_build_object('found',true,'amountMismatch',true); end if;

  if v_tx.status in ('SUCCESS','FAILED') then
    return jsonb_build_object('found',true,'changed',false,'ignoredTerminal',true,
      'userId',v_tx.user_id,'transactionId',v_tx.id,'status',v_tx.status);
  end if;

  if p_status='SUCCESS' then
    select * into v_account from public.accounts where user_id=v_tx.user_id for update;
    if not found then raise exception 'wallet_account_not_found' using errcode='P0002'; end if;
    if v_account.account_status<>'active' then
      raise exception 'wallet_account_not_active' using errcode='42501';
    end if;
    if v_account.ledger_balance>9000000000000000-v_tx.amount then
      raise exception 'wallet_balance_overflow' using errcode='22003';
    end if;
  end if;

  insert into public.provider_callback_events(event_id,provider_ref)
    values(p_event_id,p_provider_ref)
    on conflict(event_id) do nothing returning event_id into v_claimed_event;
  if v_claimed_event is null then
    if exists(select 1 from public.provider_callback_events where event_id=p_event_id and provider_ref<>p_provider_ref) then
      return jsonb_build_object('found',true,'eventCollision',true);
    end if;
    return jsonb_build_object('found',true,'duplicate',true,'userId',v_tx.user_id,
      'transactionId',v_tx.id,'status',v_tx.status);
  end if;

  if p_status='SUCCESS' then
    update public.accounts set ledger_balance=ledger_balance+v_tx.amount,
      version=version+1,updated_at=now()
      where user_id=v_tx.user_id returning ledger_balance into v_new_balance;
    insert into public.wallet_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
      values(v_tx.user_id,v_tx.amount,'TRIPAY_TOPUP','payment_transaction',v_tx.id::text,
        'tripay-topup:'||v_tx.id::text,
        jsonb_build_object('provider_ref',p_provider_ref,'event_id',p_event_id));
    v_wallet_credited:=true;
  end if;

  if v_tx.status='PROCESSING' and p_status='PENDING' then\n    return jsonb_build_object('found',true,'changed',false,'ignoredStatusRegression',true,\n      'userId',v_tx.user_id,'transactionId',v_tx.id,'status',v_tx.status);\n  end if;\n\n  update public.transactions set status=p_status,
    provider_message=nullif(left(coalesce(p_message,''),500),''),
    provider_sn=nullif(left(coalesce(p_sn,''),180),''),
    provider_event_id=p_event_id,updated_at=now()
    where id=v_tx.id;
  v_changed:=true;

  return jsonb_build_object('found',true,'changed',v_changed,'walletCredited',v_wallet_credited,
    'balanceAfter',v_new_balance,'userId',v_tx.user_id,'transactionId',v_tx.id,'status',p_status);
end;
$$;

revoke all on function public.record_payment_callback(text,text,text,text,text,bigint) from public,anon,authenticated;
grant execute on function public.record_payment_callback(text,text,text,text,text,bigint) to service_role;
