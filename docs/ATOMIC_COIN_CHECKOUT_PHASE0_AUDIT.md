# Atomic coin checkout — Phase 0 audit

Branch: `feat/atomic-coin-checkout`
Base: `main` after PR #74 (merge commit recorded in the task context).
Audit scope: current branch files only. No production DDL or data writes were executed.

## Confirmed database contracts

- Rupiah balance is `public.accounts(user_id, ledger_balance, reserved_balance, version, account_status)`.
- Rupiah mutations are recorded in append-only `public.wallet_ledger` with `amount`, `entry_type`, `reference_type`, `reference_id`, unique `idempotency_key`, and `metadata`.
- PPOB reservation is `reserve_ppob_purchase(...)`: it locks `accounts`, increases `reserved_balance`, and consumes a purchase-PIN authorization. The final provider result is handled by `record_ppob_provider_result(...)`; success debits Rupiah and appends `PPOB_PURCHASE`, while failure releases the reservation.
- Belanjaku uses `belanjaku_create_order(...)`; for `BALANCE` it debits `accounts.ledger_balance` and appends `BELANJAKU_ORDER`. Order cancellation/refund is handled in `belanjaku_admin_process_order` and must be audited together with its existing stock/voucher reversal.
- `belanjaku_settings.release_enabled` defaults to false and the create-order RPC rejects when false. This branch must not change it.
- Current coin schema draft is `202612230004_atomic_coin_wallet.sql`: `coin_accounts`, `coin_lots`, `coin_ledger`, `coin_daily_earned`, and `coin_economy_settings`.

## Legacy Firestore coin contract observed

`desapay-games` currently reads/writes:
- `users/{uid}.coin_balance`
- `coin_transactions`
- `coin_lots`
- `coin_daily_earned`
- `game_daily`, `game_players`, `desapay_games`, and `coin_redemptions`

The Edge Function currently performs a Firestore transaction for game state, coin balance, lots, and ledger-like documents. The Flutter `GameBackendService` invokes the `desapay-games` function for award/checkin/wallet/redeem and separately streams Firestore game/redemption data.

## Safety findings requiring correction before checkout can be enabled

1. The current draft's expiry ledger idempotency key is one key per user per day. If additional lots expire later on the same day, a second expiry operation collides with the unique key. Expiry must be recorded per lot (or in a stable grouped batch).
2. `coin_award` does not persist an idempotency ledger row when the cap reduces the award to zero. A retry can therefore be re-evaluated instead of returning a stable result.
3. The current schema has no per-purchase lot allocation table. Exact FEFO refund restoration cannot be proven without a durable allocation map.
4. `coin_wallet_snapshot` and `coin_award` currently accept arbitrary user IDs and are service-role-only. Every Edge Function caller must derive UID from verified Firebase claims and never forward a client-selected UID.
5. The current PPOB lifecycle separates reservation from provider outcome. Coin reservation/debit and release/refund must be added to both branches in the same SQL transaction as the corresponding Rupiah state transition; a standalone client-side coin debit is unsafe.
6. The Belanjaku admin cancellation function must be extended in the same SQL transaction as its current Rupiah refund and stock/voucher restoration. No changes to release settings are allowed.
7. A cross-database Firestore-to-Postgres cutover cannot be atomic with current game state writes. The safe path is an idempotent Postgres reward RPC after the Firestore game-state transaction, with a stable game-event idempotency key and retry/outbox semantics. Legacy Firestore coin fields must become read-only after the cutover.
8. No Firestore export/snapshot was supplied in this task context. A migration utility can only process a separately captured export; it cannot safely infer/import balances from production Firestore on this branch.

## Verification boundaries

- No production migration was applied.
- No production Edge Function was deployed.
- No production feature flag was changed.
- No production `belanjaku_settings` row was modified.
- A complete concurrency/rollback test requires an isolated PostgreSQL database with the repository migrations applied. Production is explicitly out of bounds for this task.
