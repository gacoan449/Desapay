# Audit UX DesaPay

Audit ini mencatat elemen yang tampak dapat diketuk pada alur pengguna yang diperiksa. Status \`berfungsi\` berarti ada tujuan navigasi/aksi di kode; bukan klaim bahwa backend pihak ketiga atau transaksi produksi sudah diuji langsung.

| Layar | Elemen yang bisa diketuk | Tujuan | Status |
|---|---|---|---|
| Beranda | Menu **Belanjaku** | \`screen:belanjaku\` → BelanjakuHomeScreen | berfungsi |
| Beranda | Menu **Pulsa** | \`screen:pulsa\` → PulsaScreen | berfungsi |
| Beranda | Menu bertarget \`ppob:<kategori>\` | PpobGenericScreen untuk kategori terkait | berfungsi; disembunyikan bila katalog aktif tidak memiliki produk kategori tersebut |
| Beranda | Menu **Semua** | \`screen:semua_layanan\` → SemuaLayananScreen | berfungsi |
| Beranda | Menu **Top Up Saldo** (bila dikonfigurasi) | \`screen:topup_saldo\` → TopupSaldoScreen | berfungsi |
| Beranda | Menu **Notifikasi** (bila dikonfigurasi) | \`screen:notifikasi\` → NotifikasiScreen | berfungsi |
| Beranda | Menu dengan target tidak dikenal | Tidak menavigasi; resolver mengembalikan \`false\` | nonaktif aman |
| Beranda | Banner tanpa target | Tidak ada navigasi | nonaktif sengaja |
| Beranda | Banner dengan target | Resolver HomeDeepLink; URL luar hanya HTTPS dan host allowlist | berfungsi bila target valid |
| Beranda | Kartu promo **Pulsa & Data** | \`screen:pulsa\` | berfungsi |
| Beranda | Kartu promo **Layanan Tersedia** | \`screen:semua_layanan\` | berfungsi |
| Beranda | Kartu promo **Top Up Digital** | \`screen:semua_layanan\` | berfungsi |
| Beranda | Tombol sembunyikan saldo | Menyembunyikan/menampilkan nominal di layar | berfungsi |
| Beranda | Tarik layar ke bawah | Refresh menu, banner, dan layout | berfungsi |
| Semua Layanan | Pulsa Murah, Paket Data, Telkom | Membuka PpobGenericScreen untuk produk terkait | berfungsi; bergantung pada katalog |
| Semua Layanan | Top Up Games, DANA, GoPay, ShopeePay, OVO, LinkAja, Streaming | Membuka PpobGenericScreen; e-wallet memakai filter merek | berfungsi; bergantung pada katalog |
| Semua Layanan | Tagihan PLN pascabayar, PDAM, BPJS, TV Kabel | Tidak ditampilkan karena inquiry/pembayaran belum didukung | nonaktif sengaja |
| Riwayat Transaksi | Baris transaksi | Membuka TransaksiDetailScreen | berfungsi |
| Detail Transaksi | Salin | Menyalin rincian struk ke clipboard | berfungsi |
| Detail Transaksi | Bagikan | Membuka system share sheet | berfungsi |
| Riwayat Transaksi | Tarik layar ke bawah / Coba lagi | Memuat ulang query riwayat | berfungsi |
| Dompet / Top Up Saldo | Aksi top up yang disediakan layar | TopupSaldoScreen dan alur top up yang ada | butuh backend/provider sesuai metode |
| Belanjaku | Kategori | BelanjakuProductListScreen | berfungsi |
| Belanjaku | Kartu produk | BelanjakuProductDetailScreen | berfungsi |
| Belanjaku | Ikon keranjang | BelanjakuCartScreen | berfungsi |
| Keranjang | Lanjut Checkout | BelanjakuCheckoutScreen | berfungsi; pemrosesan pesanan memerlukan callable backend |
| Pesanan Saya | Baris pesanan | BelanjakuOrderDetailScreen | berfungsi |
| Belanjaku | Error katalog/layout | Menampilkan pesan dan Coba lagi; bagian lain tetap dirender | berfungsi |
| Pusat Bantuan CS | Tambah foto / Kirim Keluhan | Memilih lampiran / mengirim tiket | berfungsi; memerlukan Firebase Storage/Firestore |
| Pusat Bantuan CS | Keluhan Saya | KeluhanSayaScreen | berfungsi |
| Keluhan Saya | Baris keluhan | KeluhanDetailScreen | berfungsi |
| Keluhan Detail | Lampiran dan percakapan | Membaca data tiket dan percakapan | butuh koneksi dan izin backend |
| Keluhan Detail | Coba lagi saat percakapan gagal | Membuka ulang detail untuk mengulang stream | berfungsi |

## Keputusan layanan nonaktif

- Tile pascabayar Tagihan PLN, PDAM, BPJS, dan TV Kabel disembunyikan dari Semua Layanan.
- Menu default \`pln-pasca\`, \`pdam\`, \`bpjs\`, dan \`tv\` tidak disediakan.
- **Token PLN prabayar** tetap merupakan kategori tersendiri dan tidak disamakan dengan tagihan PLN pascabayar.
- Menu PPOB yang kategori katalog aktifnya kosong disembunyikan. Menu non-PPOB dan menu **Semua** tetap tersedia.
- Jika katalog gagal dibaca, menu tidak disembunyikan berdasarkan asumsi; aplikasi menampilkan pesan error dan tombol Coba lagi.

## Batas audit

- Audit ini tidak mengubah autentikasi admin/MFA, saldo, PIN, pemrosesan transaksi, debit/refund, rumus harga F4, Firestore Rules, atau Firebase Functions.
- Tidak ada deploy atau merge dalam pekerjaan audit ini.
- Status navigasi di atas berasal dari pemeriksaan kode. Pengujian integrasi perangkat, kredensial provider, dan operasi backend tetap harus diverifikasi pada lingkungan uji/produksi yang sesuai.
