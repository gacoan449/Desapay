-- Fail-closed voucher release authorization.
-- Only a trusted server process may insert a verified failure authorization.

create table if not exists public.voucher_release_authorizations (
  id uuid primary key default gen_random_uuid(),
  user_voucher_id uuid not null references public.user_vouchers(id) on delete cascade,
  user_id text not null,
  order_ref text not null,
  failure_reference text not null,
  failure_reason text not null check (failure_reason in ('PROVIDER_FAILED', 'ORDER_CANCELLED_BY_ADMIN', 'PAYMENT_REVERSED')),
  authorized_by text not null,
  created_at timestamptz not null default now(),
  consumed_at timestamptz,
  unique (user_voucher_id, order_ref, failure_reference)
);

alter table public.voucher_release_authorizations enable row level security;
revoke all on public.voucher_release_authorizations from public, anon, authenticated;
grant select, insert, update on public.voucher_release_authorizations to service_role;

create or replace function public.release_voucher_atomic(
  p_user_id text, p_user_voucher_id uuid, p_order_ref text, p_idempotency_key text
) returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  v_event public.voucher_events%rowtype;
  v_uv public.user_vouchers%rowtype;
  v_voucher public.vouchers%rowtype;
  v_authorization public.voucher_release_authorizations%rowtype;
  v_next_status text;
begin
  if p_user_id is null or btrim(p_user_id) = '' or p_user_voucher_id is null
     or p_order_ref is null or btrim(p_order_ref) = ''
     or p_idempotency_key is null or length(btrim(p_idempotency_key)) < 16 then
    return jsonb_build_object('ok', false, 'error_code', 'INVALID_RELEASE_INPUT', 'http_status', 400);
  end if;

  select * into v_event from public.voucher_events where idempotency_key = p_idempotency_key;
  if found then
    if v_event.event_type = 'RELEASE'
       and v_event.user_voucher_id = p_user_voucher_id
       and v_event.user_id = p_user_id
       and v_event.order_ref = p_order_ref then
      return jsonb_build_object('ok', true, 'idempotent', true,
        'user_voucher_id', p_user_voucher_id, 'status', v_event.metadata->>'next_status');
    end if;
    return jsonb_build_object('ok', false, 'error_code', 'IDEMPOTENCY_KEY_REUSED', 'http_status', 409);
  end if;

  select * into v_uv from public.user_vouchers
    where id = p_user_voucher_id and user_id = p_user_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error_code', 'USER_VOUCHER_NOT_FOUND', 'http_status', 404);
  end if;
  if v_uv.status = 'REDEEMED' then
    return jsonb_build_object('ok', false, 'error_code', 'REDEEMED_VOUCHER_IMMUTABLE', 'http_status', 409);
  end if;
  if v_uv.status <> 'LOCKED' or v_uv.order_ref is distinct from p_order_ref then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_NOT_RELEASABLE', 'http_status', 409);
  end if;

  select * into v_authorization from public.voucher_release_authorizations
    where user_voucher_id = p_user_voucher_id and user_id = p_user_id
      and order_ref = p_order_ref and consumed_at is null
    order by created_at limit 1 for update;
  if not found then
    return jsonb_build_object('ok', false, 'error_code', 'VERIFIED_ORDER_FAILURE_REQUIRED', 'http_status', 409);
  end if;

  select * into v_voucher from public.vouchers where id = v_uv.voucher_id;
  if not found then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_NOT_FOUND', 'http_status', 404);
  end if;
  v_next_status := case when v_voucher.expires_at > now() then 'AVAILABLE' else 'EXPIRED' end;

  update public.user_vouchers set status = v_next_status, order_ref = null,
    discount_amount = 0, released_at = now(), updated_at = now()
    where id = v_uv.id and status = 'LOCKED';
  if not found then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_STATE_CHANGED', 'http_status', 409);
  end if;

  update public.voucher_release_authorizations set consumed_at = now()
    where id = v_authorization.id and consumed_at is null;
  if not found then raise exception 'voucher release authorization was concurrently consumed'; end if;

  insert into public.voucher_events(
    user_voucher_id, voucher_id, event_type, idempotency_key, order_ref, user_id, metadata
  ) values (
    v_uv.id, v_uv.voucher_id, 'RELEASE', p_idempotency_key, p_order_ref, p_user_id,
    jsonb_build_object('next_status', v_next_status,
      'failure_reference', v_authorization.failure_reference,
      'failure_reason', v_authorization.failure_reason,
      'authorization_id', v_authorization.id)
  );
  return jsonb_build_object('ok', true, 'user_voucher_id', v_uv.id, 'status', v_next_status);
end;
$$;

revoke all on function public.release_voucher_atomic(text, uuid, text, text) from public, anon, authenticated;
grant execute on function public.release_voucher_atomic(text, uuid, text, text) to service_role;
