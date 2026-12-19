# Panduan Firebase Console — DesaPay

Dokumen ini adalah catatan operasional untuk menyalin konfigurasi Firestore dari GitHub ke Firebase Console. **Sumber kebenaran rules tetap file `/firestore.rules` di root repository.** Jangan menyalin potongan rules ke bagian tengah secara manual; buka file itu, salin seluruh isinya, lalu tempel ke tab Firestore Database → Rules → Publish.

## 1. Konfigurasi tema live (F1-7)

### Lokasi dokumen
- Firestore collection: `app_config`
- Document ID: `theme`
- Path lengkap: `app_config/theme`

### Contoh data yang dapat langsung disalin
Buat dokumen `theme` di collection `app_config`, lalu tambahkan field berikut:

```json
{
  "enabled": true,
  "version": 1,
  "live": {
    "enabled": true,
    "tokens": {
      "primary": "#0A55D6",
      "secondary": "#00C4FF"
    }
  }
}
```

Di Firebase Console, pilih tipe data `boolean` untuk enabled, `number` untuk version, `map` untuk live dan tokens, serta `string` untuk nilai warna. Jika menambahkan metadata audit, gunakan tipe Timestamp untuk `updatedAt` dan string UID untuk `updatedBy`; keduanya opsional dan tidak dibaca oleh aplikasi.

### Nilai yang didukung aplikasi
- `live.tokens.primary`: warna utama, string HEX `#RRGGBB` atau `#AARRGGBB`.
- `live.tokens.secondary`: warna sekunder, format sama.
- `enabled`: boolean. Jika false, aplikasi kembali ke warna default.
- `live.enabled`: boolean opsional untuk menonaktifkan konfigurasi live.
- `version`, `updatedAt`, `updatedBy`: metadata untuk pengelolaan.

Aplikasi mendengarkan snapshot dokumen secara realtime saat pengguna login. Cache lokal dipakai saat aplikasi offline. Jika dokumen tidak ada, aplikasi memakai palet default. Perubahan konfigurasi warna tidak memerlukan rebuild APK.

### Contoh mematikan tema kustom
Ubah `enabled` menjadi boolean `false`. Aplikasi kembali ke primary dan secondary default.

## 2. Firestore Rules

Rules lengkap yang berlaku untuk aplikasi berada di:
- `/firestore.rules` — file kanonis, versi penuh.
- Perubahan F1 menambahkan izin khusus `app_config/theme`: pengguna terautentikasi boleh membaca; hanya admin boleh membuat, mengubah, dan menghapus.

Potongan aturan F1 (untuk referensi, **bukan pengganti file rules lengkap**):

```javascript
match /app_config/theme {
  allow read: if signedIn();
  allow create, update, delete: if isAdmin();
}
```

Fungsi `isAdmin()` mengikuti skema saat ini: dokumen `users/{uid}` harus ada dan field `role` bernilai `"admin"`. Pastikan akun admin sudah memiliki role tersebut sebelum menguji tulis konfigurasi.

### Cara menerapkan rules
1. Buka GitHub: repository `gacoan449/Desapay`, branch `main` untuk rules yang sudah dirilis; untuk konfigurasi F2 yang belum digabung, gunakan branch `feature/f2-home-engine` dan periksa PR #16.
2. Buka file `firestore.rules` di root dan salin seluruh isinya.
3. Buka Firebase Console → Firestore Database → Rules.
4. Ganti isi editor dengan seluruh isi file, lalu klik Publish.
5. Uji dengan akun user biasa (harus bisa membaca tema, tidak boleh menulis) dan akun admin (boleh mengelola tema).

**Penting:** Jangan mengganti seluruh rules production dengan potongan F1 di atas. File root mencakup izin koleksi aplikasi lainnya. Terapkan file rules lengkap hanya setelah memeriksa bahwa branch/commit yang disalin adalah versi yang ingin dirilis.

## 3. Standar dokumentasi untuk fitur Firestore berikutnya

Setiap PR yang menambah atau mengubah integrasi Firestore wajib memperbarui dokumen ini atau menambahkan dokumen khusus di `docs/firestore/`. Catat minimal:
1. ID fase/tugas dan ringkasan perubahan.
2. Collection dan document path.
3. Field, tipe data Firestore, wajib/opsional, dan contoh JSON siap tempel.
4. Siapa yang boleh read/create/update/delete.
5. Rules lengkap yang harus diterapkan (sumber kanonis tetap `firestore.rules`).
6. Indeks yang diperlukan dan file sumbernya (`firestore.indexes.json`).
7. Dampak migrasi data, nilai default, dan langkah rollback.
8. Langkah uji user biasa, admin, dan kondisi offline bila relevan.

Template catatan fitur:

