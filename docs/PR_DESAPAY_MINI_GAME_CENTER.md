# DesaPay Mini Game Center

## Included
- Three built-in game templates: DesaMart, Mancing di Empang Desa, and Lumbung Padi Desa.
- Game Center entry through the home service menu and screen:game_center deep link.
- In-memory procedural mono PCM WAV generation through audioplayers BytesSource; no sound files are bundled.
- Firebase-authenticated Supabase Edge Function desapay-games for check-in, game rewards, fishing rarity, and coin redemption requests.
- Firestore coin_balance and append-only coin_transactions ledger writes performed only by the Edge Function service account.
- Firestore rules deny client-side coin ledger writes and protect game configuration / redemption fulfilment.
- Admin Portal menu and page for game configuration, activation, reward/daily limits, image URL, sound profile, aggregate player/reward counters, redemption settings, and manual voucher fulfilment.

## Deployment
1. Deploy the new Supabase function: supabase functions deploy desapay-games --no-verify-jwt. The function verifies Firebase ID tokens itself.
2. Ensure the existing Supabase secrets for Firebase service-account Firestore access are configured (same Firebase service account contract used by existing Firestore REST Edge Functions).
3. Deploy the updated Firestore rules.
4. Run flutter pub get, flutter analyze, and the existing Flutter/Admin Web/Edge Function CI workflows.
5. Open DesaPay Admin as a Super Admin with the required TOTP session. Visiting Mini Game & Koin seeds the three built-in game documents. Configure the optional redemption offer before enabling coin redemption.

## Security notes
- The Flutter client never submits a target coin balance or trusted reward amount. Reward amounts, daily caps, check-in, fishing rarity and coin redemption debit are resolved server-side.
- The server writes the user's coin balance and a matching ledger entry in one Firestore transaction.
- Redemption creates a pending request and debits coins atomically. Admin must issue the configured Belanjaku voucher/promo in its existing fulfilment flow and record the voucher code in the redemption queue; this PR does not silently mint a production voucher or cash value.
- No files under android/ are changed.

## Follow-up integration gate
PPOB and Belanjaku transaction-completion bonus hooks are intentionally not enabled by this PR. Their existing provider settlement / order-finalization contracts need to be wired to an idempotent server-side reward grant using their canonical transaction IDs before automatic purchase bonuses can be advertised. Do not grant these bonuses from a client-side success screen.

## Global coin economy (added)
- Admin live settings: daily_coin_cap (default 20), random_coin_min/max (2–5), coin_to_idr_rate (Rp10), max_coin_usage_percent (20), coin_expiry_days (30).
- The Edge Function chooses reward amounts; client-supplied reward values are ignored. Check-in and game awards share a per-user Indonesia-local-day counter and are clipped to the remaining cap.
- Coin grants create expiring coin_lots. Opening the Game Center calls the authenticated wallet endpoint, which expires overdue lots and appends an expired ledger entry. Redemption consumes active lots in earliest-expiry-first order.
- Firestore rules keep coin_lots and coin_daily_earned read-only to clients.

## Checkout integration boundary
The current Belanjaku order transaction is a Supabase Postgres RPC while the current coin wallet and lot ledger are Firestore. A safe coin discount must reserve/debit coins and create the order in one coordinated, idempotent server-side transaction (or a recoverable saga with refund). A client toggle or a separate Firestore debit followed by an SQL order would risk lost coins if order creation fails. Therefore checkout coin spending is not enabled in this change until the wallet is migrated/bridged to a single authoritative transactional ledger. The same gate applies to PPOB. The configured rate and usage percentage are persisted and exposed by the server, but are not yet applied as a payment tender.
