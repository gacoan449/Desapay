# F3 — Admin Shell DesaPay

Status pada branch `feature/f3-admin-shell`: **fondasi portal web, autentikasi berbasis custom claims, role rules, tabel cursor, dan audit perubahan role telah dibuat. F3 belum boleh dianggap selesai/production-ready sampai CI, Firebase Emulator, MFA, konfigurasi Web, dan migrasi layar operasional diselesaikan.**

## Arsitektur

- Aplikasi pengguna: `lib/main.dart`. Tidak lagi mengimpor dashboard admin; akun dengan profil `role=admin` diarahkan ke halaman informasi dashboard web.
- Portal web: `lib/main_admin.dart` → `lib/admin/admin_app.dart`.
- Hosting: `firebase.json` menyajikan `build/web` dan rewrite SPA.
- Opsi Firebase Web dibaca dari `--dart-define` melalui `DefaultFirebaseOptions.web`; tidak ada service-account/private key di client.
- Modul Belanjaku yang sudah ada dimasukkan sebagai grup menu portal. Konsol lama hanya dapat dibuka oleh `super_admin` selama migrasi modul berlangsung.

## Role dan akses

| Custom claim `adminRole` | Area |
|---|---|
| `super_admin` | Semua menu, pengaturan, audit, dan manajemen role |
| `finance` | Produk PPOB, transaksi/ledger, penarikan, mutasi bank, saldo |
| `cs` | Keluhan, profil pengguna, KYC, transaksi untuk dukungan |
| `marketing` | Promo, pengumuman, tema, layout, menu, banner |
| `ops` | Device dan seluruh area Belanjaku |

UI menyembunyikan menu di luar role. Callable admin memeriksa custom claim dari Firebase Auth, bukan hanya field `users.role`. Aksi pengubahan role memakai `adminSetRole` dan hanya Super Admin dengan MFA. **Firestore Rules pada branch F3 sudah diperketat** agar akses langsung admin hanya untuk custom claim Super Admin dengan MFA. Rules belum dideploy; role finance/CS/marketing/ops harus memakai callable server sampai layar mereka dimigrasikan.

## Bootstrap admin pertama

Jangan mengubah custom claims dari browser atau menyimpan service-account JSON di repository.

1. Buat/konfirmasi akun Firebase Authentication admin dan pastikan dokumen `users/{uid}` sudah ada.
2. Dari workstation tepercaya dengan Firebase Admin SDK credentials, jalankan:
   ```bash
   GOOGLE_APPLICATION_CREDENTIALS=/path/aman/service-account.json \
     node functions/scripts/bootstrap-super-admin.js FIREBASE_AUTH_UID
   ```
3. Aktifkan TOTP MFA pada Firebase Authentication with Identity Platform menggunakan script functions/scripts/enable-totp-mfa.js dari lingkungan Admin SDK tepercaya.
4. Saat login portal pertama, Super Admin diarahkan ke pendaftaran TOTP. Tambahkan kunci rahasia yang ditampilkan ke Google Authenticator, Microsoft Authenticator, atau aplikasi TOTP kompatibel sebagai jenis Time-based, lalu masukkan kode enam digit. Email akun harus sudah terverifikasi.
5. Logout/login kembali dan masukkan kode TOTP agar token baru memuat adminRole=super_admin serta firebase.sign_in_second_factor=totp.
5. Gunakan menu **Peran Admin** untuk menetapkan role lain. Pengguna sasaran harus login ulang setelah role berubah.

**Penting:** `firestore.rules` pada branch ini mensyaratkan custom claim Super Admin dan MFA. Jangan deploy sebelum UID Super Admin diprovision melalui bootstrap tepercaya, MFA didaftarkan, dan pengujian Emulator lulus.

## Firebase Web dan Hosting

Tambahkan GitHub Actions repository secrets berikut:

- `FIREBASE_WEB_API_KEY`
- `FIREBASE_WEB_APP_ID` (daftarkan aplikasi Web di Firebase Console; jangan memakai Android App ID)
- `FIREBASE_AUTH_DOMAIN` (biasanya `<project-id>.firebaseapp.com`)
- `FIREBASE_SENDER_ID`
- `FIREBASE_PROJECT_ID`
- `STORAGE_BUCKET`
- `ADMIN_WEB_URL` (URL HTTPS hosting admin yang akan ditampilkan di APK)

