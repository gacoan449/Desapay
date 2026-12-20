-- Restrict product image writes to TOTP-authenticated admin roles.
-- Public reads remain enabled by the product-images bucket setting.
drop policy if exists "uid manages own product images" on storage.objects;
drop policy if exists "user can upload own product images" on storage.objects;
drop policy if exists "user can replace own product images" on storage.objects;
drop policy if exists "user can delete own product images" on storage.objects;
drop policy if exists "admin roles upload product images" on storage.objects;
drop policy if exists "admin roles update product images" on storage.objects;
drop policy if exists "admin roles delete product images" on storage.objects;

create policy "admin roles upload product images"
on storage.objects for insert to anon, authenticated
with check (
  bucket_id = 'product-images'
  and (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  and (select auth.jwt() ->> 'adminRole') in ('super_admin', 'ops', 'marketing')
  and (select auth.jwt() -> 'firebase' ->> 'sign_in_second_factor') = 'totp'
  and (storage.foldername(name))[1] = (select auth.jwt() ->> 'sub')
);

create policy "admin roles update product images"
on storage.objects for update to anon, authenticated
using (
  bucket_id = 'product-images'
  and (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  and (select auth.jwt() ->> 'adminRole') in ('super_admin', 'ops', 'marketing')
  and (select auth.jwt() -> 'firebase' ->> 'sign_in_second_factor') = 'totp'
  and (storage.foldername(name))[1] = (select auth.jwt() ->> 'sub')
)
with check (
  bucket_id = 'product-images'
  and (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  and (select auth.jwt() ->> 'adminRole') in ('super_admin', 'ops', 'marketing')
  and (select auth.jwt() -> 'firebase' ->> 'sign_in_second_factor') = 'totp'
  and (storage.foldername(name))[1] = (select auth.jwt() ->> 'sub')
);

create policy "admin roles delete product images"
on storage.objects for delete to anon, authenticated
using (
  bucket_id = 'product-images'
  and (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  and (select auth.jwt() ->> 'adminRole') in ('super_admin', 'ops', 'marketing')
  and (select auth.jwt() -> 'firebase' ->> 'sign_in_second_factor') = 'totp'
  and (storage.foldername(name))[1] = (select auth.jwt() ->> 'sub')
);
