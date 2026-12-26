# Checklist Migrasi Zero-Miss: Firebase Cloud Functions → Supabase Edge Functions (Free Tier)

Gunakan daftar ini untuk memastikan **seluruh 45+ export di `functions/`** sudah terganti di Supabase sebelum folder `functions/` dipensiunkan.

## Keputusan Arsitektur
- **Edpoin (`edpoinTransactionRequest`)**: Dipensiunkan — fokus pada **Digiflazz**.
- **15 Trigger Audit Admin (`auditAdminFirestoreWrite1..15`)**: Diganti helper `supabase/functions/_shared/audit.ts` + tabel append-only `public.admin_audit_logs`.
- **2 Cron Rekonsiliasi (`onSchedule`)**: Diganti **Supabase `pg_cron` tiap 5 menit** memanggil `reconcile-digiflazz` memakai secret internal (`RECONCILE_CRON_SECRET`).
- **CSP `firebase.json`**: `https://*.cloudfunctions.net` dihapus, diganti `https://*.supabase.co wss://*.supabase.co`.

## Matriks Audit Lengkap
| Domain | Fungsi Lama (`functions/`) | Jumlah | Pengganti Supabase | Status |
| :--- | :--- | :---: | :--- | :--- |
| PIN & Otorisasi | `pinHasPin`, `pinCreate`, `pinVerify`, `pinChange`, `pinAuthorizePurchase`, `pinAuthorizeBelanjaku` | 6 | Edge Function `pin` + `pin_authorizations` | Verifikasi PR #62 |
| Dompet & Penarikan | `requestWithdrawal`, `adminReviewWithdrawal`, `adminAdjustBalance` | 3 | `request-withdrawal` + Edge Function review & adjust | Verifikasi PR #62 |
| Belanjaku & Kurir | `belanjakuCreateOrder`, `belanjakuAdminProcessOrder`, `belanjakuCourierUpdateOrder`, `belanjakuAdminSetCourierRole`, `belanjakuSetRelease`, `belanjakuListCourierCandidates` | 6 | Edge Functions Belanjaku/Kurir/Admin | Verifikasi PR #62 |
| Transaksi PPOB & Trigger | `processTransactionRequest` (trigger `transaction_requests`) + `digiflazzKirimTransaksi` | 2 | 1 Edge Function transaksi PPOB atomik (hapus write client `transaction_requests`) | PR #63 |
| Notifikasi Transaksi | `bridgeTransactionNotification` (trigger `transactions`) | 1 | Tulis langsung ke `app_notifications` dari Edge Function transaksi, `digiflazz-webhook`, & rekonsiliasi | PR #63 |
| Digiflazz Admin | `digiflazzPriceList`, `digiflazzCekSaldo`, `digiflazzCekTransaksi`, `digiflazzMintaDeposit` (+ perbaikan bug cek status deposit) | 4 | Edge Function admin Digiflazz | Verifikasi PR #62 / PR #63 |
| Webhook Eksternal | `digiflazzWebhook`, `tripayCallback` | 2 | `supabase/functions/digiflazz-webhook` & `payment-webhook` | Blueprint siap di workspace |
| Cron Terjadwal | `reconcileDigiflazzTransactions`, `reconcileLegacyDigiflazzTransactions` | 2 | `supabase/functions/reconcile-digiflazz` + `pg_cron` 5 menit | Blueprint siap di workspace |
| Pricing Engine (F4) | `adminSyncDigiflazzProducts`, `adminListPricingProducts`, `getCatalogPrices`, `adminPreviewPricing`, `adminApplyPricing`, `adminRollbackPricing`, `adminSetProductActive`, `adminUpdateProductDisplay`, `adminSetSkuMargin`, `adminPreviewProductImport`, `adminApplyProductImport`, `adminListPriceHistory` | 12 | Verifikasi 1-per-1 di Edge Function pricing PR #62 | Verifikasi PR #62 |
| Admin, KPI & Produk | `adminSetRole`, `adminListAuditLogs`, `adminGetDailyKpis`, `adminListProducts` | 4 | Edge Functions admin (+ TOTP `super_admin`) | Verifikasi PR #62 |
| Audit Trigger Admin | `auditAdminFirestoreWrite1..15` | 15 | `public.admin_audit_logs` + `_shared/audit.ts` | Blueprint siap di workspace |
| Provider Lama | `edpoinTransactionRequest` | 1 | Dipensiunkan | Selesai diputuskan |

## Catatan Keamanan Penting
- Pastikan **seluruh Edge Function admin** memanggil `recordAdminAudit` dari `_shared/audit.ts` pada setiap operasi tulis (user, produk, pricing, promo, pengumuman, banner, menu, layout, mutasi bank, Belanjaku, voucher, penarikan, role).
- Pastikan **workflow deploy Supabase** di `.github/workflows/` mendaftarkan fungsi baru (`digiflazz-webhook`, `reconcile-digiflazz`, `publish-notification`, dll.).
- Jangan aktifkan secret dummy atau pembayaran TriPay/Digiflazz asli sebelum kredensial valid dimasukkan manual di Supabase Dashboard.
