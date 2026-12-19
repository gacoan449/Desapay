# F7 Builder — Alur Data, Konfigurasi, dan Gerbang Rilis

Dokumen ini mencatat rancangan dan status implementasi F7. Status **implemented** berarti kode sudah ada di branch, bukan berarti sudah diterapkan ke Supabase/Firebase atau sudah lolos uji runtime produksi.

## Peta alur data

| Domain | Sumber tulis | Sumber baca aplikasi | Catatan |
|---|---|---|---|
| Layout Beranda | Supabase Postgres `page_layout_drafts` + RPC publish | Supabase `page_layout_live` → cache lokal → Firestore `app_config/home_layout` → default | Layout hanya untuk storefront Beranda. |
| Layout Belanjaku | Supabase Postgres `page_layout_drafts` + RPC publish | Supabase `page_layout_live` → cache lokal → Firestore `settings/belanjaku.homeLayout` → default | Hanya etalase Belanjaku; bukan halaman transaksi. |
| Menu layanan Beranda | Firestore `home_menus` | Firestore `home_menus` | Metadata aktor/waktu dipaksa oleh Firestore Rules. |
| Banner Beranda | Firestore `banners` | Firestore `banners` | Aplikasi menerapkan `enabled`, `startAt`, dan `endAt`. |
| Tema global | Firestore `app_config/theme` | ThemeController + cache lokal | Token kustom berlaku pada lightTheme; darkTheme mempertahankan AppTokens.dark dan hanya menerima aksen dengan kontras minimal 3:1. Editor memblokir simpan untuk pasangan teks/warna di bawah WCAG AA 4.5:1 dan komponen UI di bawah 3:1. |
| Ikon menu | Supabase Storage bucket `home-menu-icons` | URL publik bucket | Maksimum 1 MiB; PNG/JPEG/WebP; objek dikelompokkan berdasarkan UID pengunggah. |
| Gambar banner | Supabase Storage bucket `home-banners` | URL publik bucket | Maksimum 2 MiB; PNG/JPEG/WebP; bucket terpisah dari ikon menu. |

Firebase tetap menjadi penyedia identitas. Tidak ada Edge Function baru untuk F7. Publikasi layout dilakukan lewat fungsi SQL Postgres berjenis SECURITY INVOKER sehingga RLS tetap berlaku.

## Status F7-1 sampai F7-9

| Tahap | Status kode pada branch ini | Batasan / bukti yang masih diperlukan |
|---|---|---|
| F7-1 Builder Beranda | Kode tersedia di branch | Draft Supabase, preview widget HomeScreen, kontrol publish/riwayat; uji token Firebase Super Admin nyata dan publish masih gerbang rilis. |
| F7-2 Builder Belanjaku | Kode tersedia di branch | Draft Supabase, preview widget Belanjaku, reset default dan muat ulang live; uji token nyata dan publish masih gerbang rilis. |
| F7-3 Menu layanan | Kode dan rules tersedia | Editor menu + ikon Storage, host URL dibatasi, metadata aktor/waktu dipaksa; emulator perlu hijau pada SHA final dan upload token nyata belum diuji. |
| F7-4 Tema global | Kode tersedia | Token kustom hanya memengaruhi lightTheme; darkTheme memakai AppTokens.dark dengan aksen terpilih bila kontras ≥3:1. Perlu tes visual perangkat/web. |
| F7-5 Editor tema | Kode tersedia | Editor, preview, simpan dengan pemeriksaan pasangan kontras, riwayat append-only, rollback, dan reset default. Perlu uji sesi Super Admin TOTP nyata. |
| F7-6 Banner | Kode dan rules tersedia | Editor, bucket terpisah, validasi MIME/ukuran dan jadwal; emulator dan upload token nyata di SHA final masih harus diverifikasi. |
| F7-7 Publikasi layout | SQL/RPC dan constraint tersedia | Claim dicek NULL-aman; expected_version, allowlist, validasi config, dan CHECK live/history ada. SECURITY INVOKER tetap memerlukan policy INSERT RLS pada page_layout_live; karena itu insert policy Super Admin+TOTP dipertahankan, bukan mengklaim RPC dapat melewatinya. Migration belum diterapkan ke proyek. |
| F7-8 Konsumsi layout live | Kode tersedia | Supabase → cache → Firestore → default untuk Beranda/Belanjaku; blok tidak dikenal diabaikan. Fallback perlu tes Flutter dan smoke test setelah migration. |
| F7-9 Riwayat dan rollback | SQL/RPC dan UI tersedia | Snapshot layout append-only, rollback membuat versi baru; tema juga punya riwayat append-only dan rollback. End-to-end masih perlu diuji pada staging. |

**F7 belum dinyatakan selesai/siap terbit.** Kode dan tes yang ada di branch bukan bukti runtime produksi. Status akhir menunggu CI pada SHA final (termasuk PostgreSQL), migration diterapkan melalui persetujuan terpisah, dan smoke test end-to-end dengan akun uji.

## Konfigurasi Supabase — Firebase sebagai Third-Party Auth

