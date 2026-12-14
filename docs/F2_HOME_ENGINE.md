# F2 — Mesin Lego Beranda DesaPay

Status: **F2 dimulai. F2-1 model blok sedang dibangun pada branch `feature/f2-home-engine`.**

## Prinsip pelaksanaan

- Beranda utama yang sekarang menjadi baseline visual; jangan mengganti susunan, spacing, warna, atau komponen yang terlihat tanpa kebutuhan dan persetujuan eksplisit.
- Migrasi dilakukan bertahap: model → registry → renderer → pemecahan widget → sumber konfigurasi.
- Selama migrasi, layout bawaan harus menghasilkan tampilan dan urutan yang sama dengan beranda saat ini.
- Blok dengan tipe yang belum dikenal atau data yang rusak dilewati tanpa membuat aplikasi crash.
- Data config hanya mengatur tampilan dan navigasi. Aksi saldo/transaksi tetap memakai service dan alur transaksi yang sudah ada.
- Tidak mengubah file transaksi, saldo, PIN, Cloud Functions, Storage Rules, atau Firestore Rules dalam pekerjaan ini tanpa persetujuan khusus.

## Checklist roadmap

| ID | Target | Status |
|---|---|---|
| F2-1 | Model `HomeBlock` dan parser layout | Dalam pengerjaan |
| F2-2 | Registry type → builder dan 10 blok awal | Belum |
| F2-3 | Renderer membaca `app_config/home_layout` dan menyusun blok secara lazy | Belum |
| F2-4 | Pecah `home_screen.dart` menjadi modul blok kecil | Belum |
| F2-5 | Ganti 21 menu hardcode dengan koleksi `home_menus` | Belum |
| F2-6 | Pemetaan `iconKey` dan ikon URL | Belum |
| F2-7 | Banner dinamis dari koleksi `banners` | Belum |
| F2-8 | Deep link seragam: `ppob:{kategori}`, `voucher:{id}`, `screen:{nama}`, `url:{alamat}` | Belum |
| F2-9 | Cache layout offline dan layout default | Belum |
| F2-10 | Skeleton dan pull-to-refresh yang memuat ulang sumber data | Belum |
| F2-11 | Targeting audience per segmen | Dalam model F2-1; integrasi renderer belum |

## Model Firestore yang direncanakan

Dokumen: `app_config/home_layout`.

Bentuk live yang didukung parser:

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

`startAt` dan `endAt` dapat berupa Firestore Timestamp atau ISO-8601 string. `audience` mendukung `all`, `new_user`, `kyc_pending`, dan map `{ "segment": "member_level", "levels": ["Gold"] }`. Segmen yang tidak dikenal tidak ditampilkan.

## File F2-1

- `lib/features/home/models/home_block.dart`: model `HomeBlock`, parser jadwal/audience, dan `HomeLayout`.
- `test/features/home/home_block_test.dart`: pengujian parsing, jadwal, audience, urutan, dan toleransi data rusak.

## Firestore dan rilis

F2 memerlukan aturan baca untuk `app_config/home_layout`, `home_menus`, dan `banners`. Aturan tersebut belum diubah pada tahap ini karena rules produksi merupakan area terlindungi. Sebelum integrasi live diaktifkan, perubahan rules harus ditinjau dan disetujui. Dokumentasi Firebase Console wajib diperbarui saat skema dan rules final ditetapkan.
