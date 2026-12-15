# F2 — Mesin Lego Beranda DesaPay

Status: **Integrasi mesin Lego ke lima section utama sudah dikerjakan pada branch `feature/f2-home-engine`; menunggu validasi CI, audit runtime, dan uji Firebase manual. Belum siap produksi atau F3 sampai seluruh checklist penutup lolos.**

## Prinsip pelaksanaan
- Header, saldo, struktur scroll, jarak, dan gaya visual beranda existing dipertahankan.
- Satu `HomeLayoutView` mengatur urutan global lima section konten: banner, menu, pengumuman realtime, promo cards, dan service highlights. Urutan default mengikuti desain sebelumnya; header dan saldo pada `SliverAppBar` tetap dipertahankan.
- Konfigurasi hanya mengatur tampilan dan navigasi. Aksi saldo/transaksi tetap memakai screen/service resmi aplikasi.
- Blok, menu, dan banner dengan data rusak dilewati atau memakai fallback; target navigasi yang tidak dikenal tidak dijalankan.
- URL eksternal dan URL gambar menu/banner hanya HTTPS.
- Tidak mengubah file transaksi, saldo, PIN, Cloud Functions, atau Storage Rules.

## Checklist F2
| ID | Target | Status |
|---|---|---|
| F2-1 | Model HomeBlock dan parser layout | Selesai |
| F2-2 | Registry sepuluh tipe blok | Selesai |
| F2-3 | Repository live app_config/home_layout + lazy renderer | Terhubung ke satu renderer global untuk lima section konten; tipe tanpa builder aman menjadi kosong |
| F2-4 | Modularisasi home_screen | Lima section konten dirender melalui registry; header dan saldo sengaja tetap di SliverAppBar untuk menjaga desain dan alur saldo |
| F2-5 | Koleksi home_menus menggantikan daftar menu hardcode | Selesai; 25 menu default dan stream Firestore |
| F2-6 | iconKey dan ikon gambar URL | Selesai; ikon gambar HTTPS, fallback ke IconData |
| F2-7 | Banner dinamis dari banners | Selesai; widget live, auto-slide, fallback desain lama |
| F2-8 | Deep link ppob/screen/voucher/url | Selesai parsial: ppob, screen, dan url HTTPS didukung; voucher detail ditolak sampai screen detail resmi tersedia |
| F2-9 | Cache layout offline dan layout default | Selesai; SharedPreferences + fallback layout |
| F2-10 | Skeleton dan pull-to-refresh | Selesai untuk renderer layout; pull-to-refresh HomeScreen melakukan server refresh menu/banner |
| F2-11 | Targeting audience | Terhubung ke profil live `users/{uid}`: `createdAt` 7 hari untuk new_user, `kycStatus` PENDING/MENUNGGU, dan `member` untuk member_level |

## Integrasi layout pada HomeScreen

Renderer global mengatur urutan dan visibilitas:
- `banner_carousel`
- `menu_grid`
- `announcement`
- `promo_cards`
- `service_highlights`

Header dan kartu saldo tetap berada pada `SliverAppBar`, di luar renderer, agar identitas visual dan alur saldo tidak berubah. Tipe lain sudah terdaftar di registry tetapi belum memiliki builder visual aktif pada HomeScreen; jangan menganggap seluruh sepuluh tipe sudah dapat dipindah/ditampilkan hanya dengan mengubah dokumen Firestore.

Renderer memakai satu broadcast stream layout agar satu snapshot dapat dikonsumsi aman, dan memakai layout default bila stream gagal sebelum data tersedia. Audience diambil dari dokumen profil live `users/{uid}`: akun baru berarti dibuat dalam 7 hari terakhir, KYC pending berarti status PENDING/MENUNGGU, dan level member memakai field `member` (fallback `regular`). Uji widget memverifikasi urutan dan blok nonaktif.

## Model blok dan tipe resmi
Dokumen Firestore: `app_config/home_layout`. Parser menerima `live.blocks` atau `blocks`.

Sepuluh tipe:
`saldo_card`, `banner_carousel`, `quick_actions`, `menu_grid`, `announcement`, `promo_strip`, `promo_cards`, `service_highlights`, `member_badge`, `cs_button`.

Contoh:
```json
{
  "version": 1,
  "live": {
    "blocks": [
      {
        "id": "saldo-utama",
        "type": "saldo_card",
        "enabled": true,
        "order": 10,
        "config": {},
        "audience": "all",
        "startAt": null,
        "endAt": null
      }
    ]
  }
}
```

Audience mendukung `all`, `new_user`, `kyc_pending`, dan `member_level` dengan field `levels`. Jadwal menerima Firestore Timestamp atau ISO-8601. `HomeLayoutRepository` menyimpan cache JSON versi 1 di SharedPreferences.

