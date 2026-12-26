-- Unified in-app notification inbox and broadcast delivery audit log.
-- Designed for Supabase Free Tier + Firebase Spark (FCM HTTP v1) without Blaze Cloud Functions.

create table if not exists public.app_notifications (
  id uuid primary key default gen_random_uuid(),
  audience text not null default 'global'
    check (audience in ('global', 'user')),
  target_uid text,
  category text not null
    check (category in ('transaksi', 'promo', 'pengumuman', 'voucher')),
  title text not null check (char_length(trim(title)) between 1 and 140),
  body text not null check (char_length(trim(body)) between 1 and 1000),
  status text not null default 'info'
    check (status in ('info', 'sukses', 'gagal')),
  route_target text not null default '',
  idempotency_key text not null unique,
  created_by text not null,
  created_at timestamptz not null default now(),
  constraint app_notifications_audience_target_check check (
    (audience = 'global' and target_uid is null)
    or (audience = 'user' and target_uid is not null and char_length(trim(target_uid)) > 0)
  )
);

create index if not exists app_notifications_global_created_idx
  on public.app_notifications (audience, category, created_at desc);

create index if not exists app_notifications_user_created_idx
  on public.app_notifications (target_uid, category, created_at desc)
  where target_uid is not null;

create table if not exists public.notification_deliveries (
  id uuid primary key default gen_random_uuid(),
  notification_id uuid not null references public.app_notifications(id) on delete cascade,
  push_requested boolean not null default false,
  sent_count integer not null default 0 check (sent_count >= 0),
  failed_count integer not null default 0 check (failed_count >= 0),
  pruned_tokens integer not null default 0 check (pruned_tokens >= 0),
  created_at timestamptz not null default now()
);

create index if not exists notification_deliveries_notification_idx
  on public.notification_deliveries (notification_id, created_at desc);

alter table public.app_notifications enable row level security;
alter table public.notification_deliveries enable row level security;

drop policy if exists "read own or global app notifications" on public.app_notifications;
create policy "read own or global app notifications"
  on public.app_notifications for select to anon, authenticated
  using (
    (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
    and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
    and (
      audience = 'global'
      or target_uid = (select auth.jwt() ->> 'sub')
    )
  );

-- Clients can only read their own or global notifications.
-- Writes and delivery logs are strictly server-only (service_role).
revoke all on public.app_notifications from anon, authenticated;
grant select on public.app_notifications to anon, authenticated;
revoke all on public.notification_deliveries from anon, authenticated;
