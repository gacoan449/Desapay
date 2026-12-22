# Tahap 4 — Audit & Fondasi Migrasi PPOB / Digiflazz / TriPay

Tanggal: 22 Desember 2026  
Basis: `main` commit `405862d7d1dd9769e05654256350940acb688f75`  
Branch: `migration/phase4-ppob-digiflazz-audit`

## Tujuan dan batas

Tahap ini memindahkan backend PPOB secara bertahap ke Supabase Edge Functions pada Firebase Spark + Supabase Free. Dokumen ini adalah audit kontrak dan rencana implementasi; **bukan klaim bahwa transaksi produksi sudah dimigrasikan atau siap cutover**.

Tidak boleh ada perubahan produksi pada saldo, ledger, PIN, debit/refund, status transaksi aktif, TriPay, Digiflazz, atau Edpoin sampai ada implementasi setara, pengujian deterministik, staging non-produksi, dan rekonsiliasi yang disetujui. Tidak memakai Firebase Blaze/Cloud Functions, VPS, atau secret dummy.

## Temuan dari source Firebase yang diaudit

### 1. Digiflazz price list / saldo modal

- `digiflazzPriceList`: Finance/Super Admin; signature MD5(username + apiKey + `pricelist`); meminta `cmd=prepaid`.
- `digiflazzCekSaldo`: Finance/Super Admin; signature MD5(username + apiKey + `depo`); meminta `cmd=deposit`.
- Katalog sync dan pricing sudah memiliki kandidat migrasi pada PR #56. Jangan membuat implementasi harga kedua. `digiflazzCekSaldo` adalah read-only provider balance tetapi tetap memerlukan kredensial server-only dan admin auth/TOTP.

### 2. Digiflazz prepaid transaction

`digiflazzKirimTransaksi` melakukan lebih dari sekadar request provider:
- Memvalidasi SKU, nomor pelanggan, request ID, dan mengambil trusted price dari sumber server.
- Membentuk ref deterministik dari UID + request ID, memeriksa transaksi yang sudah ada, dan menolak penggunaan ulang request ID dengan payload berbeda.
- Memerlukan `pin_authorization_id` 64 karakter hex; memvalidasi UID, request ID, SKU, customer number, masa berlaku, dan status consumed di transaksi Firestore.
- Membuat transaksi lokal, menulis histori, melakukan debit saldo, lalu mengirim ke provider.
- Memiliki jalur kegagalan dan kompensasi/refund yang harus dipetakan secara tepat sebelum migrasi.

**Implikasi:** jangan memindahkan pemanggil ke handler baru sebelum satu operasi atomik yang mengikat reservasi saldo, otorisasi PIN sekali pakai, idempotency key, dan pencatatan provider attempt tersedia. Jangan mengirim ulang provider request jika hasil sebelumnya tidak pasti.

### 3. Status & rekonsiliasi Digiflazz

- `digiflazzCekTransaksi`: memeriksa kepemilikan transaksi; Finance/CS/Super Admin dapat mengakses lintas pengguna; status terminal lokal tidak boleh memicu perubahan finansial ulang.
- `reconcileLegacyDigiflazzTransactions`: scheduler setiap lima menit, mengambil hingga 100 transaksi berstatus PROCESSING/PENDING/REFUND_PENDING. Status provider sukses mengubah status hanya jika belum terminal; status gagal masuk REFUND_PENDING lalu mencoba refund; hasil tidak pasti harus tetap dapat direkonsiliasi.
- Scheduler lama adalah Firebase Cloud Function dan tidak boleh dideploy ulang. Penggantinya kelak harus dijalankan melalui Supabase Edge Function yang dipanggil terjadwal dari mekanisme yang tersedia pada paket gratis, atau pemanggilan terkontrol; jangan mengasumsikan cron tersedia tanpa memeriksa kuota dan konfigurasi proyek.

### 4. Deposit & TriPay