## Koleksi home_menus
Satu dokumen per menu. Contoh:
```json
{
  "title": "E-Wallet",
  "iconKey": "wallet",
  "badgeColor": "#F5F3FF",
  "iconColor": "#7C3AED",
  "target": "ppob:E-Money",
  "enabled": true,
  "order": 7,
  "imageUrl": "https://example.com/ewallet.png",
  "startAt": null,
  "endAt": null
}
```
Jika koleksi belum berisi dokumen, aplikasi memakai 25 menu default yang mempertahankan layanan lama. Jika ada dokumen, daftar Firestore menjadi sumber menu aktif. `enabled:false` menyembunyikan item. `startAt` dan `endAt` opsional menerima Firestore Timestamp atau ISO-8601; menu di luar rentang waktu tidak ditampilkan. `imageUrl` opsional wajib HTTPS.

## Koleksi banners
Satu dokumen per banner:
```json
{
  "imageUrl": "https://example.com/banner.jpg",
  "badge": "PROMO",
  "title": "Promo spesial",
  "subtitle": "Penawaran untuk pengguna DesaPay",
  "target": "url:https://example.com/promo",
  "enabled": true,
  "order": 1,
  "startAt": null,
  "endAt": null
}
```
Jika koleksi kosong, tiga banner default lama tetap tampil. Banner menggunakan auto-slide dan indikator halaman. `startAt` dan `endAt` opsional menerima Firestore Timestamp atau ISO-8601; banner di luar rentang waktu tidak ditampilkan. Gambar wajib HTTPS.

## Deep link
- `ppob:{kategori}`: membuka PpobGenericScreen dengan kategori yang diberikan.
- `screen:pulsa`, `screen:belanjaku`, `screen:semua_layanan`, `screen:topup_saldo`, `screen:notifikasi`.
- `url:{alamat}`: hanya HTTPS dengan host valid.
- `voucher:{id}`: saat ini tidak dijalankan karena aplikasi belum memiliki halaman detail voucher generik; tidak diarahkan ke halaman palsu.

## Firestore Rules
Perubahan F2 hanya menambahkan izin untuk tiga path ini; rules lain tetap tidak diubah:
```javascript
match /app_config/home_layout {
  allow read: if signedIn();
  allow create, update, delete: if isAdmin();
}
match /home_menus/{menuId} {
  allow read: if signedIn();
  allow create, update, delete: if isAdmin();
}
match /banners/{bannerId} {
  allow read: if signedIn();
  allow create, update, delete: if isAdmin();
}
```
Sumber kanonis adalah seluruh file root `firestore.rules` pada branch F2. Salin seluruh file ke Firebase Console → Firestore Database → Rules → Publish; jangan tempel snippet di atas sebagai pengganti seluruh rules. Uji user biasa (read-only) dan admin (read/write).

## File utama
- `lib/features/home/models/home_block.dart`
- `lib/features/home/models/home_menu.dart`
- `lib/features/home/models/home_banner.dart`
- `lib/features/home/repositories/home_layout_repository.dart`
- `lib/features/home/repositories/home_menu_repository.dart`
- `lib/features/home/repositories/home_banner_repository.dart`
- `lib/features/home/rendering/home_block_registry.dart`
- `lib/features/home/widgets/home_layout_view.dart`
- `lib/features/home/widgets/home_menu_grid.dart`
- `lib/features/home/widgets/home_banner_carousel.dart`
- `lib/features/home/navigation/home_deep_link.dart`

## Validasi manual sebelum produksi
1. User login membaca layout/menu/banner; user biasa tidak dapat menulis.
2. Admin dapat mengubah urutan, label, iconKey, warna, imageUrl, target, enabled, dan jadwal.
3. Menu/banner Firestore kosong mempertahankan fallback lama.
4. Uji offline dan restart aplikasi untuk memeriksa cache layout.
5. Uji target yang valid dan target tak dikenal.
6. Pastikan saldo dan transaksi tetap memakai screen/service lama.
7. Uji menu/banner dengan `startAt` dan `endAt`; perubahan jadwal dievaluasi saat snapshot Firestore diperbarui, aplikasi di-refresh, atau koneksi tersambung kembali (bukan timer presisi lokal).


## Audit keamanan F0 yang ikut diperbaiki pada branch audit
- Data UID, email, dan role tidak dicetak oleh log login/routing dan UID/role tidak ditampilkan pada pesan error akun.
- Kontak WhatsApp/email CS berasal dari `lib/config/support_contacts.dart`.
- Update dokumen `users/{uid}` oleh admin dibatasi pada field profil/status yang diizinkan; `balance`, `role`, dan `poin` tidak dapat diubah langsung dari client. Penyesuaian saldo tetap menggunakan jalur server resmi.
- Layar metode pembayaran duplikat yang tidak memiliki pemakai dihapus; layar top-up menggunakan implementasi di `screens/pembayaran/`.