1. Buka Supabase Dashboard → Authentication → Third-Party Auth → Add integration → Firebase.
2. Masukkan Firebase Project ID: `desapay-9918f`. Pastikan integrasi menunjuk proyek Firebase yang benar.
3. Gunakan Supabase URL dan publishable key dari proyek `sukqrxsolvukqunrurfw`. Jangan menaruh service-role/secret key di aplikasi.
4. Pastikan Firebase ID token yang dikirim ke Supabase memuat claim `role: authenticated`, karena claim `role` menentukan Postgres role yang digunakan Data API dan Storage. Jangan menambahkan Cloud Function baru untuk tugas ini. Jika claim tersebut belum ada, hentikan rollout dan rencanakan mekanisme claim yang disetujui; jangan menganggap `adminRole` otomatis menggantikan `role`.
5. Aplikasi harus meneruskan Firebase ID token sebagai access token Supabase. Implementasi saat ini berada di `HybridBackendService`; jangan mengubah alur login atau MFA untuk menyelesaikan F7.
6. RLS tetap memeriksa issuer `https://securetoken.google.com/desapay-9918f`, audience `desapay-9918f`, dan untuk operasi admin layout harus memeriksa `adminRole=super_admin` serta `firebase.sign_in_second_factor=totp`.
7. Sebelum migration dijalankan, review isi seluruh file `supabase/migrations/*f7*` dan pastikan bucket `home-menu-icons` serta `home-banners` belum memiliki policy bernama sama yang bertentangan. Jangan menjalankan deploy sebagai bagian dari pekerjaan branch ini.

Referensi resmi: [Supabase Firebase Auth integration](https://supabase.com/docs/guides/auth/third-party/firebase-auth).

## Gerbang uji sebelum rilis

- [ ] CI workflow pada SHA final berstatus `success`: Flutter tests, analyze, Admin Web, APK Release, emulator Firestore/Storage, dan PostgreSQL SQL tests.
- [ ] Migration awal layout dan migration publish/rollback berhasil diterapkan di proyek staging yang disetujui.
- [ ] JWT Firebase untuk pengguna biasa berhasil dipetakan ke role `authenticated`; token proyek Firebase lain ditolak.
- [ ] Super Admin + TOTP dapat menyimpan draft, mempublikasikan versi yang tepat, melihat history, dan rollback.
- [ ] Marketing, pengguna biasa, dan Super Admin tanpa TOTP ditolak untuk RPC publikasi/rollback.
- [ ] Versi draft yang berubah setelah konfirmasi ditolak oleh `expected_version`.
- [ ] Config layout rusak/tipe blok tak dikenal tidak membuat aplikasi crash; fallback berlapis berjalan.
- [ ] Upload ikon dan banner diuji dengan token nyata; MIME/ukuran/UID folder diverifikasi; pengelola tidak dapat mengubah objek milik UID lain.
- [ ] Firestore Rules menolak imageUrl dari host selain bucket proyek, metadata `updatedBy` palsu, dan `updatedAt` bukan server time.
- [ ] Tema lolos pemeriksaan kontras semua pasangan: teks/latar, teks/surface, teks/primary, teks/status ≥4.5:1; success/warning/danger terhadap surface ≥3:1; penyimpanan di bawah ambang harus ditolak.
- [ ] Jadwal banner dan layout diuji pada waktu sebelum, di dalam, dan setelah jendela tayang.
- [ ] Android Release dan Admin Web diuji manual; pengguna biasa melihat layout baru setelah aplikasi memuat ulang/refresh.
- [ ] Rollback menghasilkan versi live baru dan tidak menghapus snapshot historis.
- [ ] Tidak ada perubahan login admin/MFA, saldo, PIN, transaksi, atau harga F4; tidak ada deploy Firebase/Supabase dari workflow F7.

## Catatan operasi

- Branch kerja: `feature/f7-publish`.
- Tidak ada merge PR atau deploy yang dilakukan oleh pekerjaan ini.
- Firebase Spark dan Supabase Free tetap menjadi batas biaya; tidak ada Edge Function F7 baru.
- Fallback Firestore dipertahankan untuk kompatibilitas saat data live Supabase belum tersedia.

## Konfigurasi lingkungan (staging dan produksi)

Semua nilai identitas proyek yang dipakai RLS harus disesuaikan per lingkungan; jangan menyalin kredensial atau service-role key ke aplikasi.

| Lingkungan | Firebase Project ID | Supabase Project Ref |
|---|---|---|
| Staging | `<FIREBASE_STAGING_PROJECT_ID>` | `<SUPABASE_STAGING_PROJECT_REF>` |
| Produksi | `desapay-9918f` | `sukqrxsolvukqunrurfw` |

Langkah penggantian saat menyiapkan staging:
1. Buat proyek Firebase dan Supabase staging yang terpisah; aktifkan Firebase Authentication sebagai third-party auth di Supabase.
2. Ganti issuer `https://securetoken.google.com/desapay-9918f` dan audience `desapay-9918f` pada seluruh policy/function RLS di migration layout, menu Storage, dan banner Storage dengan nilai Firebase staging.
3. Set `project_id` pada `supabase/config.toml` ke ref Supabase staging, lalu gunakan URL dan publishable key staging pada konfigurasi build staging.
4. Terapkan migration pada proyek staging secara manual setelah review. Jangan menjalankan deploy dari pekerjaan F7 ini.
5. Untuk produksi, gunakan pasangan nilai produksi pada tabel di atas. Jangan pernah memakai JWT Firebase staging untuk membaca atau menulis data produksi, atau sebaliknya.
6. Simpan URL/key publishable sebagai konfigurasi publik aplikasi; jangan masukkan service-role/secret key ke Flutter, web, GitHub artifacts, atau dokumentasi.

Catatan workflow: trigger `feature/f7-publish` sengaja dipertahankan selama branch ini belum di-merge agar setiap commit tetap mendapat CI. Hapus branch tersebut dari trigger push hanya setelah merge selesai; pekerjaan ini tidak melakukan merge.
