-- Audit hardening migration:
-- 1) Require transfer proof URL or transfer reference when approving withdrawals.
-- 2) Enforce per-user voucher redemption limits on Belanjaku orders.

alter table public.withdrawal_requests
  add column if not exists transfer_proof_url text,
  add column if not exists transfer_reference text;

drop function if exists public.review_wallet_withdrawal(uuid,text,text,text,text,text,text);
create or replace function public.review_wallet_withdrawal(
  p_withdrawal_id uuid,
  p_action text,
  p_actor_uid text,
  p_actor_role text,
  p_idempotency_key text,
  p_request_hash text,
  p_reason text default '',
  p_transfer_proof_url text default null,
  p_transfer_reference text default null
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare
  v_request public.withdrawal_requests%rowtype;
  v_account public.accounts%rowtype;
  v_existing public.wallet_admin_audit_logs%rowtype;
  v_target text;
  v_reserved bigint;
  v_proof_url text := nullif(btrim(coalesce(p_transfer_proof_url,'')), '');
  v_proof_ref text := nullif(btrim(coalesce(p_transfer_reference,'')), '');
begin
  if p_action is null or p_action not in ('APPROVE','REJECT')
    or p_actor_uid is null or length(p_actor_uid) not between 1 and 128
    or p_actor_role is null or p_actor_role not in ('finance','super_admin')
    or p_idempotency_key is null or length(p_idempotency_key) not between 16 and 128
    or p_request_hash is null or p_request_hash !~ '^[a-f0-9]{64}$' then
    raise exception 'invalid_withdrawal_review' using errcode='22023';
  end if;
  if p_action='APPROVE' and v_proof_url is null and v_proof_ref is null then
    raise exception 'transfer_proof_required' using errcode='22023';
  end if;
  if v_proof_url is not null and v_proof_url !~* '^https://[^[:space:]]+$' then
    raise exception 'invalid_transfer_proof_url' using errcode='22023';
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
  update public.withdrawal_requests set status=v_target,
    review_note=left(coalesce(p_reason,''),500),
    transfer_proof_url=case when p_action='APPROVE' then left(coalesce(v_proof_url,''),500) else transfer_proof_url end,
    transfer_reference=case when p_action='APPROVE' then left(coalesce(v_proof_ref,''),128) else transfer_reference end,
    reviewed_by=p_actor_uid,reviewed_at=now(),updated_at=now()
    where id=p_withdrawal_id;
  insert into public.wallet_admin_audit_logs(action,actor_uid,actor_role,target_uid,resource_id,
    idempotency_key,request_hash,amount,reason,metadata)
    values('WITHDRAWAL_REVIEW',p_actor_uid,p_actor_role,v_request.user_id,p_withdrawal_id::text,
      p_idempotency_key,p_request_hash,v_request.amount,left(coalesce(p_reason,''),500),
      jsonb_build_object(
        'before_status',v_request.status,
        'status',v_target,
        'action',p_action,
        'transfer_proof_url',v_proof_url,
        'transfer_reference',v_proof_ref
      ));
  return jsonb_build_object('success',true,'request_id',p_withdrawal_id,'status',v_target,
    'refunded',p_action='REJECT','reused',false);
end;
$$;

revoke all on function public.review_wallet_withdrawal(uuid,text,text,text,text,text,text,text,text) from public,anon,authenticated;
grant execute on function public.review_wallet_withdrawal(uuid,text,text,text,text,text,text,text,text) to service_role;

-- 2) Per-user redemption limits for Belanjaku vouchers.
alter table public.belanjaku_vouchers
  add column if not exists per_user_limit integer not null default 1 check (per_user_limit >= 1);

create table if not exists public.belanjaku_voucher_redemptions (
  id uuid primary key default gen_random_uuid(),
  voucher_code text not null references public.belanjaku_vouchers(code),
  user_id text not null,
  order_id text not null,
  created_at timestamptz not null default now(),
  unique(voucher_code, user_id, order_id)
);

create index if not exists belanjaku_voucher_redemptions_user_idx
  on public.belanjaku_voucher_redemptions(voucher_code, user_id);

alter table public.belanjaku_voucher_redemptions enable row level security;
revoke all on public.belanjaku_voucher_redemptions from anon,authenticated;
grant all on public.belanjaku_voucher_redemptions to service_role;

create or replace function public.enforce_belanjaku_voucher_per_user_limit()
returns trigger language plpgsql security definer set search_path=''
as $$
declare
  v_limit integer;
  v_used integer;
begin
  if coalesce(new.voucher_code,'') = '' then
    return new;
  end if;
  select per_user_limit into v_limit
    from public.belanjaku_vouchers
    where code = new.voucher_code
    for update;
  if not found then
    return new;
  end if;
  select count(*)::integer into v_used
    from public.belanjaku_voucher_redemptions
    where voucher_code = new.voucher_code and user_id = new.user_id;
  if v_used >= v_limit then
    raise exception 'belanjaku_voucher_user_limit_reached' using errcode='55000';
  end if;
  insert into public.belanjaku_voucher_redemptions(voucher_code, user_id, order_id)
    values(new.voucher_code, new.user_id, new.id)
    on conflict(voucher_code, user_id, order_id) do nothing;
  return new;
end;
$$;

drop trigger if exists trg_belanjaku_voucher_per_user_limit on public.belanjaku_orders;
create trigger trg_belanjaku_voucher_per_user_limit
after insert on public.belanjaku_orders
for each row execute function public.enforce_belanjaku_voucher_per_user_limit();
