-- F7-6: dedicated public-read banner bucket with manager-owned writes.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('home-banners','home-banners',true,2097152,array['image/png','image/jpeg','image/webp']::text[])
on conflict(id) do update set public=excluded.public, file_size_limit=excluded.file_size_limit, allowed_mime_types=excluded.allowed_mime_types;

create policy "marketing uploads owned home banners"
on storage.objects for insert to authenticated
with check (
  bucket_id='home-banners'
  and (select auth.jwt()->>'iss')='https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt()->>'aud')='desapay-9918f'
  and (storage.foldername(name))[1]=(select auth.jwt()->>'sub')
  and (storage.foldername(name))[2] ~ '^[A-Za-z0-9_-]{2,128}$'
  and ((select auth.jwt()->>'adminRole')='marketing'
    or ((select auth.jwt()->>'adminRole')='super_admin'
      and (select auth.jwt()->'firebase'->>'sign_in_second_factor')='totp'))
);

create policy "marketing updates owned home banners"
on storage.objects for update to authenticated
using (
  bucket_id='home-banners'
  and (select auth.jwt()->>'iss')='https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt()->>'aud')='desapay-9918f'
  and (storage.foldername(name))[1]=(select auth.jwt()->>'sub')
  and (storage.foldername(name))[2] ~ '^[A-Za-z0-9_-]{2,128}$'
  and ((select auth.jwt()->>'adminRole')='marketing'
    or ((select auth.jwt()->>'adminRole')='super_admin'
      and (select auth.jwt()->'firebase'->>'sign_in_second_factor')='totp'))
)
with check (
  bucket_id='home-banners'
  and (select auth.jwt()->>'iss')='https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt()->>'aud')='desapay-9918f'
  and (storage.foldername(name))[1]=(select auth.jwt()->>'sub')
  and (storage.foldername(name))[2] ~ '^[A-Za-z0-9_-]{2,128}$'
  and ((select auth.jwt()->>'adminRole')='marketing'
    or ((select auth.jwt()->>'adminRole')='super_admin'
      and (select auth.jwt()->'firebase'->>'sign_in_second_factor')='totp'))
);

create policy "marketing deletes owned home banners"
on storage.objects for delete to authenticated
using (
  bucket_id='home-banners'
  and (select auth.jwt()->>'iss')='https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt()->>'aud')='desapay-9918f'
  and (storage.foldername(name))[1]=(select auth.jwt()->>'sub')
  and (storage.foldername(name))[2] ~ '^[A-Za-z0-9_-]{2,128}$'
  and ((select auth.jwt()->>'adminRole')='marketing'
    or ((select auth.jwt()->>'adminRole')='super_admin'
      and (select auth.jwt()->'firebase'->>'sign_in_second_factor')='totp'))
);
