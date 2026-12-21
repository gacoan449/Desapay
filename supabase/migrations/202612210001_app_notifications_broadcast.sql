create table if not exists public.app_notifications (
  id uuid primary key default gen_random_uuid(),
  audience text not null check (audience in ('global', 'user')),
  target_uid text,
  category text not null check (category in ('transaksi', 'promo', 'pengumuman', 'voucher')),
  title text not null check (char_length(btrim(title)) between 1 and 120),
  body text not null check (char_length(btrim(body)) between 1 and 2000),
  status text not null default 'info' check (status in ('info', 'sukses', 'gagal')),
  visible_in_inbox boolean not null default true,
  route_target text not null default 'notifications',
  idempotency_key text not null unique check (char_length(idempotency_key) between 8 and 160),
  created_by text not null,
  created_at timestamptz not null default now(),
  constraint app_notifications_audience_target_check check (
    (audience = 'global' and target_uid is null) or
    (audience = 'user' and target_uid is not null and char_length(target_uid) between 1 and 128)
  )
);

create index if not exists app_notifications_created_at_idx
  on public.app_notifications (created_at desc);
create index if not exists app_notifications_target_created_at_idx
  on public.app_notifications (target_uid, created_at desc)
  where audience = 'user';

create table if not exists public.notification_deliveries (
  id uuid primary key default gen_random_uuid(),
  notification_id uuid not null references public.app_notifications(id) on delete cascade,
  push_requested boolean not null default false,
  sent_count integer not null default 0 check (sent_count >= 0),
  failed_count integer not null default 0 check (failed_count >= 0),
  pruned_tokens integer not null default 0 check (pruned_tokens >= 0),
  created_at timestamptz not null default now(),
  constraint notification_deliveries_notification_unique unique (notification_id)
);

alter table public.app_notifications enable row level security;
alter table public.notification_deliveries enable row level security;

revoke all on public.app_notifications from anon, authenticated;
revoke all on public.notification_deliveries from anon, authenticated;
-- Firebase ID tokens are forwarded by the app without a Supabase role claim,
-- so PostgREST resolves them as anon. The signed Firebase issuer/audience
-- checks in the SELECT policy are the authorization boundary.
grant select on public.app_notifications to anon, authenticated;
grant all on public.app_notifications to service_role;
grant all on public.notification_deliveries to service_role;

drop policy if exists app_notifications_read_own_or_global on public.app_notifications;
create policy app_notifications_read_own_or_global
  on public.app_notifications
  for select
  to anon, authenticated
  using (
    (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
    and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
    and visible_in_inbox = true
    and (
      audience = 'global'
      or (audience = 'user' and target_uid = (select auth.jwt() ->> 'sub'))
    )
  );

drop policy if exists notification_deliveries_server_only on public.notification_deliveries;
-- No client policy: only service_role can access delivery accounting.

-- Enable Supabase Realtime for live inbox updates when the standard publication exists.
do $do$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
       where pubname = 'supabase_realtime'
         and schemaname = 'public'
         and tablename = 'app_notifications'
     ) then
    alter publication supabase_realtime add table public.app_notifications;
  end if;
end;
$do$;
