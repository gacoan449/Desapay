# Pricing & Katalog Digiflazz — Migrasi ke Supabase Edge Functions

## Basis dan tujuan

- Repository: `gacoan449/Desapay`
- Base branch untuk pekerjaan bertahap: `migration/pricing-catalog-supabase`
- Base commit: `5e7db9d7bf62e53b44e45abfed28b568fd9d9d07` (stacked di atas PR #54 agar helper Firebase JWT/Firestore REST tersedia).
- Project Supabase: `sukqrxsolvukqunrurfw`
- Project Firebase: `desapay-9918f`
- Target: Firebase Spark + Supabase Free; tidak memakai Firebase Blaze, Firebase Cloud Functions, atau VPS untuk backend baru.

F4 yang sudah ada di `main` tetap menjadi spesifikasi perilaku. Pekerjaan ini memindahkan implementasi backend dan pemanggil kliennya, bukan membuat mesin harga kedua.

## Inventory callable F4 yang perlu dipindahkan

1. `adminSyncDigiflazzProducts` → `sync_products`
2. `adminListPricingProducts` → `admin_list_products`
3. `getCatalogPrices` → `catalog_prices` (read-only)
4. `adminPreviewPricing` → `preview_pricing`
5. `adminApplyPricing` → `apply_pricing`
6. `adminRollbackPricing` → `rollback_pricing`
7. `adminSetProductActive` → `set_product_active`
8. `adminUpdateProductDisplay` → `update_product_display`
9. `adminSetSkuMargin` → `set_sku_margin`
10. `adminPreviewProductImport` → `preview_product_import`
11. `adminApplyProductImport` → `apply_product_import`
12. `adminListPriceHistory` → `list_price_history`

Internal `trustedPrice` / `computeProductPrice` are not public admin actions. Transaction price enforcement is a separate release gate: preserve the existing expected-price equality contract and do not change PIN authorization, debit, refund, ledger, or provider transaction execution in this migration.

## Perilaku F4 yang wajib dipertahankan

- Rule precedence: SKU > brand > category > global > legacy sellingPrice > cost + legacy margin.
- Member tiers: Silver, Gold, Platinum, Diamond; integer rupiah; rounding 0 / Rp100 / Rp500.
- Scheduled rules, promo/display metadata, labels, order, preview/apply, price history, optimistic-version rollback.
- Prevent selling below provider cost; provider-unavailable handling; `disableLossProducts` semantics.
- Digiflazz prepaid price-list signature: MD5(username + API key + `pricelist`).
- Provider sync must preserve configured margins, labels, display order, and promo fields; reject empty/malformed provider lists without replacing the last good catalog.
- Transactional sync lock with expiry; concurrent sync returns a skipped/in-progress result.
- Read-only catalog price lookup must not write product documents or disable products.
- Client must never receive Digiflazz credentials or service-account credentials.

## Security and architecture

- Verify Firebase ID tokens cryptographically inside the Edge Function using the shared Firebase JWT verifier.
- Finance access must preserve existing role and TOTP checks. Super Admin must have `adminRole=super_admin` and TOTP evidence; Finance role policy remains unchanged from F4.
- Store Digiflazz username/API key only in Supabase Edge Function secrets. No secrets in GitHub, Flutter, Firestore documents, or logs.
- Firestore access uses the shared server-side REST helper and least-privilege service-account identity.
- The Flutter admin and catalog callers must migrate to Supabase before legacy Firebase callable functions can be retired.
- Keep legacy callable code as compatibility/reference only during staged cutover; do not deploy Firebase Functions.

## Implementation order and acceptance gates

1. Port pure pricing calculations and validation; add deterministic Deno tests for precedence, member tiers, rounding, schedules, below-cost, and legacy fallback.
2. Port read-only catalog lookup and admin product listing; verify pagination, max 150 SKU batch, and per-member output parity.
3. Port Digiflazz sync with server-only secrets, strict response validation, preserved metadata, transactional lock, and tests for empty/invalid response and concurrent lock.
4. Port admin preview/apply, rollback, product status/display, SKU margin, Excel import preview/apply, and history with version/precondition checks and audit writes.
5. Migrate `AdminPricingPage`, `FirestoreService`, and every product screen caller to the Supabase function; remove callable references only after all callsites are verified.
6. Run Deno type-check/tests, Flutter tests/analyze, Admin Web build, and Release APK build. Keep PR open and do not merge/deploy without explicit approval.
7. Staging parity tests must compare catalog prices against the existing transaction trusted-price result for Silver/Gold/Platinum/Diamond. A mismatch must remain a hard rejection before PIN authorization is consumed or any debit occurs.

## Explicit exclusions

- No Firebase deploy and no Firebase Blaze upgrade.
- No changes to login, MFA, admin bootstrap, wallet balance, ledger, PIN, debit, refund, TriPay, Digiflazz transaction submission, or production data.
- No production cutover, secret creation, provider call, or Supabase deployment as part of code-only migration.
- No merge until all checks and staging gates are green and the user explicitly approves.


## Status implementasi PR #56 (22 Desember 2026)

Branch kerja: `migration/pricing-catalog-supabase`, bertumpu pada PR #54 untuk helper verifikasi Firebase JWT dan Firestore REST.

- Sudah ada router `supabase/functions/pricing/index.ts` dengan Firebase RS256 verification di handler.
- Sudah tersedia action route untuk 12 nama F4: `sync_products`, `admin_list_products`, `catalog_prices`, `preview_pricing`, `apply_pricing`, `rollback_pricing`, `set_product_active`, `update_product_display`, `set_sku_margin`, `preview_product_import`, `apply_product_import`, `list_price_history`.
- Caller `AdminPricingPage`, `FirestoreService`, dan toggle produk di admin dashboard sudah diarahkan ke `PricingBackendService`/Supabase.
- `supabase/config.toml` menetapkan `verify_jwt=false` untuk `pricing`; handler tetap memverifikasi Firebase ID token sendiri. Catalog read mengizinkan user login biasa; aksi admin memerlukan role Finance/Super Admin dan bukti TOTP.
- Workflow Deno terakhir yang terverifikasi hijau adalah commit `3f23459705236f0dbfd1bb934371cd245b0088dc` (type-check router, engine, dan lima tes engine). Perubahan setelah commit tersebut belum seluruhnya tercakup oleh run hijau; CI harus dijalankan ulang pada head terbaru.
- Belum ada staging parity test, Flutter analyze/test, Admin Web build, atau Release APK build yang terverifikasi.
- Belum dibuat secret, belum deploy Edge Function, belum ada panggilan provider, belum ada cutover produksi, belum merge.

**Peringatan review sebelum merge:** periksa batas paging katalog (maksimum 5.000 dokumen pada implementasi awal), batas aman refresh scope, perilaku batch multi-commit saat apply massal, serta parity data Firestore Timestamp/history dan scheduled rules. Jika katalog melampaui batas tersebut, action harus gagal jelas, bukan mengembalikan daftar parsial. Sinkronisasi provider memakai Firestore batchGet untuk membaca produk per chunk dan tetap belum boleh dijalankan sebelum secret dan staging disiapkan.

## Secret yang diperlukan saat staging (belum dibuat/diatur)

- `FIREBASE_SERVICE_ACCOUNT_JSON` (atau alias kompatibel `FIREBASE_CS_SERVICE_ACCOUNT_JSON`) untuk Firestore REST.
- `FIREBASE_WEB_API_KEY` untuk `accounts:lookup`, memeriksa custom claim terkini setelah Firebase JWT signature dan TOTP evidence diverifikasi. Tanpa ini, aksi admin fail-closed dengan HTTP 503.
- `DIGIFLAZZ_USERNAME` dan `DIGIFLAZZ_API_KEY` untuk sinkronisasi daftar harga prepaid.
- `FIREBASE_PROJECT_ID=desapay-9918f` opsional karena handler memiliki default project ID tersebut.

Semua nilai di atas harus disetel sebagai Supabase Edge Function secrets pada project staging/production yang disetujui, bukan disimpan dalam GitHub repository, APK, Firestore, atau log. Belum ada secret yang disetel oleh PR ini.
