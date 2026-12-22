-- Finance-only wallet adjustment and withdrawal review, all inside the ledger transaction.
create table if not exists public.wallet_admin_audit_logs (
  id uuid primary key default gen_random_uuid(),
  action text not null,
  actor_uid text not null,
  actor_role text not null,
  target_uid text not null,
  resource_id text not null,
  idempotency_key text not null,
  request_hash text not null check (request_hash ~ '^[a-f0-9]{64}$'),
  amount bigint,
  before_balance bigint,
  after_balance bigint,
  reason text not null default '',
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  unique(action,actor_uid,idempotency_key)
);
alter table public.wallet_admin_audit_logs enable row level security;
revoke all on public.wallet_admin_audit_logs from anon,authenticated;
grant all on public.wallet_admin_audit_logs to service_role;

create or replace function public.adjust_wallet_balance(
  p_actor_uid text,p_actor_role text,p_user_id text,p_amount bigint,
  p_reason text,p_idempotency_key text,p_request_hash text
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_account public.accounts%rowtype; v_existing public.wallet_admin_audit_logs%rowtype;
  v_before bigint; v_after bigint; v_ledger_id bigint; v_audit public.wallet_admin_audit_logs%rowtype;
begin
  if p_actor_uid is null or length(p_actor_uid) not between 1 and 128
    or p_actor_role is null or p_actor_role not in ('finance','super_admin')
    or p_user_id is null or length(p_user_id) not between 1 and 128
    or p_amount is null or p_amount=0 or abs(p_amount)>100000000
    or p_reason is null or length(btrim(p_reason)) not between 1 and 500
    or p_idempotency_key is null or length(p_idempotency_key) not between 16 and 128
    or p_request_hash is null or p_request_hash !~ '^[a-f0-9]{64}$' then
    raise exception 'invalid_wallet_adjustment' using errcode='22023';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_actor_uid||':'||p_idempotency_key,0));
  select * into v_existing from public.wallet_admin_audit_logs
    where action='ADMIN_BALANCE_ADJUSTMENT' and actor_uid=p_actor_uid and idempotency_key=p_idempotency_key;
  if found then
    if v_existing.request_hash<>p_request_hash then raise exception 'idempotency_conflict' using errcode='23505'; end if;
    return jsonb_build_object('success',true,'uid',v_existing.target_uid,'before',v_existing.before_balance,
      'after',v_existing.after_balance,'amount',v_existing.amount,'ledgerId',v_existing.resource_id,'reused',true);
  end if;
  select * into v_account from public.accounts where user_id=p_user_id for update;
  if not found then raise exception 'wallet_account_not_found' using errcode='P0002'; end if;
  if v_account.account_status<>'active' then raise exception 'wallet_account_not_active' using errcode='42501'; end if;
  v_before:=v_account.ledger_balance;
  v_after:=v_before+p_amount;
  if v_after<0 then raise exception 'negative_wallet_balance' using errcode='22003'; end if;
  if v_after<v_account.reserved_balance then raise exception 'adjustment_below_reserved_balance' using errcode='22003'; end if;
  if v_after>9000000000000000 then raise exception 'wallet_balance_overflow' using errcode='22003'; end if;
  update public.accounts set ledger_balance=v_after,version=version+1,updated_at=now() where user_id=p_user_id;
  insert into public.wallet_ledger(user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata)
    values(p_user_id,p_amount,'ADMIN_ADJUSTMENT','admin_adjustment',p_idempotency_key,
      'admin-adjust:'||p_actor_uid||':'||p_idempotency_key,
      jsonb_build_object('actor_uid',p_actor_uid,'actor_role',p_actor_role,'reason',left(p_reason,500)))
    returning entry_id into v_ledger_id;
  insert into public.wallet_admin_audit_logs(action,actor_uid,actor_role,target_uid,resource_id,idempotency_key,
    request_hash,amount,before_balance,after_balance,reason)
    values('ADMIN_BALANCE_ADJUSTMENT',p_actor_uid,p_actor_role,p_user_id,v_ledger_id::text,
      p_idempotency_key,p_request_hash,p_amount,v_before,v_after,left(p_reason,500))
    returning * into v_audit;
  return jsonb_build_object('success',true,'uid',p_user_id,'before',v_before,'after',v_after,
    'amount',p_amount,'ledgerId',v_ledger_id,'reused',false);
