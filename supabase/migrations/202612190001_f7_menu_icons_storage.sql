-- F7-3: Supabase Storage for menu icons. Public reads; Firebase JWT-gated writes.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values (
  'home-menu-icons',
  'home-menu-icons',
  true,
  1048576,
  array['image/png','image/jpeg','image/webp']::text[]
)
on conflict (id) do update set public=excluded.public, file_size_limit=excluded.file_size_limit, allowed_mime_types=excluded.allowed_mime_types;

create policy "menu managers upload home menu icons"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'home-menu-icons'
  and (select auth.jwt()->>'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt()->>'aud') = 'desapay-9918f'
  and (
    (select auth.jwt()->>'adminRole') = 'marketing'
    or (
      (select auth.jwt()->>'adminRole') = 'super_admin'
      and (select auth.jwt()->'firebase'->>'sign_in_second_factor') = 'totp'
    )
  )
  and (storage.foldername(name))[1] = (select auth.jwt()->>'sub')
  and (storage.foldername(name))[2] ~ '^[a-z0-9][a-z0-9_-]{1,47}$'
);

create policy "menu managers update owned home menu icons"
on storage.objects for update to authenticated
using (
  bucket_id = 'home-menu-icons'
  and (select auth.jwt()->>'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt()->>'aud') = 'desapay-9918f'
  and (storage.foldername(name))[1] = (select auth.jwt()->>'sub')
  and (storage.foldername(name))[2] ~ '^[a-z0-9][a-z0-9_-]{1,47}$'
  and (
    (select auth.jwt()->>'adminRole') = 'marketing'
    or (
      (select auth.jwt()->>'adminRole') = 'super_admin'
      and (select auth.jwt()->'firebase'->>'sign_in_second_factor') = 'totp'
    )
  )
)
with check (
  bucket_id = 'home-menu-icons'
  and (storage.foldername(name))[1] = (select auth.jwt()->>'sub')
  and (storage.foldername(name))[2] ~ '^[a-z0-9][a-z0-9_-]{1,47}$'
  and (
    (select auth.jwt()->>'adminRole') = 'marketing'
    or (
      (select auth.jwt()->>'adminRole') = 'super_admin'
      and (select auth.jwt()->'firebase'->>'sign_in_second_factor') = 'totp'
    )
  )
);

create policy "menu managers delete owned home menu icons"
on storage.objects for delete to authenticated
using (
  bucket_id = 'home-menu-icons'
  and (select auth.jwt()->>'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt()->>'aud') = 'desapay-9918f'
  and (storage.foldername(name))[1] = (select auth.jwt()->>'sub')
  and (storage.foldername(name))[2] ~ '^[a-z0-9][a-z0-9_-]{1,47}$'
  and (
    (select auth.jwt()->>'adminRole') = 'marketing'
    or (
      (select auth.jwt()->>'adminRole') = 'super_admin'
      and (select auth.jwt()->'firebase'->>'sign_in_second_factor') = 'totp'
    )
  )
);