Tambahkan domain Hosting ke Authentication → Settings → Authorized domains. CI membangun artifact `desapay-admin-web`; deploy setelah konfigurasi benar menggunakan:
```bash
flutter build web --release -t lib/main_admin.dart \
  --dart-define=FIREBASE_WEB_API_KEY=... \
  --dart-define=FIREBASE_WEB_APP_ID=... \
  --dart-define=FIREBASE_AUTH_DOMAIN=... \
  --dart-define=FIREBASE_SENDER_ID=... \
  --dart-define=FIREBASE_PROJECT_ID=... \
  --dart-define=FIREBASE_STORAGE_BUCKET=...
firebase deploy --only hosting --project <project-id>
```

Build Web tanpa secret tetap bisa dikompilasi CI, tetapi portal menampilkan halaman konfigurasi dan tidak dapat login. Deployment Hosting belum dilakukan otomatis oleh workflow.

## Fitur yang sudah dibuat

- Shell responsif dengan sidebar bergrup, topbar, breadcrumb, pencarian menu, profil, dan timeout idle 30 menit.
- Login email/password, pendaftaran faktor TOTP pertama kali, challenge Authenticator TOTP untuk Super Admin, pemeriksaan custom claim, dan logout otomatis setelah 30 menit tanpa aktivitas.
- Tabel generik `AdminCursorTable`: query per halaman (default 25), cursor next/previous, sorting, filter exact-match, dan ekspor CSV halaman aktif.
- Audit log dibaca melalui callable Super Admin dengan cursor pagination; browser tidak membaca koleksi `audit_logs` langsung. Event server-side yang sudah tercatat: perubahan role, penyesuaian saldo, review penarikan/refund, perubahan status pesanan Belanjaku, penugasan kurir, perubahan role kurir, dan toggle rilis Belanjaku.
- Cloud Function `adminSetRole` mencatat perubahan role (PENDING/SUCCESS/FAILED/MANUAL_REVIEW), mengatur custom claims, dan mencoba rollback claims jika update profil gagal.
- Callable `adminGetDailyKpis` menghitung KPI sesuai role tanpa mengunduh semua dokumen; `adminListAuditLogs` memberi audit cursor-page; `belanjakuListCourierCandidates` mengembalikan data kurir minimum untuk role ops.
- Pengecekan role callable untuk finance pada harga/modal/penyesuaian saldo/penarikan serta ops untuk alur Belanjaku.

## Batas yang belum selesai

- UI mendukung pendaftaran dan challenge MFA TOTP melalui aplikasi Authenticator; SMS tidak digunakan sebagai faktor kedua admin. Aktifkan provider TOTP pada Firebase Authentication with Identity Platform menggunakan script terjaga. Portal, Firestore Rules, Storage Rules, dan callable hanya menerima token Super Admin dengan firebase.sign_in_second_factor == totp. Email akun harus terverifikasi. Uji end-to-end pada project nyata sebelum produksi; Firebase Auth Emulator belum mendukung TOTP.
- Audit log menangkap direct writes admin pada koleksi yang didaftarkan ke auth-context triggers dan aksi callable penting. Tetap perlu uji staging bahwa `authId` tersedia pada trigger untuk semua jenis write dan instrumentasi tambahan untuk callable mutasi lama yang belum mencatat event eksplisit.
- Komponen tabel cursor/CSV tersedia untuk koleksi Firestore yang kelak dimigrasikan; audit log sudah memakai cursor callable dan ekspor CSV per halaman. Pencarian bebas lintas seluruh koleksi dan ekspor Excel belum dibuat.
- Konsol operasional lama kini hanya memuat data modul yang sedang dibuka, bukan `loadAll` lintas-menu. Beberapa layar lama masih mengambil seluruh dokumen dalam modulnya; migrasi semua tabel ke cursor pagination masih diperlukan. Ringkasan memakai agregasi server untuk transaksi, omzet, margin netto, gagal, penarikan, keluhan, KYC, promo/banner, pesanan Belanjaku, dan saldo Digiflazz; angka tetap perlu dicocokkan dengan skema produksi.
- Finance, CS, marketing, dan ops mendapat menu sesuai role. Karena Rules branch ini hanya memberi akses langsung kepada Super Admin+MFA, modul non-super masih placeholder kecuali Ringkasan dan Manajemen Kurir (server-callable). Belanjaku dan konsol Firestore lama tetap khusus Super Admin sampai layar role-scoped dipindah ke callable API.
- Belanjaku muncul sebagai grup shell untuk Super Admin. Ops mendapat daftar kandidat dan manajemen kurir melalui callable tersanitasi; layar pesanan Belanjaku role ops belum dimigrasikan.
- Maker-checker untuk penyesuaian saldo/refund di atas ambang belum diaktifkan. Ambang rupiah harus disepakati sebelum mengubah perilaku fungsi saldo; jangan menebak nominal kebijakan.
- Firestore Rules branch F3 mensyaratkan custom claim Super Admin + MFA; belum dideploy. Cloud Functions baru belum dideploy ke Firebase. Uji Emulator/staging wajib sebelum deploy fungsi, terutama audit auth-context, role claim, dan alur transaksi pengguna.