- `digiflazzMintaDeposit`: Finance/Super Admin; membuat tiket deposit dengan nominal, bank, dan nama pemilik; bukan transaksi saldo pengguna.
- `tripayCallback`: HTTP POST, signature dihitung atas raw body JSON asli, header callback signature wajib, event dan status di-allowlist, reference/merchant_ref/nominal divalidasi, lalu dokumen top-up diproses dalam transaksi database.
- Callback harus idempotent terhadap reference/merchant_ref dan status terminal. Jangan mengubah alur top-up atau ledger sebelum validasi signature dan kontrak nominal diverifikasi penuh.

### 5. Edpoin

- `edpoinTransactionRequest` mengikuti pola transaksi prepaid: trusted price, request ID deterministik, validasi kepemilikan/payload duplikat, otorisasi PIN sekali pakai, transaksi lokal, debit, provider attempt, dan kompensasi.
- Edpoin harus menjadi provider adapter terpisah; jangan mencampur kredensial, signature, status, atau retry Digiflazz dan Edpoin.

## Target arsitektur Tahap 4

- Flutter → Supabase Edge Function; Firebase ID token diverifikasi di handler dengan shared Firebase JWT verifier.
- Otorisasi role dan bukti TOTP/current claims diverifikasi server-side untuk operasi admin.
- PostgreSQL menjadi sumber kebenaran untuk state transaksi baru; Firestore lama tetap dibaca untuk kompatibilitas/rekonsiliasi selama cutover bertahap.
- Provider adapter hanya menerima secret dari Supabase Edge Function environment; secret tidak pernah dikirim ke Flutter, Firestore, log, atau GitHub.
- Setiap permintaan provider memiliki idempotency key, request hash, attempt number, provider reference, dan status hasil yang dapat diaudit.

### Status transaksi yang wajib dipertahankan

`CREATED → RESERVED → SUBMITTING → PENDING_PROVIDER / UNKNOWN → SUCCEEDED`

Kegagalan yang terbukti dari provider dapat bergerak ke `FAILED` lalu `REVERSED` setelah kompensasi terverifikasi. Timeout, koneksi terputus, atau respons malformed setelah request terkirim harus menjadi `UNKNOWN` / `MANUAL_REVIEW`, bukan langsung refund atau retry provider. Status terminal tidak boleh diproses dua kali.

### Gerbang keselamatan finansial

1. Harga trusted dihitung di server dan dibandingkan dengan expected price; mismatch hard-fail sebelum PIN dikonsumsi atau saldo diubah.
2. Reservasi saldo dan konsumsi otorisasi PIN harus terlindungi dari race condition.
3. Debit/reservasi hanya satu kali per idempotency key.
4. Provider submission menggunakan reference stabil; retry hanya setelah hasil attempt sebelumnya diketahui aman.
5. Timeout provider mempertahankan dana dalam status reserved/unknown sampai rekonsiliasi membuktikan sukses atau gagal.
6. Refund/reversal hanya satu kali dan harus punya ledger reference yang unik.
7. Webhook signature diverifikasi dari raw bytes; deduplikasi event dan transisi status dilakukan atomik.
8. Audit log mencatat actor, action, reference, status lama/baru, provider attempt, dan alasan tanpa menyimpan secret atau PIN.

## Urutan implementasi

| Batch | Lingkup | Batas |
|---|---|---|
| 4A | Provider adapters read-only: Digiflazz price-list/saldo, normalisasi response, mock transport, sanitasi log | Tidak ada transaksi pengguna |
| 4B | Status lookup dan webhook verifier + event inbox/idempotency | Tidak melakukan debit/refund |
| 4C | Transaksi Digiflazz prepaid: state machine, idempotency, reservation/PIN contract, provider attempts | Feature-flag nonaktif; hanya mock/staging |
| 4D | Rekonsiliasi dan reversal/refund yang terikat ledger | Tidak menyentuh produksi |
| 4E | TriPay callback dan top-up event idempotency | Cutover pembayaran tetap terlarang |
| 4F | Edpoin adapter dan transaksi terpisah | Mock/staging dahulu |

## Acceptance tests wajib (tanpa secret nyata)

