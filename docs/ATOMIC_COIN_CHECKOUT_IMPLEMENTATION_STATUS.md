# Atomic coin checkout implementation status

Branch: `feat/atomic-coin-checkout`
Base: `ba1e2d5702b6e42bf7352e42b93b788e03f5fded` (main after PR #74)
This report intentionally distinguishes implemented code from work not yet integrated or verified.

## Phase 1 — SQL foundation (partial implementation)

- `supabase/migrations/202612230004_atomic_coin_wallet.sql`: base PostgreSQL coin tables, RLS and reward/snapshot RPCs.
- `supabase/migrations/202612230005_atomic_coin_allocations_and_refunds.sql`: per-lot expiry keys, reward request idempotency including zero rewards, FEFO allocation map, migration/refund request tables, import RPC, purchase reserve/settle/refund/reconcile RPCs.
- Rupiah uses existing `accounts` and `wallet_ledger`; no second Rupiah balance table is introduced.

Important review limitation: the new generic `coin_reserve_purchase` / `coin_settle_purchase` RPCs are not yet wired into the existing PPOB and Belanjaku lifecycle RPCs. They must not be considered production-ready checkout integration until the existing reservation/provider-result/order-cancellation functions are wrapped or revised and tested together. The refund RPC's SQL lock ordering and edge cases still require execution against PostgreSQL and review.

## Phase 2 — Firestore backfill (tooling implemented, not production-run)

- `scripts/migrate_firestore_coin_balances.ts`: defaults to dry-run; `--apply` explicitly required for writes; deterministic `firestore_migration:<uid>` keys; anomaly and duplicate reporting.
- `scripts/fixtures/firestore_coin_export.json`: synthetic positive, zero, duplicate, negative, corrupt and expired-lot rows.
- `scripts/migrate_firestore_coin_balances_test.ts`: dry-run parser/anomaly/idempotency-key tests.
- SQL import RPC refuses to overwrite a non-zero PostgreSQL balance and persists per-user migration idempotency.

The script does not connect to Firestore directly. It expects a controlled Firestore export JSON as input. No production export was read.

## Phase 3 — PPOB, Belanjaku and game integration (not complete)

The existing Edge Functions and their lifecycle RPCs have not yet been changed to call the new atomic purchase RPCs. The game Edge Function still contains legacy Firestore coin mutations. Therefore coin debit/refund is not yet integrated end-to-end, and this branch must not enable coin checkout.

## Phase 4 — Flutter UI (not complete)

No checkout UI toggle or PostgreSQL wallet screen was enabled or wired in this implementation. Belanjaku's existing balance option remains unavailable in the current UI. This is deliberate rather than presenting a non-functional toggle.

## Phase 5 — Tests

- `supabase/tests/coin_wallet_atomicity_test.sql`: pgTAP contract checks for required tables and RPC signatures.
- Deno migration-tool tests were authored but not executed because Deno is unavailable in the current runtime.
- PostgreSQL migration, concurrency, rollback, FEFO, settlement and refund tests were not executed because no local PostgreSQL, Docker or Supabase CLI is available.
- Flutter analyze/test were not executed because Flutter is unavailable.
- GitHub Actions lookup for the phase-test commit returned no workflow runs.

## Safety

No production migration, Edge Function deployment, feature flag change, or Belanjaku release setting update was performed. No file under `android/` is changed. Do not apply these migrations or enable checkout until Phases 3–5 integration and isolated database tests are completed.


## Follow-up execution review — 2026-12-23

### Workflow inventory and trigger analysis

The branch currently contains these workflows:

- `.github/workflows/flutter.yml`: push only on `main` and `migration/pricing-catalog-supabase`; pull requests targeting `main` and `fix/email-verification-voucher-guard`; manual dispatch is enabled. A push to `feat/atomic-coin-checkout` does not match its push branch filter.
- `.github/workflows/supabase-ppob.yml`: pull-request runs are path-filtered to PPOB/payment paths; push runs are restricted to `main`, `migration/phase4-ppob-digiflazz-audit`, and `migration/ppob-purchase-ledger`. A direct push to this feature branch does not match. A pull request would only run when its changed files match the listed PPOB paths.
- `.github/workflows/deploy-supabase-edge-functions.yml`: `workflow_dispatch` only; it is a staging deployment workflow and refuses the known production project reference. It is not a test-on-push workflow.
- `.github/workflows/supabase-admin-operations.yml`, `.github/workflows/supabase-pricing.yml`, `.github/workflows/supabase-vouchers.yml`, and `.github/workflows/supabase-wallet.yml`: present in the workflow directory; their trigger filters must be reviewed before assuming they cover coin checkout.

The prior test commit was pushed directly to `feat/atomic-coin-checkout`, which is excluded by the Flutter and PPOB push branch filters. No pull request event was created, and the deploy workflow is manual-only. This explains why the previous commit lookup returned no run. This branch was not used to trigger deployment.

### Safe verification commands for a dedicated staging/test environment

Run the following only against a disposable PostgreSQL database with the required base schema and extensions already installed. Do not point these commands at the production Supabase project.

```bash
# PostgreSQL / pgTAP (after applying the migrations to disposable test DB)
psql "$TEST_DATABASE_URL" -v ON_ERROR_STOP=1 -c 'create extension if not exists pgtap'
psql "$TEST_DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/coin_wallet_atomicity_test.sql

# Deno migration fixture tests
deno test scripts/migrate_firestore_coin_balances_test.ts

# Edge Function static checks and relevant tests
deno check supabase/functions/ppob/index.ts
deno check supabase/functions/belanjaku/index.ts
deno check supabase/functions/desapay-games/index.ts

# Flutter
flutter pub get
flutter analyze
flutter test
```

### Integration completion gate

This follow-up review did not change the PPOB, Belanjaku, game Edge Function, Flutter checkout, database, deployment, or feature-flag code. The earlier Phase 3 and Phase 4 status therefore remains **not complete**. In particular, the generic coin reserve/settle/refund RPCs must not be described as atomically integrated with the existing PPOB provider-result lifecycle or Belanjaku order lifecycle until those SQL paths are revised and tested together. The game Firestore writes and Flutter coin data paths also remain to be migrated. This is an explicit safety boundary: adding an adapter call without transactionally coupling it to the existing lifecycle RPCs could debit/refund one currency without the other.

No production migration was applied, no Edge Function was deployed, `belanjaku.release_enabled` was not modified, no checkout flag was enabled, no file under `android/` was changed, and `main` was not updated.
