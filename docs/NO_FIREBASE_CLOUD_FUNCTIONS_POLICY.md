# DesaPay — Kebijakan Penghapusan Firebase Cloud Functions

Tanggal audit: 22 Desember 2026  
Basis pemeriksaan: branch `main`, commit `405862d7d1dd9769e05654256350940acb688f75`.

## Sasaran final

DesaPay tidak boleh memiliki Firebase Cloud Functions sebagai runtime, deployment target, atau dependency aplikasi. Backend server-side bisnis dipindahkan ke Supabase Edge Functions pada Supabase Free. Firebase Spark dipertahankan hanya untuk layanan yang memang diperlukan: Authentication, FCM, dan Firestore legacy selama masa migrasi. Tidak menggunakan Firebase Blaze, Cloud Functions, VPS, atau secret dummy.

## Hasil audit yang ditemukan

Audit repository pada tanggal di atas menemukan:

1. Direktori `functions/` masih ada dan berisi bootstrap, `index.js`, `transactionFlow.js`, `transactionProcessor.js`, `pinFunctions.js`, `pricingFunctions.js`, `voucherFunctions.js`, `adminFunctions.js`, `csFunctions.js`, `notificationBridge.js`, dan skrip admin.
2. `functions/package.json` masih memiliki dependency `firebase-functions` dan `firebase-admin`. Perintah deploy langsung Firebase Functions telah dihapus dari scripts pada branch migrasi ini; jangan mengembalikannya.
3. Flutter `pubspec.yaml` masih memiliki dependency `cloud_functions`.
4. Pemanggil callable Firebase masih ditemukan sekurangnya pada:
   - `lib/services/digiflazz_service.dart`
   - `lib/services/transaction_request_service.dart`
   - `lib/services/firestore_service.dart`
   - `lib/screens/admin/admin_main_dashboard_screen.dart`
   - `lib/admin/admin_app.dart`
   - `lib/admin/admin_pricing_page.dart`
   - `lib/screens/admin/courier_management_screen.dart`
   - `lib/screens/belanjaku/checkout_screen.dart`
   - `lib/screens/belanjaku/admin/admin_orders_screen.dart`
   - `lib/screens/belanjaku/admin/admin_belanjaku_dashboard_screen.dart`
   - `lib/screens/belanjaku/courier_home_screen.dart`
5. `firebase.json` masih mengizinkan `*.cloudfunctions.net` dalam Content-Security-Policy. Ini harus dihapus setelah seluruh caller dipindahkan.
6. Tidak ditemukan workflow GitHub yang menjalankan `firebase deploy --only functions` pada workflow directory yang diperiksa. File `.github/workflows/deploy-functions.yml` ternyata bernama menyesatkan: isinya men-deploy Supabase Edge Functions, bukan Firebase Functions.
7. Proyek Supabase saat diperiksa memiliki 9 Edge Functions ACTIVE: `register-device`, `admin-cs`, `send-announcement`, `pin`, `health`, `publish-notification`, `send-complaint-push`, `request-withdrawal`, dan `unregister-device`.

## Batas bukti

Pemeriksaan GitHub membuktikan source dan caller yang masih ada di repository. Pemeriksaan Supabase membuktikan daftar Edge Functions aktif di Supabase. Koneksi Firebase project inventory/deployment tidak tersedia dalam sesi audit ini, sehingga status fungsi yang mungkin masih aktif di Google Cloud/Firebase project belum dapat dipastikan atau dihapus dari sini. Jangan menyatakan project Firebase sudah kosong berdasarkan pemeriksaan source code saja.

## Urutan wajib sebelum penghapusan source lama

1. Migrasikan seluruh 56 ekspor handler lama dan semua pemanggil Flutter/Admin ke Supabase Edge Functions atau implementasi non-Functions yang aman.
2. Cocokkan kontrak request/response, Firebase ID token, current custom claims + TOTP, Firestore/Postgres data, retry/idempotency, audit, notifikasi, dan semua efek samping.
3. Khusus transaksi finansial: jangan cutover sebelum atomic idempotency, reservation, PIN one-time authorization, provider attempts, UNKNOWN/MANUAL_REVIEW, dan ledger reversal teruji.
4. Pindahkan seluruh caller dan jalankan pencarian repository untuk `cloud_functions`, `FirebaseFunctions`, `httpsCallable`, `firebase-functions`, `onCall`, `onRequest`, `onSchedule`, serta deployment Firebase Functions.
5. Setelah tidak ada caller, hapus dependency Flutter `cloud_functions`, seluruh source/runtime `functions/`, dependency Node `firebase-functions`, dan allowlist `*.cloudfunctions.net` dari CSP. Pertahankan `firebase-admin` hanya bila skrip administratif lokal yang terdokumentasi masih benar-benar memerlukannya; skrip lokal bukan Cloud Function.
6. Verifikasi build Android Release, Admin Web, seluruh unit/integration tests, Security Rules, dan runtime Supabase.
7. Dengan akses Firebase project yang sah, inventarisasi semua deployed Cloud Functions di semua region, traffic, trigger, scheduler, dan event sources. Hentikan pemanggil lama lebih dahulu, lalu hapus fungsi yang sudah terbukti tidak dipakai. Jangan menghapus secara massal tanpa daftar dan pemetaan.
8. Ulangi pemeriksaan project Firebase sampai daftar Cloud Functions deployed kosong, dan ulangi pencarian source/caller sampai tidak ada referensi runtime.

## Definisi selesai

Migrasi baru boleh disebut selesai jika:
- Tidak ada source Cloud Function yang dapat dideploy dari repository.
- Tidak ada Firebase callable client dependency atau caller.
- Tidak ada workflow/script Firebase Functions deployment.
- Tidak ada deployed Firebase Cloud Functions di project, seluruh region, termasuk scheduler dan trigger.
- Seluruh kebutuhan backend berjalan pada Supabase Edge Functions atau layanan Firebase Spark yang bukan Cloud Functions.
- CI dan tes staging lulus, serta tidak ada data/ledger produksi yang berubah tanpa cutover terkontrol.

**Status saat audit: BELUM SELESAI.** Ini adalah PR pengamanan awal, bukan klaim penghapusan total.
