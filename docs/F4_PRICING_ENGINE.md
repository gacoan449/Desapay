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

## Checklist implementasi

| ID | Ruang lingkup | Status kode | Catatan |
|---|---|---|---|
| F4-1 | Tabel produk, filter kategori/brand/status, pencarian awalan SKU, cursor | Diterapkan | Callable server membatasi ukuran halaman. |
| F4-2 | Sinkron modal Digiflazz manual dan pemeriksaan harian | Diterapkan tanpa Cloud Scheduler | Saat halaman Finance dibuka, server menjalankan sinkron jika sudah lewat 24 jam; tombol manual dapat memaksa sinkron. Tidak menambahkan Cloud Scheduler/biaya scheduler. |
| F4-3 | Margin SKU > brand > kategori > global, nominal/persen | Diterapkan | Aturan disimpan di pricing_rules; aturan yang lebih spesifik menang. |
| F4-4 | Edit massal dengan pratinjau harga lama/baru | Diterapkan dengan batas | Mendukung SKU terpilih, satu kategori, brand, atau global; maksimal 150 SKU per operasi. Cakupan besar menampilkan 150 sampel dan aturan berlaku ke seluruh cakupan. |
| F4-5 | Pembulatan Rp100/Rp500 dan harga per level member | Diterapkan | Harga Silver/Gold/Platinum/Diamond disimpan server-side, ditampilkan sesuai profil member, dan dihitung ulang oleh trustedPrice. |
| F4-6 | Peringatan rugi, margin minimum, SKU gangguan; opsi nonaktif otomatis | Diterapkan | Pratinjau menampilkan peringatan; pilihan nonaktif otomatis berlaku saat harga hasil aturan tidak melebihi modal. SKU provider-unavailable ditolak oleh server transaksi. |
| F4-7 | price_history, rollback | Diterapkan | Rollback memeriksa versi aturan agar tidak menimpa perubahan yang lebih baru. Riwayat sinkronisasi dan metadata tampilan juga dicatat. |
| F4-8 | Harga berlaku pada tanggal tertentu | Diterapkan tanpa scheduler berbayar | Aturan menyimpan waktu aktif dan fallback; transaction trustedPrice serta callable getCatalogPrices memilih aturan yang sudah efektif berdasarkan waktu server. |
| F4-9 | Label, urutan, harga coret/promo | Diterapkan | Label, urutan, dan harga coret ditampilkan di layar Pulsa, Paket Data, E-Wallet, PLN, dan katalog PPOB umum. |
| F4-10 | Impor/ekspor Excel | Diterapkan dengan batas | Ekspor semua hasil filter sampai 5.000 produk; impor 1–150 SKU per operasi, termasuk margin nominal dan metadata tampilan, dengan pratinjau harga lama/baru dan batch atomik. |
| F4-11 | Harga tepercaya di server | Diterapkan di kode | transactionFlow.js mengambil harga dari engine server dan menolak SKU yang tidak aktif, test, atau dinyatakan tidak tersedia provider. Perlu uji transaksi end-to-end di staging sebelum rilis. |

## File utama

- functions/pricingFunctions.js: callable admin, sinkronisasi provider, aturan margin, pratinjau, penerapan, rollback, riwayat, dan resolusi harga katalog; tidak mendaftarkan Cloud Scheduler.
- functions/transactionFlow.js: perubahan terbatas pada kalkulasi harga tepercaya dan pemeriksaan ketersediaan provider; logika debit/saldo/PIN tidak diubah. getCatalogPrices menyediakan harga per level member untuk katalog tanpa Cloud Scheduler.
- functions/bootstrap.js: mendaftarkan modul harga.
- lib/admin/admin_pricing_page.dart: workspace Finance untuk katalog, sinkron, margin, riwayat, metadata, dan Excel.
- lib/admin/admin_app.dart: mengarahkan modul Finance ke workspace F4.
- FirestoreService dan layar Pulsa, Paket Data, E-Wallet, PLN, serta PPOB umum: meminta harga terkini per level member melalui callable server.
- firestore.indexes.json: indeks filter katalog dan riwayat harga.
- functions/scripts/test-pricing-engine.js: unit test helper pricing.

## Gate sebelum merge/rilis

1. Semua workflow PR harus hijau: Node syntax/unit tests, Firestore Rules Emulator, Flutter tests/analyze, Admin Web build, dan APK Release.
2. Uji manual di staging dengan akun Finance dan Super Admin TOTP: sinkron, margin tiap scope, pembulatan, pratinjau, jadwal, rollback, Excel, serta akses role.
3. Uji transaksi memakai harga server dan pastikan harga yang tampil sama dengan harga yang didebit untuk Silver, Gold, Platinum, dan Diamond; lakukan pengujian hanya di staging/test SKU.
4. Periksa audit log dan riwayat untuk setiap operasi.
5. Jangan deploy Firebase atau mengubah konfigurasi produksi sebagai bagian dari PR ini.
