-- Fix F7 banner Storage RLS for Firebase ID tokens.
-- Supabase receives Firebase JWTs through the custom accessToken callback.
-- Firebase ID tokens do not carry Supabase's "role": "authenticated" claim,
-- so PostgREST/Storage resolves the request as role "anon".
-- Keep the role gate broad enough for Firebase JWT transport, while the
-- signed Firebase issuer/audience, adminRole, TOTP, UID folder and banner ID
-- checks remain the actual authorization boundary.

drop policy if exists "marketing uploads owned home banners" on storage.objects;
create policy "marketing uploads owned home banners"
on storage.objects for insert to anon, authenticated
with check (
  bucket_id='home-banners'
  and (select auth.jwt()->>'iss')='https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt()->>'aud')='desapay-9918f'
  and (storage.foldername(name))[1]=(select auth.jwt()->>'sub')
  and (storage.foldername(name))[2] ~ '^[A-Za-z0-9_-]{2,128}$'
  and (
    (select auth.jwt()->>'adminRole')='marketing'
    or (
      (select auth.jwt()->>'adminRole')='super_admin'
      and (select auth.jwt()->'firebase'->>'sign_in_second_factor')='totp'
    )
  )
);

drop policy if exists "marketing updates owned home banners" on storage.objects;
create policy "marketing updates owned home banners"
on storage.objects for update to anon, authenticated
using (
  bucket_id='home-banners'
  and (select auth.jwt()->>'iss')='https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt()->>'aud')='desapay-9918f'
  and (storage.foldername(name))[1]=(select auth.jwt()->>'sub')
  and (storage.foldername(name))[2] ~ '^[A-Za-z0-9_-]{2,128}$'
  and (
    (select auth.jwt()->>'adminRole')='marketing'
    or (
      (select auth.jwt()->>'adminRole')='super_admin'
      and (select auth.jwt()->'firebase'->>'sign_in_second_factor')='totp'
    )
  )
)
with check (
  bucket_id='home-banners'
  and (select auth.jwt()->>'iss')='https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt()->>'aud')='desapay-9918f'
  and (storage.foldername(name))[1]=(select auth.jwt()->>'sub')
  and (storage.foldername(name))[2] ~ '^[A-Za-z0-9_-]{2,128}$'
  and (
    (select auth.jwt()->>'adminRole')='marketing'
    or (
      (select auth.jwt()->>'adminRole')='super_admin'
      and (select auth.jwt()->'firebase'->>'sign_in_second_factor')='totp'
    )
  )
);

drop policy if exists "marketing deletes owned home banners" on storage.objects;
create policy "marketing deletes owned home banners"
on storage.objects for delete to anon, authenticated
using (
  bucket_id='home-banners'
  and (select auth.jwt()->>'iss')='https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt()->>'aud')='desapay-9918f'
  and (storage.foldername(name))[1]=(select auth.jwt()->>'sub')
  and (storage.foldername(name))[2] ~ '^[A-Za-z0-9_-]{2,128}$'
  and (
    (select auth.jwt()->>'adminRole')='marketing'
    or (
      (select auth.jwt()->>'adminRole')='super_admin'
      and (select auth.jwt()->'firebase'->>'sign_in_second_factor')='totp'
    )
  )
);