## Checklist sebelum merge/rilis

1. CI pada SHA branch terbaru: Flutter tests, analyze, JS syntax, Web build, APK Release.
2. Firebase Emulator: uji role user, finance, cs, marketing, ops, super_admin; pastikan tidak ada akses silang.
3. Uji Super Admin MFA benar-benar menghasilkan `firebase.sign_in_second_factor` pada token.
4. Jalankan `functions/scripts/bootstrap-super-admin.js` hanya dari workstation tepercaya, dengan `DESAPAY_BOOTSTRAP_SUPER_ADMIN_UID`, `DESAPAY_CONFIRM_SUPER_ADMIN_BOOTSTRAP=I_CONFIRM_SUPER_ADMIN_BOOTSTRAP`, `DESAPAY_FIREBASE_PROJECT_ID`, dan ADC untuk project yang sama.
5. Uji bootstrap dan rotasi role di project staging.
6. Uji bahwa APK user tidak mengandung dashboard admin dan role admin diarahkan ke URL HTTPS.
7. Cocokkan semua event audit trigger dan callable di staging; instrumentasikan callable mutasi yang belum tercatat.
8. Migrasikan layar legacy dari `loadAll` ke pagination sebelum menghapus konsol lama.


## Security follow-up (F3 hardening)
- APK splash no longer imports or routes to the legacy AdminDashboardScreen. Mobile account routing remains separate from the web-only admin entrypoint.
- Firestore `isAdmin()` now requires custom claim `adminRole=super_admin` and exact Firebase Auth TOTP factor claim (`firebase.sign_in_second_factor=totp`). SMS and legacy `users.role=admin` alone are not accepted.
- Existing Super Admin accounts must be provisioned with the custom claim through a trusted Admin SDK environment and must enroll/use MFA before direct Firestore access works. Bootstrap now requires the approved UID, expected Firebase project, and an explicit confirmation environment value. Do not deploy these Rules until the intended Super Admin UID has been provisioned and tested in Firebase Emulator/staging; deploying early will intentionally deny old role-only admins.
- External home `url:` deep links now require HTTPS plus an exact host allowlist supplied at build time with `--dart-define=DESAPAY_ALLOWED_LINK_HOSTS=host1.example,host2.example`. The default allowlist is empty (fail closed); configure only domains owned/approved by DesaPay.
- Automated unit tests cover HTTPS-only behavior, exact host matching, suffix spoofing, credentials, and empty allowlist. Firestore Rules still require emulator tests before production publication.


## Storage and build-time allowlist follow-up
- Storage privileged Belanjaku product writes/deletes and admin KYC reads use the same custom claim gate as Firestore: `adminRole=super_admin` plus exact `firebase.sign_in_second_factor=totp`. SMS and legacy `users.role=admin` are not accepted.
- Set GitHub Actions repository secret `DESAPAY_ALLOWED_LINK_HOSTS` to a comma-separated list of exact approved hostnames (no scheme, path, wildcard, or trailing dot). The same value is passed to Admin Web and Release APK builds. If unset, external `url:` deep links remain blocked by design.
- Storage rules must be emulator-tested and deployed together with Firestore rules only after trusted Super Admin bootstrap and MFA verification. No rules deployment is performed by this PR.


## Mengaktifkan TOTP MFA

Script functions/scripts/enable-totp-mfa.js mengaktifkan provider TOTP pada Identity Platform menggunakan Admin SDK ADC. Jalankan hanya setelah memahami perubahan konfigurasi Authentication. Script tidak mengubah role pengguna, dokumen Firestore, paket billing, atau men-deploy Cloud Functions.

```bash
DESAPAY_FIREBASE_PROJECT_ID=desapay-9918f
DESAPAY_CONFIRM_TOTP_MFA_ENABLE=I_CONFIRM_ENABLE_TOTP_MFA
node functions/scripts/enable-totp-mfa.js
```

TOTP native Firebase memerlukan Firebase Authentication with Identity Platform dan email pengguna yang terverifikasi. Dokumentasi Firebase menyatakan proyek Spark yang di-upgrade memiliki batas 3.000 DAU untuk sebagian besar provider. Tinjau ketentuan pricing dan status proyek sebelum mengaktifkan fitur ini; jangan menautkan billing/Blaze hanya untuk langkah ini.

## Composite indexes untuk AdminCursorTable

