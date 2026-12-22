# DesaPay — Inventaris Migrasi 56 Firebase Handlers ke Supabase Edge Functions

Tanggal audit: 2026-12-22  
Basis audit: `main` pada commit `36e69ebc6caff80c09d5c6011a098cf961e7b652`.  
Target arsitektur: Firebase Spark untuk Authentication, FCM, dan Firestore yang masih dibutuhkan; seluruh server-side business handlers dipindahkan bertahap ke Supabase Edge Functions.

## Ringkasan terverifikasi

- Ditemukan **56 ekspor handler** dari 8 modul Firebase Functions.
- Supabase project saat audit memiliki **9 Edge Functions berstatus ACTIVE**: `admin-cs`, `health`, `payment-webhook`, `pin`, `publish-notification`, `register-device`, `request-withdrawal`, `send-announcement`, dan `send-complaint-push`.
- Nama yang mirip tidak otomatis berarti implementasinya setara. Setiap pasangan harus diaudit kontrak input/output, autentikasi Firebase ID token, otorisasi admin/TOTP, database yang disentuh, idempotensi, retry, dan efek samping sebelum status migrasi dinaikkan.
- Pemetaan saat ini: 34 dari 56 handler sudah memiliki pengganti Supabase dalam source aktif atau PR migrasi; 22 handler masih memerlukan migrasi. Angka 34 tidak berarti seluruhnya sudah merge/deploy atau lolos staging.
- PR terkait: #54 (voucher, merged), #56 (pricing, draft), #57 (admin/CS, draft), #58 (PPOB read-only/fondasi, draft), #60 (Flutter caller, draft).
- Dokumen ini adalah inventaris, bukan klaim bahwa 56 handler sudah dipindahkan.

## Daftar induk

