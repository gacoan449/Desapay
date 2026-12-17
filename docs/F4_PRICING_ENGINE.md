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

Status kode di bawah merujuk pada implementasi di branch ini. Status CI dan uji staging harus diperiksa terpisah; kode yang sudah ditulis bukan bukti siap produksi.

| ID | Ruang lingkup | Status implementasi | Bukti / sisa gerbang |
|---|---|---|---|
| F4-1 | Katalog, filter, pencarian SKU, cursor | Implementasi tersedia | Regresi UI, indeks Firestore, dan staging masih wajib. |
| F4-2 | Sinkron Digiflazz manual dan pemeriksaan berkala saat Finance membuka halaman | Implementasi tersedia | Lock transaksional settings/pricing_sync.lockUntil; tes dua pemanggilan bersamaan ada. Uji provider/staging masih wajib. |
| F4-3 | Presedensi SKU > brand > kategori > global | Implementasi dan unit test tersedia | Tes fallback ke sellingPrice lama lalu cost + margin juga tersedia. |
| F4-4 | Pratinjau, apply massal, konfirmasi cakupan | Implementasi tersedia | Global atau lebih dari 150 SKU meminta jumlah tepat; seluruh SKU cakupan diproses, bukan hanya 150 sampel. Perubahan rata-rata seluruh cakupan di atas 30% memerlukan checkbox/flag eksplisit. Uji staging masih wajib. |
| F4-5 | Harga Silver/Gold/Platinum/Diamond dan pembulatan Rp100/Rp500 | Implementasi dan unit test tersedia | Perlu verifikasi sampel harga nyata di staging. |
| F4-6 | Proteksi harga di bawah modal dan ketersediaan provider | Implementasi dan unit test tersedia | trustedPrice mengembalikan alasan tanpa menulis Firestore. Pemanggil transaksi hanya melakukan auto-disable jika aturan meminta disableLossProducts. |
| F4-7 | Riwayat dan rollback | Implementasi tersedia | Pengecekan versi dan penulisan rollback berada dalam satu Firestore transaction; tes versi berubah tersedia. |
| F4-8 | Harga terjadwal | Implementasi dan unit test tersedia | Harga efektif dihitung saat baca dan transaksi tanpa Cloud Scheduler. |
| F4-9 | Label, urutan, harga promo/coret | Implementasi tersedia | Perlu regresi visual dan validasi data katalog di staging. |
| F4-10 | Impor/ekspor Excel | Implementasi tersedia | Pratinjau dan apply memakai validasi baris yang sama; SKU duplikat, angka/label/urutan/harga promo invalid menolak seluruh impor sebelum konfirmasi. Unit test validasi tersedia. |
| F4-11 | Harga katalog sama dengan harga yang didebit | Implementasi tersedia untuk layar yang disebut | Pulsa, Paket Data, E-Wallet, PLN, dan PPOB umum memakai harga katalog server dan mengirim expectedPrice. transactionFlow.js membandingkan sebelum otorisasi PIN dikonsumsi dan sebelum debit. Mismatch menjadi FAILED / PRICE_CHANGED, tanpa debit; layar menampilkan “Harga berubah, muat ulang” dan memuat ulang katalog. Unit test harga sama/berbeda dan saldo tidak berubah tersedia. Uji staging lintas level member masih wajib. |

## Perubahan keamanan dan batasan

- getCatalogPrices bersifat baca-saja: tidak menulis products, price_history, dan tidak menonaktifkan produk.
- trustedPrice tidak memiliki efek samping. Penandaan BELOW_COST dilakukan pemanggil transaksi, hanya jika aturan mengaktifkan disableLossProducts.
- Cache aturan in-memory 45 detik per instance. Operasi admin yang mengubah aturan membersihkan cache instance; TTL membatasi data lama antar-instance.
- Sinkronisasi Digiflazz memakai lock Firestore transaksional pada settings/pricing_sync; pemanggilan ketika lock aktif mengembalikan {skipped: true, reason: "in_progress"}.
- Klien tidak dapat membuat, mengubah, atau menghapus products maupun pricing_rules. Konsol admin lama tidak lagi mengedit margin langsung; perubahan status produk diarahkan ke callable admin.
- Harga pada layar katalog memakai hasil getCatalogPrices per level member; jika callable gagal, fallback memakai harga terakhir yang tersimpan. Server tetap menjadi otoritas harga transaksi.
- Q4 (mewajibkan sign_in_second_factor == "totp" untuk role Finance) sengaja ditunda karena instruksi awal menyebut opsional jika disetujui. Super Admin tetap diwajibkan TOTP oleh pemeriksaan akses Finance yang ada.
- Tidak ada perubahan login, MFA, bootstrap admin, saldo, PIN server, debit, atau refund. Alur layar memakai callable otorisasi PIN yang sudah ada.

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

1. CI pada SHA HEAD terbaru wajib hijau untuk Node syntax/unit, Rules Emulator, Flutter test/analyze, Admin Web build, dan APK Release.
2. Rules Emulator wajib membuktikan Super Admin TOTP tidak dapat create/update/delete products atau pricing_rules.
3. Uji staging transaksi untuk Pulsa, Paket Data, E-Wallet, PLN, dan PPOB umum pada Silver/Gold/Platinum/Diamond: harga yang ditampilkan harus sama dengan harga debit; mismatch harus berakhir PRICE_CHANGED tanpa debit.
4. Uji sinkron Digiflazz dua panggilan bersamaan, lock kedaluwarsa, dan manual force sync terhadap provider.
5. Uji global dan cakupan lebih dari 150 SKU: jumlah konfirmasi salah ditolak, jumlah tepat diproses ke seluruh cakupan, dan perubahan rata-rata >30% ditolak tanpa flag.
6. Uji riwayat, rollback versi bersaing, jadwal sebelum/sesudah aktif, import Excel valid/invalid, export, dan tampilan promo pada staging.
7. Periksa log transaksi, idempotensi, status provider, dan tidak ada penulisan klien langsung ke products/pricing_rules.
8. Tidak ada deploy Firebase dan tidak ada merge sampai semua gerbang lulus serta mendapat persetujuan eksplisit.

## Tes yang tersedia di branch

- functions/scripts/test-transaction-price.js: harga sama/berbeda, expectedPrice invalid, dan saldo tidak berubah pada mismatch.
- functions/scripts/test-pricing-engine.js: presedensi, fallback legacy, empat tier, pembulatan, harga di bawah modal, provider unavailable, jadwal, requireFinance, rollback version, validasi impor, dan dua lock sync bersamaan.
- functions/scripts/test-firestore-rules.js: Super Admin TOTP tidak dapat create/update/delete products dan pricing_rules.
- test/services/firestore_service_pricing_test.dart: pemetaan level member dan fallback harga katalog.

## Sengaja ditunda

- Q4: mewajibkan TOTP untuk role Finance. Tidak mengubah kode login/MFA tanpa persetujuan terpisah.
- Pengujian end-to-end provider dan staging nyata; tidak ada kredensial provider yang digunakan dalam CI.
- Deployment Firebase dan merge PR.

