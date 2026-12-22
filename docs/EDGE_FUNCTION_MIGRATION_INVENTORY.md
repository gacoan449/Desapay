# DesaPay — Inventaris Migrasi 56 Firebase Handlers ke Supabase Edge Functions

Tanggal audit: 2026-12-22  
Basis audit: `main` pada commit `36e69ebc6caff80c09d5c6011a098cf961e7b652`.  
Target arsitektur: Firebase Spark untuk Authentication, FCM, dan Firestore yang masih dibutuhkan; seluruh server-side business handlers dipindahkan bertahap ke Supabase Edge Functions.

## Ringkasan terverifikasi

- Ditemukan **56 ekspor handler** dari 8 modul Firebase Functions.
- Supabase project saat audit memiliki **9 Edge Functions berstatus ACTIVE**: `admin-cs`, `health`, `payment-webhook`, `pin`, `publish-notification`, `register-device`, `request-withdrawal`, `send-announcement`, dan `send-complaint-push`.
- Nama yang mirip tidak otomatis berarti implementasinya setara. Setiap pasangan harus diaudit kontrak input/output, autentikasi Firebase ID token, otorisasi admin/TOTP, database yang disentuh, idempotensi, retry, dan efek samping sebelum status migrasi dinaikkan.
- Dokumen ini adalah inventaris, bukan klaim bahwa 56 handler sudah dipindahkan.

## Daftar induk

| Handler Firebase | Sumber | Pengganti Supabase | Status |
|---|---|---|---|
| `adminAdjustBalance` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `digiflazzPriceList` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `digiflazzCekSaldo` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `digiflazzKirimTransaksi` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `digiflazzCekTransaksi` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `reconcileLegacyDigiflazzTransactions` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `digiflazzMintaDeposit` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `tripayCallback` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `edpoinTransactionRequest` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `requestWithdrawal` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `adminReviewWithdrawal` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `belanjakuCreateOrder` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `belanjakuAdminProcessOrder` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `belanjakuCourierUpdateOrder` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `belanjakuAdminSetCourierRole` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `belanjakuSetRelease` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `adminGetDailyKpis` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `adminListProducts` | `functions/index.js` | Belum dipastikan | Belum diaudit |
| `adminUpsertVoucher` | `functions/voucherFunctions.js` | `vouchers.admin_upsert` | PR #54 merged; staging belum diverifikasi |
| `adminGenerateVoucherCodes` | `functions/voucherFunctions.js` | `vouchers.admin_generate` | PR #54 merged; staging belum diverifikasi |
| `adminListVouchers` | `functions/voucherFunctions.js` | `vouchers.admin_list` | PR #54 merged; staging belum diverifikasi |
| `adminGetVoucherReport` | `functions/voucherFunctions.js` | `vouchers.admin_report` | PR #54 merged; staging belum diverifikasi |
| `claimVoucher` | `functions/voucherFunctions.js` | `vouchers.claim` | PR #54 merged; staging belum diverifikasi |
| `listMyVouchers` | `functions/voucherFunctions.js` | `vouchers.list_my` | PR #54 merged; staging belum diverifikasi |
| `refreshVoucherLifecycle` | `functions/voucherFunctions.js` | `vouchers.lifecycle` | PR #54 merged; Cron/staging belum diverifikasi |
| `belanjakuListCourierCandidates` | `functions/adminFunctions.js` | `admin-operations.courier_candidates` | PR #57 draft; CI berjalan, staging pending |
| `adminSetRole` | `functions/adminFunctions.js` | `admin-operations.set_role` | PR #57 draft; CI berjalan, Identity Platform staging pending |
| `adminListAuditLogs` | `functions/adminFunctions.js` | `admin-operations.audit_logs` | PR #57 draft; CI berjalan, staging pending |
| `adminCsReplyComplaint` | `functions/csFunctions.js` | `admin-cs.reply` | Sudah dipanggil dari Supabase; parity staging pending |
| `adminCsUpdateComplaint` | `functions/csFunctions.js` | `admin-cs.update` | Sudah dipanggil dari Supabase; parity staging pending |
| `adminCsComplaintReport` | `functions/csFunctions.js` | `admin-cs.report` | Sudah dipanggil dari Supabase; parity staging pending |
| `adminCsGetComplaintContext` | `functions/csFunctions.js` | `admin-cs.context` | Sudah dipanggil dari Supabase; parity staging pending |
| `adminCsRequestRefund` | `functions/csFunctions.js` | `admin-cs.refund_request` | Implementasi Edge Function ada; audit parity ditunda ke batch refund/transaksi |
| `adminCsRecheckDigiflazzStatus` | `functions/csFunctions.js` | `admin-cs.recheck_provider` | Implementasi Edge Function ada; audit parity ditunda ke batch provider/transaksi |
| `pinHasPin` | `functions/pinFunctions.js` | Belum dipastikan | Belum diaudit |
| `pinCreate` | `functions/pinFunctions.js` | Belum dipastikan | Belum diaudit |
| `pinVerify` | `functions/pinFunctions.js` | Belum dipastikan | Belum diaudit |
| `pinChange` | `functions/pinFunctions.js` | Belum dipastikan | Belum diaudit |
| `pinAuthorizePurchase` | `functions/pinFunctions.js` | Belum dipastikan | Belum diaudit |
| `pinAuthorizeBelanjaku` | `functions/pinFunctions.js` | Belum dipastikan | Belum diaudit |
| `adminSyncDigiflazzProducts` | `functions/pricingFunctions.js` | `pricing.sync_products` | PR #56 draft; CI hijau, staging Digiflazz pending |
| `adminListPricingProducts` | `functions/pricingFunctions.js` | `pricing.admin_list_products` | PR #56 draft; CI hijau, staging pending |
| `getCatalogPrices` | `functions/pricingFunctions.js` | `pricing.catalog_prices` | PR #56 draft; CI hijau, parity staging pending |
| `adminPreviewPricing` | `functions/pricingFunctions.js` | `pricing.preview_pricing` | PR #56 draft; CI hijau, parity staging pending |
| `adminApplyPricing` | `functions/pricingFunctions.js` | `pricing.apply_pricing` | PR #56 draft; CI hijau, multi-batch retry test pending |
| `adminRollbackPricing` | `functions/pricingFunctions.js` | `pricing.rollback_pricing` | PR #56 draft; CI hijau, parity staging pending |
| `adminSetProductActive` | `functions/pricingFunctions.js` | `pricing.set_product_active` | PR #56 draft; CI hijau, parity staging pending |
| `adminUpdateProductDisplay` | `functions/pricingFunctions.js` | `pricing.update_product_display` | PR #56 draft; CI hijau, parity staging pending |
| `adminSetSkuMargin` | `functions/pricingFunctions.js` | `pricing.set_sku_margin` | PR #56 draft; CI hijau, parity staging pending |
| `adminPreviewProductImport` | `functions/pricingFunctions.js` | `pricing.preview_product_import` | PR #56 draft; CI hijau, import staging pending |
| `adminApplyProductImport` | `functions/pricingFunctions.js` | `pricing.apply_product_import` | PR #56 draft; CI hijau, import staging pending |
| `adminListPriceHistory` | `functions/pricingFunctions.js` | `pricing.list_price_history` | PR #56 draft; CI hijau, parity staging pending |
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
