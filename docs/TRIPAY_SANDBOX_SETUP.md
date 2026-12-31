# TriPay Top-up — Sandbox Setup

This integration runs entirely on Supabase Edge Functions. No separate VPS, API server, or merchant-owned backend domain is required.

## Supabase Edge Function secrets

Set these in **Supabase Dashboard → Project Settings → Edge Functions → Secrets** (or with `supabase secrets set`):

| Secret | Required | Sandbox value |
|---|---:|---|
| `TRIPAY_MODE` | Yes | `sandbox` |
| `TRIPAY_API_KEY` | Yes | API Key from the TriPay Simulator merchant |
| `TRIPAY_PRIVATE_KEY` | Yes | Private Key from the TriPay Simulator merchant |
| `TRIPAY_MERCHANT_CODE` | Yes | Merchant Code from the TriPay Simulator merchant |
| `TRIPAY_MIN_AMOUNT` | Optional | `10000` (default) |
| `TRIPAY_MAX_AMOUNT` | Optional | `10000000` (default Rp10 million) |
| `TRIPAY_CALLBACK_URL` | Optional | Leave unset to use `https://<project-ref>.supabase.co/functions/v1/payment-webhook` |

Use **sandbox credentials** from TriPay Member → API & Integrasi → Simulator → Merchant → Detail. Activate the required payment channels in the simulator merchant settings. Do not use production credentials while `TRIPAY_MODE=sandbox`.

The Firebase project ID is already configured in `supabase/config.toml`; the Edge Functions validate Firebase ID tokens in-handler. Do not put Tripay credentials in Flutter, app config, GitHub Actions, or source control.

## Apply and deploy

1. Review and apply the additive migration `supabase/migrations/202701010001_tripay_topup_invoice.sql` through the normal migration/release process. It only adds invoice/idempotency columns and indexes to `public.transactions`.
2. Deploy `tripay-channels`, `tripay-create-topup`, and the updated `payment-webhook` to the intended Supabase project.
3. Confirm `verify_jwt = false` is configured for these functions. This is intentional: Supabase's gateway cannot validate Firebase RS256 tokens here; each user-facing function verifies Firebase JWTs itself. The webhook verifies TriPay's raw-body HMAC.
4. In TriPay Simulator, set the callback URL to:
   `https://<project-ref>.supabase.co/functions/v1/payment-webhook`
   The create endpoint also passes this callback URL to TriPay unless `TRIPAY_CALLBACK_URL` overrides it.
5. Use the Flutter top-up screen to load active channels, create a sandbox invoice, and refresh its status. Test a successful callback with the TriPay simulator/callback tester and verify exactly one `TRIPAY_TOPUP` row in `wallet_ledger`.

## Endpoints

- `POST /functions/v1/tripay-channels` (Firebase bearer token): returns active payment channels.
- `POST /functions/v1/tripay-create-topup` with `method`, `amount`, and `idempotency_key`: creates or reuses an invoice.
- `POST /functions/v1/tripay-create-topup` with `action: "status"` and `merchant_ref`: checks the caller-owned invoice against Tripay and persists status through `record_payment_callback`.
- `POST /functions/v1/payment-webhook`: public provider callback; validates `X-Callback-Signature` using `TRIPAY_PRIVATE_KEY` over the exact raw body, then settles the wallet idempotently.

## Safety notes

- The invoice's merchant reference is generated on the server and unique in `transactions.provider_ref`.
- Idempotency is scoped to Firebase UID and client request key. A concurrent retry cannot submit the same key twice.
- Only the existing `record_payment_callback` database function credits the wallet; neither the Flutter app nor the invoice endpoint writes balances directly.
- Keep production mode and production keys disabled until sandbox callback and duplicate/replay tests pass.
- The GitHub workflow deploys to a separately configured **staging** project only; it explicitly refuses the known production project ref. Production deployment remains a deliberate manual release.
