-- F7-3: public read-only menu icons, Firebase JWT-gated uploads.
-- This bucket is intentionally hosted on Supabase Storage so Firebase Spark
-- projects do not need Cloud Storage for Firebase / Blaze billing.
insert into storage.buckets (
  id,
  name,
  public,
  file_size_limit,
  allowed_mime_types
)
values (
  'home-menu-icons',
  'home-menu-icons',
  true,
  1048576,
  array['image/png', 'image/jpeg', 'image/webp']::text[]
)
on conflict (id) do nothing;

create policy "menu managers upload home menu icons"
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'home-menu-icons'
  and (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  and (
    (select auth.jwt() ->> 'adminRole') = 'marketing'
    or (
      (select auth.jwt() ->> 'adminRole') = 'super_admin'
      and (select auth.jwt() -> 'firebase' ->> 'sign_in_second_factor') = 'totp'
    )
  )
  and (storage.foldername(name))[1] ~ '^[a-z0-9][a-z0-9_-]{1,47}$'
);
