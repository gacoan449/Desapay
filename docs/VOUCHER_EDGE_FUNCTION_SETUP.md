# Voucher Edge Function — deployment and cutover checklist

Function: `vouchers`  
Project: `sukqrxsolvukqunrurfw`  
Firebase project: `desapay-9918f`

## Runtime contract

All calls are POST JSON to `/functions/v1/vouchers`.

| Action | Required body | Authorization |
|---|---|---|
| `claim` | `{ "action": "claim", "code": "...", "deviceKey": "<64 hex>" }` | Firebase ID token |
| `list_my` | `{ "action": "list_my" }` | Firebase ID token |
| `admin_upsert` | `{ "action": "admin_upsert", "voucher": { ... } }` | Marketing or Super Admin Firebase ID token |
| `admin_generate` | `{ "action": "admin_generate", "prefix": "...", "count": 1, "template": { ... } }` | Marketing or Super Admin Firebase ID token |
| `admin_list` | `{ "action": "admin_list" }` | Marketing or Super Admin Firebase ID token |
| `admin_report` | `{ "action": "admin_report" }` | Marketing or Super Admin Firebase ID token |
| `lifecycle` | `{ "action": "lifecycle" }` | Dedicated `VOUCHER_LIFECYCLE_SECRET` bearer secret |

Firebase ID tokens are verified against Firebase Secure Token JWKS, issuer, audience, expiry, issued-at and auth-time claims inside the Edge Function. The Supabase gateway JWT check is disabled only for this function because the handler performs that verification itself.

## Required Supabase Edge Function secrets

Before deployment, confirm the project has:

- `FIREBASE_PROJECT_ID=desapay-9918f` (optional; the function has this default).
- `FIREBASE_SERVICE_ACCOUNT_JSON` **or** the existing alias `FIREBASE_CS_SERVICE_ACCOUNT_JSON`. It must contain a service-account JSON whose identity has the minimum Firestore/Datastore read-write permissions required for `vouchers`, `voucher_claims`, `voucher_claim_limits`, `voucher_device_claim_limits`, `users`, and `audit_logs`.
- `VOUCHER_LIFECYCLE_SECRET`: a separately generated high-entropy secret used only by the scheduled lifecycle invocation.

Never commit any of these values or expose them to the Flutter app.

## Lifecycle scheduling

The `lifecycle` action is implemented but **not scheduled by this PR**. Configure Supabase Cron only after deploying the function and storing `VOUCHER_LIFECYCLE_SECRET` in the server-side secret store/Vault. The scheduled POST must send:

- URL: `https://sukqrxsolvukqunrurfw.supabase.co/functions/v1/vouchers`
- Header: `Authorization: Bearer <VOUCHER_LIFECYCLE_SECRET>`
- Header: `Content-Type: application/json`
- Body: `{"action":"lifecycle"}`
- Schedule: every 15 minutes, timezone Asia/Jakarta.

Do not put the literal secret into SQL, GitHub, or this document. Verify the schedule with a controlled test and confirm lifecycle logs before declaring this handler operational.

## Cutover checklist

1. Deploy the Edge Function with `verify_jwt=false` after required secrets are present.
2. Verify unauthenticated, malformed, expired-token, and email-unverified requests are rejected.
3. Verify a verified user can list claims and claim a voucher; repeat concurrent claims to confirm quota remains atomic.
4. Verify Marketing access and Super Admin TOTP enforcement on admin actions.
5. Flutter Admin Voucher page now calls `admin_upsert`, `admin_generate`, `admin_list`, and `admin_report` through `VoucherBackendService`; user flows call `claim` and `list_my`. Confirm admin web build and role/TOTP behavior in staging.
6. Configure and test Supabase Cron for lifecycle refresh.
7. Observe production traffic and only then plan removal of Firebase callable handlers. Do not deploy Firebase Functions on Spark.

This document does not authorize a production deployment or database cutover.
