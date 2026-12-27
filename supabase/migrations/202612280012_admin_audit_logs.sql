create table if not exists public.admin_audit_logs (
  id uuid primary key default gen_random_uuid(),
  actor_uid text not null check (char_length(actor_uid) between 1 and 128),
  actor_role text not null check (char_length(actor_role) between 1 and 40),
  action text not null check (char_length(action) between 1 and 100),
  resource_type text not null default 'admin' check (char_length(resource_type) between 1 and 100),
  resource_id text,
  target_uid text,
  outcome text not null default 'REQUESTED' check (char_length(outcome) between 1 and 30),
  request_id text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists admin_audit_logs_created_at_idx
  on public.admin_audit_logs (created_at desc, id desc);
create index if not exists admin_audit_logs_actor_idx
  on public.admin_audit_logs (actor_uid, created_at desc);

alter table public.admin_audit_logs enable row level security;
revoke all on public.admin_audit_logs from public, anon, authenticated;
grant select on public.admin_audit_logs to anon, authenticated;
grant insert on public.admin_audit_logs to service_role;
revoke update, delete, truncate on public.admin_audit_logs from public, anon, authenticated, service_role;

drop policy if exists admin_audit_logs_super_admin_totp_read on public.admin_audit_logs;
create policy admin_audit_logs_super_admin_totp_read
on public.admin_audit_logs
for select to anon, authenticated
using (
  (select auth.jwt() ->> 'adminRole') = 'super_admin'
  and (select auth.jwt() -> 'firebase' ->> 'sign_in_second_factor') = 'totp'
  and (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-staging'
  and (select auth.jwt() ->> 'aud') = 'desapay-staging'
);

create or replace function public.reject_admin_audit_mutation()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  raise exception 'admin_audit_logs_are_append_only' using errcode = '42501';
end;
$$;
drop trigger if exists admin_audit_logs_no_update_delete on public.admin_audit_logs;
create trigger admin_audit_logs_no_update_delete
before update or delete on public.admin_audit_logs
for each row execute function public.reject_admin_audit_mutation();
drop trigger if exists admin_audit_logs_no_truncate on public.admin_audit_logs;
create trigger admin_audit_logs_no_truncate
before truncate on public.admin_audit_logs
for each statement execute function public.reject_admin_audit_mutation();
revoke all on function public.reject_admin_audit_mutation() from public, anon, authenticated;
