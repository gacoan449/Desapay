# PR #40 — Safe Supabase Transaction Migration Plan

Planning-only draft; no production migration, runtime cutover, deployment, or credential activation is included.

## Safety boundaries
- No production balance cutover or mutation; no production PIN migration.
- No TriPay or Digiflazz activation, and no dummy/placeholder provider secrets.
- No Firebase Functions or Supabase Edge Functions deployment.
- No merge or production migration until APK testing, explicit owner review, and green CI.
- Keep admin login/TOTP MFA unchanged; COD remains available.

## A. Supabase withdrawals and account activation
1. Admin-only review: inspect, approve/complete, reject, with server-side authorization.
2. Rejection and refund must be one atomic database transaction through a narrowly scoped RPC callable only by a trusted service_role Edge Function. Lock rows, validate state, enforce idempotency, append a compensating ledger entry, update request state, and commit/rollback together.
3. Completion requires verified payout evidence; record actor, timestamp, and idempotency key.
4. Guard pending -> active account activation with admin authorization, reason, actor, timestamp, and audit log.
5. Test RLS, unauthorized access, concurrent decisions, duplicate refund, invalid transitions, rollback, and audit trail.

## B. PIN authorization and PPOB
1. Verify PIN only server-side; never expose PIN hashes or privileged credentials to Flutter.
2. Append-only ledger, BIGINT rupiah, immutable references, unique idempotency keys, and DB constraints.
3. State machine: RESERVED, SUBMITTING, PENDING_PROVIDER, UNKNOWN, SUCCEEDED, FAILED, REVERSED, MANUAL_REVIEW. Unknown outcomes must not cause duplicate debit or premature release.
4. Route authorization/settlement through trusted Supabase Edge Functions/RPCs; provider calls disabled by default and fail closed without genuine configuration.
5. No dummy Digiflazz secrets or live provider activation. Use deterministic mocks/local fixtures.
6. Test concurrency, replay, duplicate webhook, timeout/unknown, proven failure, success, reversal, and ledger immutability.

## C. Belanjaku wallet payment
1. Replace legacy Firestore balance/PIN debit only after ledger and authorization contracts are proven.
2. Order creation and wallet reservation/debit must be atomic and idempotent. On proven failure, release/compensate via ledger; never rewrite history.
3. COD stays separate and functional; wallet errors must not disable or silently convert COD.
4. Keep wallet UI fail-closed until backend integration, reconciliation, and tests pass.
5. Test concurrent checkout, retries, rollback, uncertain outcomes, insufficient funds, and COD regression.

## Delivery gates
- PR40-A: review schema/RPC contracts and withdrawal/account-state design; tests first.
- PR40-B: implement withdrawal review/refund and pending-to-active behind server authorization.
- PR40-C: implement ledger/idempotency/state machine and PIN/PPOB backend with provider disabled.
- PR40-D: Belanjaku wallet behind disabled feature gate; preserve COD.
- Require Flutter tests/analyze, Firestore Rules, PostgreSQL, Edge Function type-check, Admin Web, and APK Release CI green.
- Explicit owner review before merge. Production migration/deployment requires separate explicit approval.

Out of scope: production balance/PIN migration, TriPay/Digiflazz activation, Firebase Blaze/Cloud Functions, admin MFA changes, and production migration execution.
