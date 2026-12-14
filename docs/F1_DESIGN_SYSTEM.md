# F1 — Design System dan Tema Terpusat

Status: **dalam pengerjaan; jangan merge sebelum F1-4 dan CI head terbaru selesai.**

## Checklist

| ID | Target | Status saat ini | Catatan |
|---|---|---|---|
| F1-1 | Satukan WarnaDesaPay | Selesai | `lib/config/warna.dart` menjadi sumber palet brand tunggal. |
| F1-2 | AppTokens | Implementasi | ThemeExtension memuat warna, radius, spacing, tipografi, dan shadow. |
| F1-3 | Tema light/dark di main.dart | Implementasi | Tema memakai TemaDesaPay/AppTokens dan ThemeMode.system. |
| F1-4 | Migrasi 543 pemakaian warna di widgets → home → PPOB → saldo → profil | **Belum selesai** | Widget inti dan beberapa layar profil/PPOB sudah dimigrasi. Home, ppob_generic_screen, profil_screen, edit_profil, layar saldo, dan sisa literal yang memang merepresentasikan brand layanan masih perlu audit/migrasi. Jangan mengubah palet logo/brand provider menjadi warna generik. |
| F1-5 | Komponen Dp* | Implementasi | DpButton, DpCard, DpInput, DpChip, DpBadge, DpBottomSheet, DpEmptyState, DpSkeleton, DpStatusPill, DpAppBar. |
| F1-6 | Katalog komponen debug | Implementasi | Route katalog hanya didaftarkan saat `kDebugMode`. |
| F1-7 | ThemeController live + cache + fallback | Implementasi; perlu uji runtime | Membaca `app_config/theme`, mendukung `live.tokens.primary/secondary`, cache lokal, fallback default. |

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

## Firestore

Lihat [FIRESTORE_SETUP.md](FIRESTORE_SETUP.md) untuk dokumen `app_config/theme`, data contoh siap tempel, izin akses, dan tata cara menerapkan seluruh rules.
