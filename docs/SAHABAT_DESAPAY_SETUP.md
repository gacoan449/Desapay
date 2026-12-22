# Sahabat DesaPay — konfigurasi rilis

1. Jalankan migrasi `202612220007_sahabat_desapay_ai.sql` pada database Supabase.
2. Tambahkan secret server-side: `supabase secrets set GEMINI_API_KEY=...` (jangan pernah menaruh key di Flutter, GitHub source, atau file .env yang dikomit).
3. Deploy Edge Function: `supabase functions deploy sahabat-desapay --project-ref sukqrxsolvukqunrurfw`.
4. Pastikan `SUPABASE_SERVICE_ROLE_KEY` tersedia pada Edge Functions environment (default Supabase secret), dan uji GET/POST menggunakan Firebase ID token yang valid.
5. Admin mengatur kuota, konteks, output token, gaya bahasa, dan maintenance melalui Command Center. Aksi simpan hanya menerima Super Admin dengan klaim TOTP.

Gemini API key yang belum tersedia membuat endpoint POST fail-closed dengan HTTP 503; tidak ada dummy key atau fallback ke client-side.