- Mock provider sukses, gagal eksplisit, timeout sebelum respons, malformed JSON, HTTP 4xx/5xx, dan koneksi terputus setelah request terkirim.
- Request ID sama + payload sama mengembalikan transaksi lama; request ID sama + payload berbeda ditolak.
- Dua request paralel dengan idempotency key sama hanya menghasilkan satu reservasi dan satu provider attempt.
- PIN expired, salah UID, salah SKU/customer, sudah consumed, atau request ID mismatch ditolak tanpa debit.
- Expected-price mismatch ditolak sebelum PIN consumed dan sebelum saldo berubah.
- Provider timeout menghasilkan UNKNOWN dan mempertahankan reserved balance; tidak auto-refund dan tidak mengirim ulang.
- Provider success/failure webhook duplikat tidak mengulang transisi, debit, atau reversal.
- Rekonsiliasi dua kali terhadap transaksi sama menghasilkan state/ledger yang sama (idempotent).
- Refund gagal/timeout menjadi MANUAL_REVIEW, bukan dianggap berhasil.
- Signature TriPay salah, raw body berubah, event/status tidak dikenal, nominal mismatch, dan callback duplikat ditolak/diabaikan dengan benar.
- Log dan response tidak membocorkan API key, private key, PIN, atau token.

## Rahasia saat rilis

Pengguna akan menambahkan seluruh secret sendiri pada tahap rilis. Sampai saat itu, implementasi dan CI menggunakan mock/stub; jangan membuat nilai dummy dan jangan meminta secret melalui chat. Secret kandidat yang perlu dipetakan per adapter: Digiflazz username/API key, Edpoin credentials, TriPay private key, Firebase service account untuk Firestore legacy bridge, serta Supabase service role hanya di environment server. Nama dan kebutuhan final harus dicocokkan dengan code adapter sebelum release.

## Tidak termasuk / larangan

- Tidak mengubah `pin`, `request-withdrawal`, `payment-webhook`, wallet ledger, balance, debit/refund, dan PIN production.
- Tidak deploy Edge Function ke proyek production pada batch audit ini.
- Tidak menjalankan Firebase Functions, tidak upgrade Firebase Blaze, tidak membuat Supabase branch berbayar.
- Tidak menghapus Firebase callable lama sampai caller, trafik, dan rekonsiliasi terbukti aman.
- Tidak mengklaim Tahap 4 selesai sampai seluruh batch 4A–4F lulus test, staging parity, dan release gate.


## Progress update — 22 Desember 2026

### Implementasi tambahan 4C (fondasi provider, belum terhubung ke transaksi)

- `digiflazz_transaction.ts` menambahkan adapter submit satu-kali ke endpoint transaksi Digiflazz dengan kontrak legacy yang diverifikasi dari source: `cmd=topup`, SKU, customer number, ref_id, dan MD5(username + apiKey + ref_id). Adapter status lookup memakai `cmd=status` dan MD5(username + apiKey + `status` + ref_id), hanya membaca status transaksi yang sudah ada.
- Adapter tidak melakukan retry otomatis. Network exception, HTTP 5xx, dan response malformed setelah request dikirim dinormalisasi menjadi `UNKNOWN`; caller wajib mempertahankan reservasi dan melakukan status lookup berdasarkan ref_id.
- Status provider `SUKSES` dipetakan ke SUCCESS, `GAGAL` ke FAILED, dan status lain ke PENDING. Input divalidasi sebelum transport dipanggil.
- Mock tests mencakup signature, payload, satu kali request, sukses, gagal, pending, network ambiguity, 5xx, malformed response, dan input invalid.
- Workflow PPOB kini memasukkan adapter submit ke `deno check`; run terbaru pada SHA `a41e394781efc2fd2701c0469347a48ad8f5edff` lulus untuk workflow PPOB Provider Tests.

**Batas:** adapter ini belum dipanggil oleh Edge Function transaksi, belum terhubung ke PostgreSQL reservation/PIN/ledger, dan tidak ada secret/provider request nyata. Ini bukan bukti bahwa 4C, 4D, atau Tahap 4 selesai.
