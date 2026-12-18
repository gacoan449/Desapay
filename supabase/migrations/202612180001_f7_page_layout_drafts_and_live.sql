-- F7-1/2: persistent page-layout drafts and published snapshots.
-- Firebase Spark remains the identity provider; Supabase Free stores JSON layouts.
-- No Edge Function, paid service, or Firebase deployment is required.

create table if not exists public.page_layout_drafts (
  page_key text primary key
    check (page_key ~ '^[a-z][a-z0-9_]{1,63}$'),
  config jsonb not null
    check (jsonb_typeof(config) = 'object' and pg_column_size(config) <= 262144),
  version bigint not null default 1 check (version > 0),
  updated_by text not null,
  updated_at timestamptz not null default now()
);

create table if not exists public.page_layout_live (
  page_key text primary key
    check (page_key ~ '^[a-z][a-z0-9_]{1,63}$'),
  config jsonb not null
    check (jsonb_typeof(config) = 'object' and pg_column_size(config) <= 262144),
  version bigint not null default 1 check (version > 0),
  published_by text not null,
  published_at timestamptz not null default now()
);

alter table public.page_layout_drafts enable row level security;
alter table public.page_layout_live enable row level security;

revoke all on public.page_layout_drafts from anon, authenticated;
revoke all on public.page_layout_live from anon, authenticated;
grant select, insert, update on public.page_layout_drafts to anon, authenticated;
grant select, insert, update on public.page_layout_live to anon, authenticated;

create policy "Firebase TOTP super admin manages page layout drafts"
on public.page_layout_drafts for all to anon, authenticated
using (
  (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  and (select auth.jwt() ->> 'adminRole') = 'super_admin'
  and (select auth.jwt() -> 'firebase' ->> 'sign_in_second_factor') = 'totp'
  and updated_by = (select auth.jwt() ->> 'sub')
)
with check (
  (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  and (select auth.jwt() ->> 'adminRole') = 'super_admin'
  and (select auth.jwt() -> 'firebase' ->> 'sign_in_second_factor') = 'totp'
  and updated_by = (select auth.jwt() ->> 'sub')
);

create policy "Firebase users read published page layouts"
on public.page_layout_live for select to anon, authenticated
using (
  (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
);

create policy "Firebase TOTP super admin publishes page layouts"
on public.page_layout_live for insert to anon, authenticated
with check (
  (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  and (select auth.jwt() ->> 'adminRole') = 'super_admin'
  and (select auth.jwt() -> 'firebase' ->> 'sign_in_second_factor') = 'totp'
  and published_by = (select auth.jwt() ->> 'sub')
);

create policy "Firebase TOTP super admin updates published page layouts"
on public.page_layout_live for update to anon, authenticated
using (
  (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  and (select auth.jwt() ->> 'adminRole') = 'super_admin'
  and (select auth.jwt() -> 'firebase' ->> 'sign_in_second_factor') = 'totp'
  and published_by = (select auth.jwt() ->> 'sub')
)
with check (
  (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
  and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
  and (select auth.jwt() ->> 'adminRole') = 'super_admin'
  and (select auth.jwt() -> 'firebase' ->> 'sign_in_second_factor') = 'totp'
  and published_by = (select auth.jwt() ->> 'sub')
);