| Handler Firebase | Sumber | Pengganti Supabase | Status |
|---|---|---|---|
| `adminAdjustBalance` | `functions/index.js` | Belum dipastikan | Belum dipindahkan — perubahan ledger produksi; menunggu desain/cutover saldo |
| `digiflazzPriceList` | `functions/index.js` | Belum dipastikan | `digiflazz-admin.price_list` di PR #58; client PR #60; belum merge/deploy |
| `digiflazzCekSaldo` | `functions/index.js` | Belum dipastikan | `digiflazz-admin.balance` di PR #58; client PR #60; belum merge/deploy |
| `digiflazzKirimTransaksi` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `digiflazzCekTransaksi` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `reconcileLegacyDigiflazzTransactions` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `digiflazzMintaDeposit` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `tripayCallback` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `edpoinTransactionRequest` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `requestWithdrawal` | `functions/index.js` | Belum dipastikan | Edge Function `request-withdrawal` aktif; parity/ledger audit tetap diperlukan |
| `adminReviewWithdrawal` | `functions/index.js` | Belum dipastikan | Belum dipindahkan — keputusan/refund saldo; menunggu cutover ledger |
| `belanjakuCreateOrder` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `belanjakuAdminProcessOrder` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `belanjakuCourierUpdateOrder` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `belanjakuAdminSetCourierRole` | `functions/index.js` | Belum dipastikan | `admin-operations.set_courier_role` di PR #57; client caller dipindah; belum merge/deploy |
| `belanjakuSetRelease` | `functions/index.js` | Belum dipastikan | `admin-operations.set_belanjaku_release` di PR #57; client caller dipindah; belum merge/deploy |
| `adminGetDailyKpis` | `functions/index.js` | Belum dipastikan | Belum dipindahkan — perlu agregasi setara dan role-scoped |
| `adminListProducts` | `functions/index.js` | Belum dipastikan | `admin-operations.list_products` di PR #57; cursor pagination + mapper diuji; belum merge/deploy |
| `adminUpsertVoucher` | `functions/voucherFunctions.js` | Belum dipastikan | `vouchers.admin_upsert` di PR #54 merged; deployment/staging belum diverifikasi |
| `adminGenerateVoucherCodes` | `functions/voucherFunctions.js` | Belum dipastikan | `vouchers.admin_generate` di PR #54 merged; deployment/staging belum diverifikasi |
| `adminListVouchers` | `functions/voucherFunctions.js` | Belum dipastikan | `vouchers.admin_list` di PR #54 merged; deployment/staging belum diverifikasi |
| `adminGetVoucherReport` | `functions/voucherFunctions.js` | Belum dipastikan | `vouchers.admin_report` di PR #54 merged; deployment/staging belum diverifikasi |
| `claimVoucher` | `functions/voucherFunctions.js` | Belum dipastikan | `vouchers.claim` di PR #54 merged; deployment/staging belum diverifikasi |
| `listMyVouchers` | `functions/voucherFunctions.js` | Belum dipastikan | `vouchers.list_my` di PR #54 merged; deployment/staging belum diverifikasi |
| `refreshVoucherLifecycle` | `functions/voucherFunctions.js` | Belum dipastikan | `vouchers.lifecycle` di PR #54 merged; deployment/staging belum diverifikasi |
| `belanjakuListCourierCandidates` | `functions/adminFunctions.js` | Belum dipastikan | `admin-operations.courier_candidates` di PR #57; client caller dipindah; belum merge/deploy |
| `adminSetRole` | `functions/adminFunctions.js` | Belum dipastikan | `admin-operations.set_role` di PR #57; client caller dipindah; belum merge/deploy |
| `adminListAuditLogs` | `functions/adminFunctions.js` | Belum dipastikan | `admin-operations.audit_logs` di PR #57; client caller dipindah; belum merge/deploy |
| `adminCsReplyComplaint` | `functions/csFunctions.js` | Belum dipastikan | `admin-cs.reply` di PR #57; belum merge/deploy |
| `adminCsUpdateComplaint` | `functions/csFunctions.js` | Belum dipastikan | `admin-cs.update` di PR #57; belum merge/deploy |
| `adminCsComplaintReport` | `functions/csFunctions.js` | Belum dipastikan | `admin-cs.report` di PR #57; belum merge/deploy |
| `adminCsGetComplaintContext` | `functions/csFunctions.js` | Belum dipastikan | `admin-cs.context` di PR #57; belum merge/deploy |
| `adminCsRequestRefund` | `functions/csFunctions.js` | Belum dipastikan | Belum dipindahkan — refund CS tetap fail-closed/legacy; butuh ledger workflow |
| `adminCsRecheckDigiflazzStatus` | `functions/csFunctions.js` | Belum dipastikan | Belum dipindahkan — perlu adapter status + transaction ownership/idempotency |
| `pinHasPin` | `functions/pinFunctions.js` | Belum dipastikan | `pin.status` di Edge Function `pin` aktif |
| `pinCreate` | `functions/pinFunctions.js` | Belum dipastikan | `pin.create` di Edge Function `pin` aktif |
| `pinVerify` | `functions/pinFunctions.js` | Belum dipastikan | `pin.verify` di Edge Function `pin` aktif |
| `pinChange` | `functions/pinFunctions.js` | Belum dipastikan | `pin.change` di Edge Function `pin` aktif |
| `pinAuthorizePurchase` | `functions/pinFunctions.js` | Belum dipastikan | Belum dipindahkan — pembelian PPOB tetap fail-closed sampai otorisasi PIN + reservation atomik |
| `pinAuthorizeBelanjaku` | `functions/pinFunctions.js` | Belum dipastikan | Belum dipindahkan — checkout Belanjaku tetap fail-closed sampai otorisasi + order atomik |
| `adminSyncDigiflazzProducts` | `functions/pricingFunctions.js` | Belum dipastikan | `pricing.sync_products` di PR #56; client PR #60; belum merge/deploy |
| `adminListPricingProducts` | `functions/pricingFunctions.js` | Belum dipastikan | `pricing.admin_list_products` di PR #56; client PR #60; belum merge/deploy |
| `getCatalogPrices` | `functions/pricingFunctions.js` | Belum dipastikan | `pricing.catalog_prices` di PR #56; client PR #60; belum merge/deploy |
| `adminPreviewPricing` | `functions/pricingFunctions.js` | Belum dipastikan | `pricing.preview_pricing` di PR #56; client PR #60; belum merge/deploy |
| `adminApplyPricing` | `functions/pricingFunctions.js` | Belum dipastikan | `pricing.apply_pricing` di PR #56; client PR #60; belum merge/deploy |
| `adminRollbackPricing` | `functions/pricingFunctions.js` | Belum dipastikan | `pricing.rollback_pricing` di PR #56; client PR #60; belum merge/deploy |
| `adminSetProductActive` | `functions/pricingFunctions.js` | Belum dipastikan | `pricing.set_product_active` di PR #56; client PR #60; belum merge/deploy |
| `adminUpdateProductDisplay` | `functions/pricingFunctions.js` | Belum dipastikan | `pricing.update_product_display` di PR #56; client PR #60; belum merge/deploy |
| `adminSetSkuMargin` | `functions/pricingFunctions.js` | Belum dipastikan | `pricing.set_sku_margin` di PR #56; client PR #60; belum merge/deploy |
| `adminPreviewProductImport` | `functions/pricingFunctions.js` | Belum dipastikan | `pricing.preview_product_import` di PR #56; client PR #60; belum merge/deploy |
| `adminApplyProductImport` | `functions/pricingFunctions.js` | Belum dipastikan | `pricing.apply_product_import` di PR #56; client PR #60; belum merge/deploy |
| `adminListPriceHistory` | `functions/pricingFunctions.js` | Belum dipastikan | `pricing.list_price_history` di PR #56; client PR #60; belum merge/deploy |
| `processTransactionRequest` | `functions/transactionFlow.js` | Belum dipastikan | Belum diaudit |
| `reconcileDigiflazzTransactions` | `functions/transactionFlow.js` | Belum dipastikan | Belum diaudit |
| `digiflazzWebhook` | `functions/transactionFlow.js` | Belum dipastikan | Belum diaudit |
| `bridgeTransactionNotification` | `functions/notificationBridge.js` | Belum dipastikan | Belum diaudit |