| Koleksi | Filter exact-match | Urutan | Arah | Tujuan |
|---|---|---|---|---|
| `users` | `email` | `createdAt` | Descending | Tabel pengguna |
| `keluhan_pelanggan` | `status` | `waktuMasuk` | Descending | Tabel keluhan |
| `promos` | `status` | `__name__` | Descending | Tabel promo; ID dokumen selalu tersedia |

Banner dan `home_menus` tidak memakai filter exact-match; keduanya diurutkan dengan field `order` yang disediakan model F2. Promo memakai ID dokumen sebagai urutan stabil agar tidak bergantung pada `createdAt`. Sumber indeks kanonis adalah `firestore.indexes.json`; perubahan ini belum dideploy.


## Status penutupan F3 (audit branch feature/f3-closeout)

Status berikut membedakan komponen yang tersedia dari pekerjaan yang sudah diuji end-to-end. "Selesai" berarti ruang lingkup tugas tersebut sudah diterapkan pada kode; bukan berarti sudah dideploy ke Firebase.

| ID | Area | Status | Catatan |
|---|---|---|---|
| F3-1 | Portal Admin Web dan shell role-aware | Selesai | Portal web terpisah, sidebar menampilkan menu sesuai custom role. |
| F3-2 | Login admin dan MFA | Selesai (kode) | Alur autentikasi yang ada dipertahankan tanpa perubahan pada tugas penutupan ini. Uji login nyata tetap menjadi gate rilis. |
| F3-3 | RBAC dan pembatasan akses | Sebagian | Rules membatasi akses langsung; Finance menggunakan callable role-gated untuk katalog read-only. Uji isolasi semua role masih diperlukan. |
| F3-4 | Ringkasan/KPI admin | Sebagian | Callable KPI tersedia; rekonsiliasi angka dengan data produksi belum dilakukan. |
| F3-5 | Modul operasional per role | Sebagian | Finance memiliki Harga & Produk read-only. CS, Marketing, dan Ops tetap placeholder dan diberi target fase F6/F7/F8. |
| F3-6 | Tabel cursor dan ekspor | Sebagian | Widget cursor/CSV tersedia; Banner, Menu, Promo diselaraskan ke field F2 dan beberapa query memiliki indeks. Migrasi seluruh tabel legacy belum selesai. |
| F3-7 | Audit log | Sebagian | Audit log cursor dan sejumlah trigger/callable tersedia; cakupan seluruh mutasi admin belum terbukti lengkap. |
| F3-8 | Hardening portal web | Selesai (konfigurasi) | Header CSP, frame denial, HSTS, referrer, nosniff, dan no-cache ditambahkan di Hosting config. Belum dipublikasikan ke Hosting. |
| F3-9 | Pengujian, staging, dan kesiapan rilis | Belum | Wajib menunggu seluruh CI hijau, emulator/role isolation, dan verifikasi staging. Tidak ada deploy pada pekerjaan ini. |

### Daftar yang sengaja ditunda

- **F4:** sinkronisasi Digiflazz, pengaturan margin/harga, bulk update, riwayat harga, rollback, dan aktivasi harga terjadwal.
- **F6:** layar kerja dan aksi Customer Service.
- **F7:** kampanye Marketing, broadcast, dan pengelolaan konten operasional.
- **F8:** alur Operasional/Belanjaku yang belum dimigrasikan ke callable role-scoped.
- Migrasi seluruh tabel legacy ke cursor pagination, ekspor Excel, dan pencarian lintas seluruh koleksi.
- Instrumentasi audit untuk seluruh callable lama dan verifikasi lengkap auth-context trigger.
- Rekonsiliasi KPI dan pengujian staging end-to-end untuk semua role.

### Perubahan penutupan F3 pada branch ini

- T1: tabel Banner/Menu mengikuti field F2; Promo dan Banner memakai urutan stabil; ID dokumen ditampilkan sebagai kolom.
- T2: indeks komposit ditambahkan untuk query cursor yang memakai filter exact-match dan sort.
- T3: header keamanan Hosting dan no-cache untuk entrypoint/service worker ditambahkan ke konfigurasi.
- T4: Finance mendapat katalog produk read-only dengan cursor melalui callable `adminListProducts`, dibatasi `checkAdmin(["finance", "super_admin"])`. CS/Marketing/Ops tetap placeholder sesuai fase lanjut.
- T5: komentar splash usang dan log routing admin dihapus.
- T6: status fase dan daftar penundaan dicatat di dokumen ini.

Tidak ada perubahan pada alur login, MFA, AdminAuthGate, custom claims, atau script bootstrap dalam commit penutupan F3. Tidak ada deploy Firebase dan tidak ada merge PR.
