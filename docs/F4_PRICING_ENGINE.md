# F4 — Modul Harga dan Produk

Branch kerja: feature/f4-pricing-engine
Basis: main pada commit F3 ffaf1219a87054a07353a5813022ff35d550ba19.

## Prinsip keselamatan

- Seluruh nilai uang diproses sebagai integer rupiah dan dibatasi pada safe integer JavaScript.
- Kredensial Digiflazz hanya dibaca di Cloud Functions; tidak pernah dikirim ke Flutter.
- Sinkronisasi modal tidak menimpa aturan margin, label, urutan, atau harga promo yang sudah disetel.
- Perubahan margin harus melalui pratinjau server dan konfirmasi eksplisit.
- trustedPrice tetap dihitung ulang di server saat transaksi; nilai dari klien bukan sumber kebenaran.
- Super Admin tetap harus memakai custom claim dan TOTP. Tidak ada perubahan login, MFA, bootstrap admin, saldo, PIN, debit, atau refund.
- Tidak ada deploy Firebase pada pekerjaan F4 ini.

## Checklist implementasi — status jujur

Status berikut membedakan kode yang sudah ada dari pengujian dan gerbang rilis. "Kode diterapkan" bukan berarti sudah lolos seluruh tes atau siap produksi.

| ID | Ruang lingkup | Status saat audit | Catatan / sisa verifikasi |
|---|---|---|---|
| F4-1 | Katalog, filter, pencarian SKU, cursor | Kode diterapkan | Perlu regresi UI dan indeks di staging. |
| F4-2 | Sinkron Digiflazz manual dan pemeriksaan harian | Kode diterapkan | Lock transaksi `lockUntil` sudah ditambahkan; tes dua panggilan bersamaan dan staging belum selesai. |
| F4-3 | Presedensi margin SKU > brand > kategori > global | Kode diterapkan | Matriks presedensi lengkap belum lolos tes. |
| F4-4 | Pratinjau dan penerapan massal | Kode diterapkan, pengaman tambahan | Global atau cakupan di atas 150 SKU meminta konfirmasi jumlah terdampak; perubahan rata-rata di atas 30% ditolak tanpa flag eksplisit. Perlu tes hitung cakupan dan validasi UI. |
| F4-5 | Pembulatan dan harga per Silver/Gold/Platinum/Diamond | Kode diterapkan | Matriks tiap level dan pembulatan belum lengkap diuji. |
| F4-6 | Peringatan harga di bawah modal dan SKU provider bermasalah | Kode diterapkan | `trustedPrice` mengembalikan alasan; penonaktifan dipindah ke pemanggil transaksi. Tes kasus batas masih wajib. |
| F4-7 | Riwayat dan rollback | Kode diterapkan | Guard versi ada; tes penolakan rollback saat versi berubah masih wajib. |
| F4-8 | Harga terjadwal | Kode diterapkan | Harga efektif dihitung saat baca dan transaksi; tes sebelum/sesudah waktu aktif masih wajib. |
| F4-9 | Label, urutan, harga coret/promo | Kode diterapkan | Perlu regresi visual semua kategori. |
| F4-10 | Impor/ekspor Excel | Kode diterapkan | Validasi server ada; tes baris tidak valid memblokir apply dan staging file Excel masih wajib. |
| F4-11 | Harga tepercaya pada transaksi | Sebagian diterapkan | Perbandingan `expectedPrice` vs `trustedPrice` ditambahkan untuk alur `transaction_requests` pada Pulsa dan PPOB umum. Jalur E-Wallet dan PLN yang sekarang menyimpan ke koleksi `transactions` lama belum memakai alur ini; jangan klaim seluruh layar sudah terlindungi sebelum migrasi/alur itu ditinjau. Tes integrasi harga debit belum selesai. |

## Perubahan keamanan dan batasan