## Pemetaan Edge Functions yang sudah ada

| Edge Function aktif | Area kandidat | Status verifikasi |
|---|---|---|
| `health` | Health check | Bukan pengganti business handler |
| `pin` | Enam handler PIN | Perlu audit endpoint/action satu per satu |
| `request-withdrawal` | `requestWithdrawal` | Perlu audit kontrak dan alur ledger |
| `payment-webhook` (ada di repo; tidak muncul pada daftar ACTIVE Supabase saat audit) | `tripayCallback` | Belum terverifikasi aktif; perlu audit signature, idempotensi, dan rekonsiliasi |
| `admin-cs` | Enam handler CS | Perlu audit cakupan action dan refund |
| `publish-notification` | Publikasi notifikasi | Perlu audit pemanggil dan otorisasi |
| `send-announcement` | Pengumuman | Perlu audit jalur inbox + FCM |
| `send-complaint-push` | Push keluhan | Perlu audit pemanggil |
| `register-device` | Registrasi token perangkat | Perlu audit kepemilikan token |
| `unregister-device` | Hapus token perangkat | Perlu audit kepemilikan token |

Catatan: daftar API Supabase berisi tepat sembilan fungsi ACTIVE: `request-withdrawal`, `send-complaint-push`, `unregister-device`, `health`, `publish-notification`, `admin-cs`, `register-device`, `send-announcement`, dan `pin`. `payment-webhook` ditemukan sebagai source code di repo, tetapi tidak muncul pada daftar ACTIVE; status deploy-nya harus diperiksa sebelum dipakai. **Jangan menganggap source code di repo sebagai bukti fungsi sudah aktif.**

## Urutan migrasi dan gerbang keselamatan

1. **Inventaris & kontrak** — petakan seluruh ekspor, pemanggil Flutter/Admin, koleksi Firestore/tabel PostgreSQL, secrets, dan webhook.
2. **Area non-ledger** — migrasikan handler yang tidak mengubah saldo, PIN, pembayaran, atau transaksi finansial; uji integrasi dan akses.
3. **Voucher & katalog/pricing** — verifikasi sumber data, klaim atomik, batas per pengguna/perangkat, email verification di sisi server, serta konsistensi harga.
4. **Admin & CS** — pertahankan custom claim `adminRole=super_admin` dan bukti TOTP; uji deny-by-default dan audit log.
5. **PPOB/Digiflazz/TriPay** — uji signature webhook, idempotency key, status UNKNOWN, retry, serta rekonsiliasi tanpa transaksi ganda.
6. **Saldo/PIN/withdrawal** — terakhir, hanya setelah audit kesetaraan dan staging reconciliation. Tidak ada cutover produksi dalam inventaris ini.
7. **Penghapusan Firebase Functions** — hanya setelah seluruh pemanggil berpindah, observabilitas membuktikan tidak ada trafik lama, dan CI/test lulus.

## Aturan status

- `Belum dipastikan`: belum ada bukti pengganti setara.
- `Sedang dimigrasikan`: implementasi dan pengalihan pemanggil sedang dikerjakan di branch/PR.
- `Lulus uji`: tes unit, integrasi, keamanan, dan kontrak lulus; belum otomatis berarti produksi.
- `Selesai`: pemanggil lama sudah dialihkan, tidak ada ketergantungan Firebase Functions, CI hijau, dan verifikasi staging selesai.

## Batas aman

- Jangan deploy Firebase Functions (Firebase Spark tidak mendukung deployment Cloud Functions).
- Jangan mengubah atau cutover saldo/ledger, PIN produksi, TriPay, Digiflazz, TOTP/admin, atau migrasi database produksi sebagai bagian inventaris ini.
- Jangan menaruh secret, token, private key, atau nilai dummy di repository.
- Jangan menghapus folder `functions/` sebelum semua pemanggil lama terbukti tidak digunakan.
