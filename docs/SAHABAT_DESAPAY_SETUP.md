# Sahabat DesaPay — konfigurasi rilis

## AI Sahabat
1. Pastikan migrasi `202612230003_sahabat_desapay_ai.sql` sudah diterapkan.
2. Tambahkan `GEMINI_API_KEY` sebagai Supabase Edge Function secret. Jangan menaruh key di Flutter, GitHub source, atau file yang dikomit.
3. Deploy Edge Function `sahabat-desapay`.
4. Admin mengatur ID model dan urutan fallback melalui Admin Dashboard. Model ID tidak boleh menjadi konstanta di APK atau Edge Function.

## GitHub Plugin OAuth
Pastikan semua secret berikut tersedia pada Supabase project `sukqrxsolvukqunrurfw`:
- `GITHUB_CLIENT_ID` — Client ID OAuth App GitHub.
- `GITHUB_CLIENT_SECRET` — Client secret OAuth App GitHub.
- `GITHUB_TOKEN_ENCRYPTION_KEY` — Base64 dari tepat 32 byte acak untuk AES-256-GCM (secret ini sudah dibuat sebelumnya; jangan diganti setelah token terenkripsi tersimpan).
- `SUPABASE_URL` dan `SUPABASE_SERVICE_ROLE_KEY` — secret bawaan Edge Functions Supabase.

GitHub OAuth App harus memakai callback URL persis:
`https://sukqrxsolvukqunrurfw.supabase.co/functions/v1/github-callback`

Contoh membuat encryption key satu kali:
`openssl rand -base64 32`

Jangan pernah commit nilai secret ke repository. Endpoint `github-oauth-start` akan mengembalikan nama secret yang belum ada pada properti `missing`, tanpa mengungkap nilainya. Setelah secret dilengkapi, deploy ulang `github-oauth-start` dan `github-callback`.

## Verifikasi
- Buka Plugin Hub dan tekan Hubungkan GitHub.
- `github-oauth-start` harus merespons HTTP 200 dengan URL otorisasi GitHub.
- Selesaikan OAuth; callback harus kembali ke aplikasi dengan `status=success`.
- Periksa status GitHub melalui `github-executor` action `status`.
- Uji daftar repo dan satu operasi read-only sebelum menguji penulisan.


## Google Plugin OAuth (Drive, Calendar, Gmail)
Tambahkan secret berikut di Supabase Edge Function Secrets, bukan di APK atau GitHub:
- `GOOGLE_CLIENT_ID`
- `GOOGLE_CLIENT_SECRET`
- `GOOGLE_TOKEN_ENCRYPTION_KEY` — Base64 dari tepat 32 byte acak untuk AES-256-GCM. Gunakan kunci terpisah dari `GITHUB_TOKEN_ENCRYPTION_KEY`.

Daftarkan callback URL persis:
`https://sukqrxsolvukqunrurfw.supabase.co/functions/v1/google-callback`

Aktifkan Google Drive API, Google Calendar API, dan Gmail API di Google Cloud. Atur OAuth consent screen dan akun penguji sebelum menghubungkan layanan. Drive dan Gmail memakai akses baca saja; Calendar memakai akses baca saja. UI baru akan menandai layanan Google sebagai terhubung setelah server memvalidasi akun dan token.
