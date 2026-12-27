-- Public voucher API is reservation-only. Final redemption is deliberately not
-- exposed until a trusted order-finalization transaction is wired to the order ledger.
create or replace function public.redeem_voucher_atomic(
  p_user_id text,
  p_category text,
  p_subtotal bigint,
  p_order_ref text,
  p_idempotency_key text,
  p_user_voucher_id uuid default null,
  p_voucher_code text default null,
  p_mode text default 'LOCK'
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_mode text := upper(coalesce(p_mode, ''));
  v_category text := upper(btrim(coalesce(p_category, 'ALL')));
  v_code text := nullif(upper(btrim(coalesce(p_voucher_code, ''))), '');
  v_event public.voucher_events%rowtype;
  v_uv public.user_vouchers%rowtype;
  v_voucher public.vouchers%rowtype;
  v_discount bigint;
begin
  if v_mode <> 'LOCK' then
    return jsonb_build_object('ok', false, 'error_code', 'FINAL_REDEMPTION_SERVER_ONLY', 'http_status', 403);
  end if;
  if p_user_id is null or btrim(p_user_id) = ''
     or p_order_ref is null or btrim(p_order_ref) = ''
     or p_idempotency_key is null or length(btrim(p_idempotency_key)) < 16 then
    return jsonb_build_object('ok', false, 'error_code', 'INVALID_REDEEM_INPUT', 'http_status', 400);
  end if;
  if p_subtotal is null or p_subtotal < 0 then
    return jsonb_build_object('ok', false, 'error_code', 'INVALID_SUBTOTAL', 'http_status', 400);
  end if;

  select * into v_event from public.voucher_events where idempotency_key = p_idempotency_key;
  if found then
    if v_event.event_type <> 'LOCK'
       or v_event.user_id <> p_user_id
       or v_event.order_ref <> p_order_ref
       or (p_user_voucher_id is not null and v_event.user_voucher_id <> p_user_voucher_id)
       or coalesce((v_event.metadata->>'subtotal')::bigint, -1) <> p_subtotal
       or coalesce(v_event.metadata->>'category', '') <> v_category then
      return jsonb_build_object('ok', false, 'error_code', 'IDEMPOTENCY_KEY_REUSED', 'http_status', 409);
    end if;
    select * into v_uv from public.user_vouchers where id = v_event.user_voucher_id;
    return jsonb_build_object('ok', true, 'idempotent', true,
      'user_voucher_id', v_uv.id, 'status', v_uv.status, 'discount_amount', v_uv.discount_amount);
  end if;

  if p_user_voucher_id is not null then
    select * into v_uv from public.user_vouchers
      where id = p_user_voucher_id and user_id = p_user_id for update;
  elsif v_code is not null then
    select uv.* into v_uv from public.user_vouchers uv
      join public.vouchers v on v.id = uv.voucher_id
      where uv.user_id = p_user_id and v.code = v_code and uv.status in ('AVAILABLE', 'LOCKED')
      order by uv.claimed_at asc limit 1 for update of uv;
  end if;
  if not found then
    return jsonb_build_object('ok', false, 'error_code', 'USER_VOUCHER_NOT_FOUND', 'http_status', 404);
  end if;

  select * into v_voucher from public.vouchers where id = v_uv.voucher_id;
  if not found then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_NOT_FOUND', 'http_status', 404);
  end if;
  if v_uv.status = 'LOCKED' then
    if v_uv.order_ref = p_order_ref and v_uv.discount_amount >= 0 then
      return jsonb_build_object('ok', true, 'idempotent', true,
        'user_voucher_id', v_uv.id, 'status', 'LOCKED', 'discount_amount', v_uv.discount_amount);
    end if;
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_ALREADY_USED', 'http_status', 409);
  end if;
  if v_uv.status <> 'AVAILABLE' then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_ALREADY_USED', 'http_status', 409);
  end if;
  if now() < v_voucher.starts_at or now() > v_voucher.expires_at then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_EXPIRED', 'http_status', 409);
  end if;
  if v_voucher.category <> 'ALL' and v_voucher.category <> v_category then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_CATEGORY_MISMATCH', 'http_status', 400);
  end if;
  if p_subtotal < v_voucher.min_spend then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_MIN_SPEND_NOT_MET', 'http_status', 400);
  end if;

  v_discount := public.calculate_voucher_discount(
    v_voucher.discount_type, v_voucher.discount_value, v_voucher.max_discount, p_subtotal
  );
  update public.user_vouchers set status = 'LOCKED', order_ref = p_order_ref,
    discount_amount = v_discount, locked_at = now(), updated_at = now()
    where id = v_uv.id and status = 'AVAILABLE';
  if not found then
    return jsonb_build_object('ok', false, 'error_code', 'VOUCHER_ALREADY_USED', 'http_status', 409);
  end if;

  insert into public.voucher_events(
    user_voucher_id, voucher_id, event_type, idempotency_key, order_ref, user_id, metadata
  ) values (
    v_uv.id, v_voucher.id, 'LOCK', p_idempotency_key, p_order_ref, p_user_id,
    jsonb_build_object('subtotal', p_subtotal, 'discount_amount', v_discount, 'category', v_category)
  );
  return jsonb_build_object('ok', true, 'user_voucher_id', v_uv.id,
    'voucher_id', v_voucher.id, 'code', v_voucher.code, 'status', 'LOCKED',
    'discount_amount', v_discount);
end;
$$;

revoke all on function public.redeem_voucher_atomic(text, text, bigint, text, text, uuid, text, text) from public, anon, authenticated;
grant execute on function public.redeem_voucher_atomic(text, text, bigint, text, text, uuid, text, text) to service_role;
