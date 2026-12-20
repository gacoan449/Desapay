# PR #35 — Wallet foundation and Firestore reconciliation staging

## Scope and safety boundary
- Creates empty PostgreSQL wallet tables and isolated reconciliation staging only.
- Does not import Firestore balances, seed accounts, change the active balance source, add wallet debit/credit RPCs, deploy Edge Functions, apply migrations to Supabase production, or perform cutover.
- No paid Supabase features, Firebase Blaze, Firebase Cloud Functions, VPS, or new infrastructure are required.
- Firebase remains the identity provider. Supabase JWT policies validate Firebase issuer, audience, and UID claim (`sub`).

## Schema and controls
- `accounts`: Firebase UID text primary key; BIGINT ledger/reserved balances; version BIGINT NOT NULL DEFAULT 0; required nonnegative/reservation CHECK.
- `wallet_ledger`: append-only signed BIGINT entries; `idempotency_key TEXT NOT NULL UNIQUE`; PostgreSQL BEFORE UPDATE OR DELETE trigger raises SQLSTATE 55000. Client roles receive SELECT only.
- `user_security`: PIN salt/hash and lockout fields; server-only, RLS enabled, no policies, REVOKE ALL from anon/authenticated.
- `wallet_import_staging`: snapshot-scoped Firestore source rows and raw payload for dry-run only; server-only, RLS enabled, no policies, REVOKE ALL from anon/authenticated.
- `wallet_migration_state`: server-only phase marker; RLS enabled, no policies, REVOKE ALL from anon/authenticated.
- Clients can SELECT only their own `accounts` and `wallet_ledger` rows using verified Firebase issuer/audience/sub claims. No client write grants or write policies are created.

## PostgreSQL tests
`functions/scripts/test-wallet-foundation.sql` covers balance/version constraints, idempotency uniqueness, append-only UPDATE/DELETE trigger (including table-owner attempts), own-user SELECT and cross-user isolation, client write denial, and server-only table grants/RLS/no-policy checks. The CI PostgreSQL service runs this alongside the existing F7 SQL test.

## scrypt compatibility gate — MUST PASS before PIN migration
The existing Firebase Functions implementation calls Node `crypto.scryptSync(pin, salt, 64)` with default `N=16384, r=8, p=1`. The existing salt is a hex-looking string passed as a string, therefore its bytes are UTF-8 bytes of that text; it is NOT decoded from hex.

- Node reference test: `functions/scripts/test-scrypt-compat.js`.
- Deno test: `supabase/functions/_shared/scrypt_compat_test.ts`, using pinned `scrypt-js@3.0.1`.
- Both compare against the same fixed 64-byte reference vector and check wrong-PIN and UTF-8-vs-hex salt behavior.
- This is an acceptance test only. Existing PIN hashes remain in Firestore and are not copied or rewritten in this PR. Do not migrate PINs until CI proves compatibility and a separately reviewed migration plan preserves every existing hash.

## Firestore dry-run / reconciliation procedure (later operator run; not executed here)
The read-only report template is `functions/scripts/report-wallet-staging-reconciliation.sql`. Run it with a `snapshot_id` after a separately reviewed export has been loaded into staging. It reports row/UID counts, duplicate groups, invalid balances, and an arbitrary-precision total; it never writes to staging or active wallet tables. A structurally valid staging snapshot is not by itself proof of a correct migration: independently compare the export manifest's account count and total, then inspect per-UID deltas before any cutover proposal.
1. Capture a consistent read-only export of Firestore `users/{uid}.balance` and source update timestamps; separately protect `user_security` PIN fields. Never include PIN hashes in ordinary reconciliation reports.
2. Assign an immutable `snapshot_id`; load source rows only into `wallet_import_staging`. No inserts into `accounts` or `wallet_ledger` occur in dry-run.
3. Report source count, distinct UID count, duplicate/missing UID rows, null/non-integer/negative balances, sum of balances using arbitrary-precision arithmetic, and per-UID deltas against any pre-existing staging snapshot. Treat malformed values as blockers, never coerce them to zero.
4. Require exact account-count and total-balance reconciliation, zero duplicate UIDs, zero unexplained per-UID deltas, and an independently reviewed report before proposing a cutover PR.
5. No cutover or write freeze is part of this PR. A later cutover must freeze every Firestore balance writer, drain in-flight operations, take a final snapshot, import idempotent opening ledger entries, and switch all readers/writers atomically under a separately approved plan.
6. Rollback before Supabase writes may restore the Firestore source. After any Supabase wallet writes, never restore a stale Firestore snapshot blindly: freeze, reconcile, and use compensating ledger entries under a separately reviewed recovery procedure.

## Admin TOTP / Storage alignment note
PR #33's `product-images` Storage SQL requires TOTP for `super_admin`, `ops`, and `marketing`. The current PR #33 AdminAuthGate change was scoped to finance and super_admin. This PR intentionally does not edit PR #33; after PR #33 is merged, open a small separate UI-only fix so `ops` and `marketing` are also routed to `AdminMfaEnrollmentPage` before they use product-image upload/update/delete. Keep the Storage policy strict; do not weaken SQL to match the UI.

## Not in this PR
No production migration, Supabase branch, SQL execution against the live project, Edge Function deployment, Firebase deploy, Firestore mutation, balance cutover, PIN migration, Tripay, or active-wallet behavior change.
