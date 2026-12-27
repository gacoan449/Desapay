-- Trusted order settlement for voucher lifecycle.
-- The caller cannot supply a success/failure outcome: PostgreSQL reads the authoritative
-- PPOB or Belanjaku order row and performs the voucher transition in this transaction.

alter table public.voucher_release_authorizations
  drop constraint if exists voucher_release_authorizations_failure_reason_check;
alter table public.voucher_release_authorizations
  add constraint voucher_release_authorizations_failure_reason_check
  check (failure_reason in (
    'PROVIDER_FAILED', 'ORDER_CANCELLED_BY_ADMIN', 'PAYMENT_REVERSED', 'ORDER_NOT_COMMITTED'
  ));

create or replace function public.settle_voucher_for_order(
  p_category text,
  p_order_ref text,
  p_idempotency_key text,
  p_user_id text default null,
  p_allow_missing boolean default false
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_category text := upper(btrim(coalesce(p_category, '')));
  v_uid text := nullif(btrim(coalesce(p_user_id, '')), '');
  v_status text;
  v_failure_reason text;
  v_failure_reference text;
  v_uv public.user_vouchers%rowtype;
  v_voucher public.vouchers%rowtype;
  v_event public.voucher_events%rowtype;
  v_authorization public.voucher_release_authorizations%rowtype;
  v_next_status text;
  v_event_type text;
begin
  if v_category not in ('PPOB', 'BELANJAKU')
     or p_order_ref is null or btrim(p_order_ref) = ''
     or p_idempotency_key is null or length(btrim(p_idempotency_key)) < 16 then
    return jsonb_build_object('ok', false, 'error_code', 'INVALID_SETTLEMENT_INPUT', 'http_status', 400);
  end if;

  if v_category = 'PPOB' then
    select t.user_id, t.status into v_uid, v_status
      from public.wallet_provider_transactions t
      where t.ref_id = p_order_ref and (v_uid is null or t.user_id = v_uid)
      for update;
  else
    select o.user_id, o.status into v_uid, v_status
      from public.belanjaku_orders o
      where o.id = p_order_ref and (v_uid is null or o.user_id = v_uid)
      for update;
  end if;

  if v_status is null then
    if not p_allow_missing or v_uid is null then
      return jsonb_build_object('ok', true, 'settled', false, 'reason', 'ORDER_NOT_TERMINAL_OR_NOT_FOUND');
    end if;
    v_failure_reason := 'ORDER_NOT_COMMITTED';
    v_failure_reference := v_category || ':not-committed:' || p_order_ref;
  elsif v_category = 'PPOB' and v_status = 'SUCCEEDED' then
    v_event_type := 'REDEEM';
  elsif v_category = 'PPOB' and v_status in ('FAILED', 'REVERSED') then
    v_failure_reason := case when v_status = 'REVERSED' then 'PAYMENT_REVERSED' else 'PROVIDER_FAILED' end;
    v_failure_reference := 'PPOB:' || v_status || ':' || p_order_ref;
  elsif v_category = 'BELANJAKU' and v_status <> 'CANCELLED' then
    v_event_type := 'REDEEM';
  elsif v_category = 'BELANJAKU' and v_status = 'CANCELLED' then
    v_failure_reason := 'ORDER_CANCELLED_BY_ADMIN';
    v_failure_reference := 'BELANJAKU:CANCELLED:' || p_order_ref;
  else
    return jsonb_build_object('ok', true, 'settled', false, 'reason', 'ORDER_NOT_TERMINAL');
  end if;

  select * into v_uv from public.user_vouchers
    where user_id = v_uid and order_ref = p_order_ref
    for update;
  if not found then
    return jsonb_build_object('ok', true, 'settled', false, 'reason', 'NO_VOUCHER_BOUND_TO_ORDER');
  end if;

  select * into v_event from public.voucher_events where idempotency_key = p_idempotency_key;
  if found then
    if v_event.user_id = v_uid and v_event.user_voucher_id = v_uv.id
       and v_event.order_ref = p_order_ref
       and ((v_event_type = 'REDEEM' and v_event.event_type = 'REDEEM')
         or (v_failure_reason is not null and v_event.event_type = 'RELEASE')) then
      return jsonb_build_object('ok', true, 'settled', true, 'idempotent', true,
        'user_voucher_id', v_uv.id, 'status', v_uv.status);
    end if;
    return jsonb_build_object('ok', false, 'error_code', 'IDEMPOTENCY_KEY_REUSED', 'http_status', 409);
  end if;

  select * into v_voucher from public.vouchers where id = v_uv.voucher_id;
  if not found then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_NOT_FOUND', 'http_status', 404);
  end if;

  if v_event_type = 'REDEEM' then
    if v_uv.status = 'REDEEMED' then
      return jsonb_build_object('ok', true, 'settled', true, 'idempotent', true,
        'user_voucher_id', v_uv.id, 'status', 'REDEEMED');
    end if;
    if v_uv.status <> 'LOCKED' then
      return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_NOT_LOCKED_FOR_ORDER', 'http_status', 409);
    end if;
    update public.user_vouchers set status = 'REDEEMED', redeemed_at = now(), updated_at = now()
      where id = v_uv.id and status = 'LOCKED' and order_ref = p_order_ref;
    if not found then raise exception 'voucher state changed during trusted settlement'; end if;
    insert into public.voucher_events(
      user_voucher_id, voucher_id, event_type, idempotency_key, order_ref, user_id, metadata
    ) values (
      v_uv.id, v_uv.voucher_id, 'REDEEM', p_idempotency_key, p_order_ref, v_uid,
      jsonb_build_object('source', v_category, 'verified_order_status', v_status)
    );
    return jsonb_build_object('ok', true, 'settled', true,
      'user_voucher_id', v_uv.id, 'status', 'REDEEMED');
  end if;

  if v_uv.status not in ('LOCKED', 'REDEEMED') then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_NOT_RELEASABLE', 'http_status', 409);
  end if;

  insert into public.voucher_release_authorizations(
    user_voucher_id, user_id, order_ref, failure_reference, failure_reason, authorized_by
  ) values (
    v_uv.id, v_uid, p_order_ref, v_failure_reference, v_failure_reason, 'settle_voucher_for_order'
  ) on conflict (user_voucher_id, order_ref, failure_reference) do update
    set consumed_at = null
    where public.voucher_release_authorizations.consumed_at is null
    returning * into v_authorization;

  if v_authorization.id is null then
    return jsonb_build_object('ok', false, 'error_code', 'RELEASE_AUTHORIZATION_ALREADY_CONSUMED', 'http_status', 409);
  end if;

  -- release_voucher_atomic consumes the authorization and appends the RELEASE event
  -- in this same PostgreSQL transaction. A REDEEMED voucher is releasable only here,
  -- after the persisted order row proves a terminal failure/cancellation.
  return public.release_voucher_atomic(
    v_uid, v_uv.id, p_order_ref, p_idempotency_key
  );
end;
$$;

revoke all on function public.settle_voucher_for_order(text, text, text, text, boolean) from public, anon, authenticated;
grant execute on function public.settle_voucher_for_order(text, text, text, text, boolean) to service_role;
