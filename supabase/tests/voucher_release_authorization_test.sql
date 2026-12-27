-- Regression tests for fail-closed voucher release authorization.
-- Run after the corporate voucher migrations in an isolated test database.
begin;

insert into public.vouchers (
  id, code, title, category, discount_type, discount_value, quota_total,
  quota_claimed, per_user_limit, starts_at, expires_at, status
) values
  ('a1000000-0000-4000-8000-000000000001', 'TSTLOCK1', 'Release lock test', 'ALL', 'FIXED', 1000, 10, 1, 1, now() - interval '1 hour', now() + interval '1 day', 'ACTIVE'),
  ('a1000000-0000-4000-8000-000000000002', 'TSTREDM1', 'Redeemed immutability test', 'ALL', 'FIXED', 1000, 10, 1, 1, now() - interval '1 hour', now() + interval '1 day', 'ACTIVE')
on conflict (id) do nothing;

insert into public.user_vouchers (id, voucher_id, user_id, status, order_ref)
values
  ('b1000000-0000-4000-8000-000000000001', 'a1000000-0000-4000-8000-000000000001', 'voucher-test-user', 'LOCKED', 'order-lock-test'),
  ('b1000000-0000-4000-8000-000000000002', 'a1000000-0000-4000-8000-000000000002', 'voucher-test-user', 'REDEEMED', 'order-redeemed-test')
on conflict (id) do nothing;

do $$
declare
  v_result jsonb;
begin
  v_result := public.release_voucher_atomic(
    'voucher-test-user',
    'b1000000-0000-4000-8000-000000000001',
    'order-lock-test',
    'test-release-without-proof-0001'
  );
  if coalesce(v_result->>'error_code', '') <> 'VERIFIED_ORDER_FAILURE_REQUIRED' then
    raise exception 'release without verified order failure was not rejected: %', v_result;
  end if;

  v_result := public.release_voucher_atomic(
    'voucher-test-user',
    'b1000000-0000-4000-8000-000000000002',
    'order-redeemed-test',
    'test-release-redeemed-000001'
  );
  if coalesce(v_result->>'error_code', '') <> 'REDEEMED_VOUCHER_IMMUTABLE' then
    raise exception 'redeemed voucher release was not rejected: %', v_result;
  end if;

  v_result := public.release_voucher_atomic(
    'other-user',
    'b1000000-0000-4000-8000-000000000001',
    'order-lock-test',
    'test-release-cross-user-0001'
  );
  if coalesce(v_result->>'error_code', '') <> 'USER_VOUCHER_NOT_FOUND' then
    raise exception 'cross-account release was not rejected: %', v_result;
  end if;
end;
$$;

rollback;