end;
$$;

create or replace function public.review_wallet_withdrawal(
  p_withdrawal_id uuid,p_action text,p_actor_uid text,p_actor_role text,
  p_idempotency_key text,p_request_hash text,p_reason text default ''
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_request public.withdrawal_requests%rowtype; v_account public.accounts%rowtype;
  v_existing public.wallet_admin_audit_logs%rowtype; v_target text; v_reserved bigint;
begin
  if p_action is null or p_action not in ('APPROVE','REJECT')
    or p_actor_uid is null or length(p_actor_uid) not between 1 and 128
    or p_actor_role is null or p_actor_role not in ('finance','super_admin')
    or p_idempotency_key is null or length(p_idempotency_key) not between 16 and 128
    or p_request_hash is null or p_request_hash !~ '^[a-f0-9]{64}$' then
    raise exception 'invalid_withdrawal_review' using errcode='22023';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_actor_uid||':'||p_idempotency_key,0));
  select * into v_existing from public.wallet_admin_audit_logs
    where action='WITHDRAWAL_REVIEW' and actor_uid=p_actor_uid and idempotency_key=p_idempotency_key;
  if found then
    if v_existing.request_hash<>p_request_hash then raise exception 'idempotency_conflict' using errcode='23505'; end if;
    return jsonb_build_object('success',true,'request_id',v_existing.resource_id,
      'status',v_existing.metadata->>'status','refunded',p_action='REJECT','reused',true);
  end if;
  select * into v_request from public.withdrawal_requests where id=p_withdrawal_id for update;
  if not found then raise exception 'withdrawal_not_found' using errcode='P0002'; end if;
  v_target:=case when p_action='APPROVE' then 'APPROVED' else 'REJECTED' end;
  if v_request.status=v_target then
    return jsonb_build_object('success',true,'request_id',p_withdrawal_id,'status',v_target,
      'refunded',p_action='REJECT','reused',true);
  end if;
  if v_request.status<>'REQUESTED' then raise exception 'withdrawal_not_reviewable' using errcode='55000'; end if;
  select * into v_account from public.accounts where user_id=v_request.user_id for update;
  v_reserved:=v_request.amount+v_request.fee_amount;
  if not found or v_account.reserved_balance<v_reserved then
    raise exception 'withdrawal_reservation_inconsistent' using errcode='55000';
  end if;
  if p_action='REJECT' then
    update public.accounts set reserved_balance=reserved_balance-v_reserved,
      version=version+1,updated_at=now() where user_id=v_request.user_id;
  end if;
  update public.withdrawal_requests set status=v_target,review_note=left(coalesce(p_reason,''),500),
    reviewed_by=p_actor_uid,reviewed_at=now(),updated_at=now() where id=p_withdrawal_id;
  insert into public.wallet_admin_audit_logs(action,actor_uid,actor_role,target_uid,resource_id,
    idempotency_key,request_hash,amount,reason,metadata)
    values('WITHDRAWAL_REVIEW',p_actor_uid,p_actor_role,v_request.user_id,p_withdrawal_id::text,
      p_idempotency_key,p_request_hash,v_request.amount,left(coalesce(p_reason,''),500),
      jsonb_build_object('before_status',v_request.status,'status',v_target,'action',p_action));
  return jsonb_build_object('success',true,'request_id',p_withdrawal_id,'status',v_target,
    'refunded',p_action='REJECT','reused',false);
end;
$$;

revoke all on function public.adjust_wallet_balance(text,text,text,bigint,text,text,text) from public,anon,authenticated;
revoke all on function public.review_wallet_withdrawal(uuid,text,text,text,text,text,text) from public,anon,authenticated;
grant execute on function public.adjust_wallet_balance(text,text,text,bigint,text,text,text) to service_role;
grant execute on function public.review_wallet_withdrawal(uuid,text,text,text,text,text,text) to service_role;