```markdown
## [Fase-Tugas] Nama fitur
- Status/commit:
- Collection/document path:
- Field dan tipe:
- Contoh JSON siap tempel:
- Akses read/create/update/delete:
- Rules yang berubah:
- Indeks:
- Migrasi dan rollback:
- Cara uji:
```

## 4. Riwayat perubahan

| Tanggal | Fase | Perubahan | File sumber |
|---|---|---|---|
| 2026-12-14 | F1-7 | Tambah konfigurasi tema live di `app_config/theme`; signed-in read, admin write | `firestore.rules`, `lib/config/theme_controller.dart` |



## 5. Konfigurasi beranda modular (F2)

F2 menambahkan tiga sumber konfigurasi yang dibaca pengguna login dan hanya dapat dikelola admin:

- `app_config/home_layout`: dokumen layout beranda, field `version` dan `live.blocks`.
- `home_menus/{menuId}`: satu dokumen per menu, field `title`, `iconKey`, `badgeColor`, `iconColor`, `target`, `enabled`, `order`; `imageUrl` opsional.
- `banners/{bannerId}`: satu dokumen per banner, field `imageUrl` (HTTPS), `badge`, `title`, `subtitle`, `target`, `enabled`, `order`.

Contoh dokumen `home_menus/wallet`:
```json
{
  "title": "E-Wallet",
  "iconKey": "wallet",
  "badgeColor": "#F5F3FF",
  "iconColor": "#7C3AED",
  "target": "ppob:E-Money",
  "enabled": true,
  "order": 7
}
```

Contoh dokumen `banners/promo-desember`:
```json
{
  "imageUrl": "https://example.com/banner.jpg",
  "badge": "PROMO",
  "title": "Promo spesial",
  "subtitle": "Penawaran untuk pengguna DesaPay",
  "target": "url:https://example.com/promo",
  "enabled": true,
  "order": 1
}
```

Rules kanonis untuk ketiga path ini berada pada root `firestore.rules` di branch `feature/f2-home-engine` selama PR F2 belum digabung. Salin seluruh isi file rules dari branch tersebut ke Firebase Console hanya setelah pemeriksaan dan persetujuan rilis; jangan mengganti rules produksi dengan snippet parsial.


## 6. Menu Layanan (F7-3)

### Koleksi
- Firestore: `home_menus/{menuId}`.
- Field opsional: `id` (jika disimpan, nilainya harus sama dengan document ID).
- Field wajib: `title` (string, 1–40), `iconKey` (string), `badgeColor` dan `iconColor` (HEX `#RRGGBB`), `target` (string), `enabled` (boolean), `order` (integer 0–10000).
- Field opsional: `imageUrl` (HTTPS, maksimal 2048 karakter), `startAt` dan `endAt` (Timestamp atau null).
- Target yang dapat dibuat melalui builder: `ppob:{kategori}` atau salah satu screen resmi `screen:pulsa`, `screen:belanjaku`, `screen:semua_layanan`, `screen:topup_saldo`, `screen:notifikasi`. URL eksternal tidak dibuat dari builder karena harus mengikuti host allowlist aplikasi.
- Jika koleksi kosong, builder menampilkan 25 menu fallback lama. Saat pertama kali menyimpan, seluruh fallback ditulis agar menu lain tidak hilang.

### Ikon
- Ikon galeri memakai `iconKey` yang sudah tersedia di `HomeMenuIconRegistry`.
- Ikon gambar disimpan di Supabase Storage bucket publik `home-menu-icons/{menuId}/{fileName}`.
- Format PNG/JPG/WebP, maksimum 1 MB. URL publik HTTPS disimpan pada `imageUrl`.
- Upload memakai Firebase ID token melalui `HybridBackendService` dan policy Storage memvalidasi issuer/audience Firebase serta role.
- File ikon yang sudah diunggah tidak dihapus otomatis ketika diganti; path lama tetap aman dan tidak mengganggu ikon aktif.
- Firebase Storage tidak digunakan untuk fitur ini agar tetap kompatibel dengan Firebase Spark.

### Hak akses
- Pengguna login: read katalog saja.
- Marketing (custom claim `adminRole=marketing`): create/update menu di Firestore dan upload ikon ke Supabase Storage.
- Super Admin: create/update dan upload ikon hanya dengan klaim TOTP.
- Delete menu dan delete file ikon tidak tersedia; gunakan `enabled=false` untuk menyembunyikan menu.

### Rules dan pengujian
- Sumber kanonis: root `firestore.rules` untuk katalog menu dan `supabase/migrations/202612190001_f7_menu_icons_storage.sql` untuk bucket/policy ikon.
- Emulator test Firestore mencakup marketing create/update, larangan delete, penolakan user biasa dan Super Admin tanpa TOTP, target tidak aman, serta URL ikon non-HTTPS.
- Migrasi bucket/policy Supabase harus diterapkan dan diverifikasi sebelum upload ikon dipakai. Tidak ada perubahan atau deploy Firebase Storage rules.
