# F1 — Design System dan Tema Terpusat

Status: **Implementasi F1 selesai; menunggu CI pada head terbaru setelah penambahan unit test dan perbaikan listener auth. Jangan merge jika salah satu pemeriksaan CI gagal.**

## Checklist

| ID | Target | Status saat ini | Catatan |
|---|---|---|---|
| F1-1 | Satukan WarnaDesaPay | Selesai | `lib/config/warna.dart` menjadi sumber palet brand tunggal. |
| F1-2 | AppTokens | Implementasi | ThemeExtension memuat warna, radius, spacing, tipografi, dan shadow. |
| F1-3 | Tema light/dark di main.dart | Implementasi | Tema memakai TemaDesaPay/AppTokens dan ThemeMode.system. |
| F1-4 | Migrasi warna di widgets → home → PPOB → saldo → profil | **Selesai; analyzer dan Release APK sebelumnya lulus** | Semua layar pada cakupan target sudah memakai AppTokens untuk warna tema. Warna logo/provider/bank/QRIS, status transaksi, teks putih di atas gradient, dan aksen gradient yang menjaga identitas visual tetap spesifik secara semantik. Home hanya mengganti sumber warna ke token dengan nilai default yang sama; struktur/layout tidak diubah. |
| F1-5 | Komponen Dp* | Implementasi | DpButton, DpCard, DpInput, DpChip, DpBadge, DpBottomSheet, DpEmptyState, DpSkeleton, DpStatusPill, DpAppBar. |
| F1-6 | Katalog komponen debug | Implementasi | Route katalog hanya didaftarkan saat `kDebugMode`. |
| F1-7 | ThemeController live + cache + fallback | **Implementasi selesai; unit test parser ditambahkan; smoke test Firebase nyata tetap wajib sebelum rilis produksi** | Membaca `app_config/theme`, mendukung `live.tokens.primary/secondary`, cache lokal, fallback default. Listener snapshot diberi generation guard agar event tertunda dari sesi akun sebelumnya diabaikan. |

## File yang telah dimigrasikan pada rangkaian F1 terbaru

- `lib/widgets/bottom_nav.dart`
- `lib/widgets/belanjaku/product_card.dart`
- `lib/widgets/belanjaku/interest_button.dart`
- `lib/screens/profil/tentang_screen.dart`
- `lib/screens/profil/bantuan_cs_screen.dart`
- `lib/screens/profil/keamanan_screen.dart`
- `lib/screens/profil/ubah_password_screen.dart`
- `lib/screens/profil/ubah_pin_screen.dart`
- `lib/screens/ppob/semua_layanan_screen.dart`

Widget lain yang sudah memakai AppTokens sebelum rangkaian ini tercatat di source masing-masing. Warna putih/kontras di atas gradient, warna status transaksi, dan warna brand bank/provider boleh tetap spesifik bila memang semantik visualnya harus dipertahankan; dokumentasikan alasan saat audit.

## Batas perubahan

- Jangan mengubah layout/tampilan beranda utama.
- Jangan mengubah `functions/transactionFlow.js`, `functions/transactionProcessor.js`, `functions/pinFunctions.js`, `functions/index.js`, logika saldo, atau aturan Storage untuk pekerjaan F1.
- Jangan merge PR #15 sebelum migrasi F1-4, analyzer, test, Release APK, dan pemeriksaan APK semuanya berhasil pada commit head yang sama.

## Validasi otomatis

- `test/config/theme_system_test.dart` menguji parser warna RGB/ARGB, input invalid, pemasangan AppTokens pada tema light/dark, `copyWith`, dan penerapan warna primary dinamis.
- Workflow `.github/workflows/flutter.yml` menjalankan `flutter test` sebelum `flutter analyze` dan build Release.
- Perubahan auth listener mengabaikan snapshot tema yang terlambat dari generasi sesi sebelumnya; penghapusan cache juga menangani error tanpa melempar asynchronous error tak tertangani.

## Smoke test Firebase sebelum rilis produksi

1. Login sebagai pengguna biasa; pastikan dokumen `app_config/theme` terbaca.
2. Ubah `live.tokens.primary` dan `live.tokens.secondary` melalui akun admin; pastikan warna tema berubah tanpa restart.
3. Tutup dan buka ulang aplikasi; pastikan warna terakhir dipulihkan dari cache.
4. Set `enabled: false`; pastikan palet kembali ke default dan cache tema dihapus.
5. Logout lalu login kembali; pastikan listener lama tidak memengaruhi sesi baru.
6. Hapus dokumen tema atau cabut akses baca sementara; pastikan aplikasi tetap memakai fallback/cache dan tidak crash.

Langkah ini membutuhkan Firebase project dan akun uji yang sah; CI tidak mengklaim telah menguji koneksi Firebase produksi/emulator.

## Firestore

Lihat [FIRESTORE_SETUP.md](FIRESTORE_SETUP.md) untuk dokumen `app_config/theme`, data contoh siap tempel, izin akses, dan tata cara menerapkan seluruh rules.


## Audit F1-4 — cakupan migrasi

Layar yang kini mengambil warna tema dari Theme.of(context).extension<AppTokens>():

- Beranda: `lib/screens/home/home_screen.dart` (sumber warna dipusatkan; layout dan susunan komponen tidak diubah).
- PPOB: `lib/screens/ppob/ppob_generic_screen.dart`, `lib/screens/ppob/semua_layanan_screen.dart`, `lib/screens/layanan/layanan_screen.dart`, `lib/screens/pln/pln_screen.dart`, `lib/screens/ewallet/ewallet_screen.dart`, `lib/screens/pascabayar/pascabayar_screen.dart`.
- Saldo/pembayaran: `lib/screens/saldo/topup_saldo_screen.dart`, `lib/screens/saldo/invoice_screen.dart`, `lib/screens/saldo/metode_pembayaran_screen.dart`, `lib/screens/saldo/payment_screen.dart`, `lib/screens/pembayaran/metode_pembayaran_screen.dart`. `penarikan_saldo_screen.dart` tidak memiliki pemakaian warna literal yang perlu dimigrasikan.
- Profil: `profil_screen.dart`, `edit_profil_screen.dart`, `keamanan_screen.dart`, `ubah_password_screen.dart`, `ubah_pin_screen.dart`, `bantuan_cs_screen.dart`, dan `tentang_screen.dart`.
- Widget: `saldo_card.dart`, `kotak_saldo.dart`, `banner_promo.dart`, `bottom_nav.dart`, serta widget Belanjaku yang tercatat di bagian file migrasi.

### Pengecualian yang disengaja

- Warna identitas bank (BCA/BRI/BNI/Mandiri), retail (Alfamart/Indomaret), QRIS, dan logo/provider tidak diganti menjadi warna generik.
- Putih untuk teks/icon di atas tombol atau gradient dipertahankan sebagai foreground.
- Warna status sukses/gagal/menunggu tetap memakai token status `success`, `danger`, dan `warning`.
- Nilai gradient/aksen yang membentuk identitas visual komponen dipertahankan agar tampilan default tidak berubah.
- Tidak ada perubahan pada alur transaksi, perhitungan saldo, atau aturan Storage.
