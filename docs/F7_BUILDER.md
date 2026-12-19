# F7 Builder — Alur Data, Konfigurasi, dan Gerbang Rilis

Dokumen ini mencatat rancangan dan status implementasi F7. Status **implemented** berarti kode sudah ada di branch, bukan berarti sudah diterapkan ke Supabase/Firebase atau sudah lolos uji runtime produksi.

## Peta alur data

| Domain | Sumber tulis | Sumber baca aplikasi | Catatan |
|---|---|---|---|
| Layout Beranda | Supabase Postgres `page_layout_drafts` + RPC publish | Supabase `page_layout_live` → cache lokal → Firestore `app_config/home_layout` → default | Layout hanya untuk storefront Beranda. |
| Layout Belanjaku | Supabase Postgres `page_layout_drafts` + RPC publish | Supabase `page_layout_live` → cache lokal → Firestore `settings/belanjaku.homeLayout` → default | Hanya etalase Belanjaku; bukan halaman transaksi. |
| Menu layanan Beranda | Firestore `home_menus` | Firestore `home_menus` | Metadata aktor/waktu dipaksa oleh Firestore Rules. |
| Banner Beranda | Firestore `banners` | Firestore `banners` | Aplikasi menerapkan `enabled`, `startAt`, dan `endAt`. |
| Tema global | Firestore `app_config/theme` | ThemeController + cache lokal | Token diterapkan ke ThemeData; editor memblokir simpan bila kontras teks/latar di bawah WCAG AA 4.5:1. |
| Ikon menu | Supabase Storage bucket `home-menu-icons` | URL publik bucket | Maksimum 1 MiB; PNG/JPEG/WebP; objek dikelompokkan berdasarkan UID pengunggah. |
| Gambar banner | Supabase Storage bucket `home-banners` | URL publik bucket | Maksimum 2 MiB; PNG/JPEG/WebP; bucket terpisah dari ikon menu. |

Firebase tetap menjadi penyedia identitas. Tidak ada Edge Function baru untuk F7. Publikasi layout dilakukan lewat fungsi SQL Postgres berjenis SECURITY INVOKER sehingga RLS tetap berlaku.

## Status F7-1 sampai F7-9

| Tahap | Status kode pada branch ini | Batasan / bukti yang masih diperlukan |
|---|---|---|
| F7-1 Builder Beranda | Implemented | Draft Supabase dan preview widget HomeScreen; perlu uji token admin nyata. |
| F7-2 Builder Belanjaku | Implemented | Draft Supabase dan preview widget Belanjaku; perlu uji token admin nyata. |
| F7-3 Menu layanan | Implemented | Editor Firestore dan upload ikon Supabase Storage; emulator rules harus lulus pada commit akhir. |
| F7-4 Tema global | Implemented | ThemeController membaca token tambahan; perlu uji visual di perangkat dan web. |
| F7-5 Editor tema | Implemented | Editor + kontras WCAG AA; perlu uji editor dengan sesi Super Admin TOTP. |
| F7-6 Banner | Implemented | Editor dan bucket terpisah; perlu uji upload, aturan Storage, jadwal, dan tampilan pengguna. |
| F7-7 Publikasi layout | Implemented pada kode | SQL migration/RPC belum diterapkan ke proyek Supabase; perlu uji publish dengan Firebase JWT sungguhan. |
| F7-8 Konsumsi layout live | Implemented pada kode | Perlu smoke test di aplikasi Android dan Admin Web setelah migration diterapkan. |
| F7-9 Riwayat dan rollback | Implemented pada kode | Riwayat append-only dan RPC rollback; perlu uji rollback end-to-end di proyek uji sebelum rilis. |

**F7 belum dinyatakan selesai/siap terbit.** Status akhir menunggu CI seluruh branch hijau, migration diterapkan melalui persetujuan terpisah, dan smoke test dengan akun uji.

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
- [ ] Tema lolos pemeriksaan kontras 4.5:1 untuk teks utama terhadap latar; penyimpanan di bawah ambang harus ditolak.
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
