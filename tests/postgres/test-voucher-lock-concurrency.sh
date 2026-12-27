#!/usr/bin/env bash
set -euo pipefail

: "${PGHOST:=localhost}"
: "${PGPORT:=5432}"
: "${PGUSER:=postgres}"
: "${PGDATABASE:=desapay_voucher_test}"
: "${PGPASSWORD:=postgres}"
export PGPASSWORD

voucher_id="c1000000-0000-4000-8000-000000000001"
user_voucher_id="d1000000-0000-4000-8000-000000000001"
user_id="voucher-concurrency-user"

psql -v ON_ERROR_STOP=1 <<'SQL'
insert into public.vouchers (
  id, code, title, category, discount_type, discount_value, quota_total,
  quota_claimed, per_user_limit, starts_at, expires_at, status
) values (
  'c1000000-0000-4000-8000-000000000001', 'TSTRACE1', 'Concurrent voucher lock',
  'ALL', 'FIXED', 1000, 5, 1, 1, now() - interval '1 hour', now() + interval '1 day', 'ACTIVE'
) on conflict (id) do nothing;

insert into public.user_vouchers (
  id, voucher_id, user_id, status
) values (
  'd1000000-0000-4000-8000-000000000001',
  'c1000000-0000-4000-8000-000000000001',
  'voucher-concurrency-user',
  'AVAILABLE'
) on conflict (id) do nothing;
SQL

tmp_a="$(mktemp)"
tmp_b="$(mktemp)"
trap 'rm -f "$tmp_a" "$tmp_b"' EXIT

run_lock() {
  local order_ref="$1"
  local idem="$2"
  psql -X -v ON_ERROR_STOP=1 -Atc "
    select coalesce(public.redeem_voucher_atomic(
      'voucher-concurrency-user', 'ALL', 5000, '$order_ref', '$idem',
      'd1000000-0000-4000-8000-000000000001', null, 'LOCK'
    )->>'ok','false')
  "
}

run_lock "race-order-a" "race-idempotency-key-a-0001" >"$tmp_a" &
pid_a=$!
run_lock "race-order-b" "race-idempotency-key-b-0001" >"$tmp_b" &
pid_b=$!
wait "$pid_a"
wait "$pid_b"

successes="$(grep -hxc 'true' "$tmp_a" "$tmp_b" | awk '{sum += $1} END {print sum+0}')"
if [[ "$successes" -ne 1 ]]; then
  printf 'Expected exactly one successful concurrent voucher lock; got %s (A=%s B=%s)\n' "$successes" "$(cat "$tmp_a")" "$(cat "$tmp_b")" >&2
  exit 1
fi

psql -X -v ON_ERROR_STOP=1 -Atc "
  select case when status='LOCKED' and order_ref in ('race-order-a','race-order-b')
    then 'voucher-lock-race-safe' else 'voucher-lock-race-invalid' end
  from public.user_vouchers
  where id='d1000000-0000-4000-8000-000000000001'
" | grep -qx 'voucher-lock-race-safe'