- `getCatalogPrices` bersifat baca-saja: tidak menulis `products`, `price_history`, atau menonaktifkan produk.
- `trustedPrice` tidak menulis Firestore. Pemanggil transaksi menangani alasan `BELOW_COST`.
- Aturan harga memakai cache in-memory 45 detik per instance; cache dibersihkan setelah operasi perubahan aturan melalui jalur admin yang diperbarui.
- Sinkronisasi Digiflazz memakai lock Firestore transaksional pada `settings/pricing_sync`; pemanggilan saat lock aktif mengembalikan `{skipped: true, reason: "in_progress"}`.
- Klien tidak boleh menulis langsung ke `products` atau `pricing_rules`; workspace admin lama tidak lagi menyediakan editor margin langsung.
- Q4 (wajib TOTP untuk role Finance) sengaja ditunda. Tidak ada perubahan kode login atau MFA.

## File utama

- functions/pricingFunctions.js: callable admin, sinkronisasi provider, aturan margin, pratinjau, penerapan, rollback, riwayat, dan resolusi harga katalog; tidak mendaftarkan Cloud Scheduler.
- functions/transactionFlow.js: perubahan terbatas pada kalkulasi harga tepercaya dan pemeriksaan ketersediaan provider; logika debit/saldo/PIN tidak diubah. getCatalogPrices menyediakan harga per level member untuk katalog tanpa Cloud Scheduler.
- functions/bootstrap.js: mendaftarkan modul harga.
- lib/admin/admin_pricing_page.dart: workspace Finance untuk katalog, sinkron, margin, riwayat, metadata, dan Excel.
- lib/admin/admin_app.dart: mengarahkan modul Finance ke workspace F4.
- FirestoreService dan layar Pulsa, Paket Data, E-Wallet, PLN, serta PPOB umum: meminta harga terkini per level member melalui callable server.
- firestore.indexes.json: indeks filter katalog dan riwayat harga.
- functions/scripts/test-pricing-engine.js: unit test helper pricing.

## Gerbang rilis — belum boleh merge

1. CI pada SHA terbaru harus hijau untuk Node syntax/unit, Rules Emulator, Flutter test/analyze, Admin Web build, dan APK Release.
2. Tambahkan dan jalankan tes Q3: matriks presedensi, empat level member, pembulatan Rp100/Rp500, di bawah modal, provider unavailable, jadwal sebelum/sesudah efektif, requireFinance, rollback versi, impor Excel invalid, serta Dart mapping/fallback katalog.
3. Rules Emulator harus membuktikan Super Admin TOTP tetap tidak dapat menulis langsung ke `products` dan `pricing_rules`.
4. Uji transaksi staging untuk semua layar dan semua level member: harga yang dilihat sama dengan harga yang didebit; mismatch harus gagal tanpa debit. Jalur E-Wallet dan PLN lama wajib dibereskan sebelum menyatakan F4-11 lengkap.
5. Uji dua pemanggilan sinkron Digiflazz bersamaan dan pastikan hanya satu berjalan.
6. Uji perubahan massal global dan cakupan di atas 150 SKU, input konfirmasi jumlah yang salah/benar, serta batas rata-rata 30%.
7. Periksa audit log, price history, rollback, impor/ekspor, dan jadwal pada staging/test SKU.
8. Tidak ada deploy Firebase dan tidak ada merge sampai semua gerbang di atas lulus serta mendapat persetujuan.

## Sengaja ditunda

- Q4: mewajibkan `sign_in_second_factor == "totp"` untuk role Finance. Perubahan login/MFA tidak termasuk pekerjaan ini.
- Migrasi E-Wallet dan PLN dari pencatatan `transactions` lama ke alur `transaction_requests` ditunda sampai alur pembayaran dan otorisasi PIN-nya diaudit; jangan mengarahkan ulang transaksi secara spekulatif.
- Uji end-to-end produksi, deployment Firebase, dan perubahan saldo/debit/refund tidak dilakukan dalam PR ini.

