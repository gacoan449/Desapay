-- Centralized append-only admin audit log replacing 15 Firestore auditAdminFirestoreWrite triggers.
-- All admin mutations executed by Supabase Edge Functions record an entry here via service_role.

create table if not exists public.admin_audit_logs (
  id uuid primary key default gen_random_uuid(),
  actor_uid text not null,
  actor_role text not null,
  action text not null check (char_length(trim(action)) between 1 and 100),
  resource_type text not null check (char_length(trim(resource_type)) between 1 and 80),
  resource_id text not null check (char_length(trim(resource_id)) between 1 and 180),
  before_state jsonb,
  after_state jsonb,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists admin_audit_logs_created_idx
  on public.admin_audit_logs (created_at desc);

create index if not exists admin_audit_logs_resource_idx
  on public.admin_audit_logs (resource_type, resource_id, created_at desc);

create or replace function public.reject_admin_audit_log_mutation()
returns trigger
language plpgsql
set search_path = pg_catalog
as $$
begin
  raise exception 'admin_audit_logs_append_only';
end;
$$;

revoke execute on function public.reject_admin_audit_log_mutation() from public, anon, authenticated;

drop trigger if exists admin_audit_logs_append_only on public.admin_audit_logs;
create trigger admin_audit_logs_append_only
  before update or delete on public.admin_audit_logs
  for each row execute function public.reject_admin_audit_log_mutation();

alter table public.admin_audit_logs enable row level security;

-- Server-only writes; reads restricted to verified super_admin with TOTP second factor.
revoke all on public.admin_audit_logs from anon, authenticated;
grant select on public.admin_audit_logs to anon, authenticated;

drop policy if exists "super admin totp read audit logs" on public.admin_audit_logs;
create policy "super admin totp read audit logs"
  on public.admin_audit_logs for select to anon, authenticated
  using (
    (select auth.jwt() ->> 'iss') = 'https://securetoken.google.com/desapay-9918f'
    and (select auth.jwt() ->> 'aud') = 'desapay-9918f'
    and coalesce((select auth.jwt() ->> 'adminRole'), (select auth.jwt() ->> 'role'), '') = 'super_admin'
    and coalesce((select auth.jwt() -> 'firebase' ->> 'sign_in_second_factor'), '') = 'totp'
  );

-- Optional Free-Tier pg_cron schedule for Digiflazz pending reconciliation (every 5 minutes).
-- Requires extensions `pg_cron` and `pg_net` plus Vault secrets:
--   - `reconcile_edge_url` (e.g. https://<project-ref>.supabase.co/functions/v1/reconcile-digiflazz)
--   - `reconcile_cron_secret` (matching Edge Function secret `RECONCILE_CRON_SECRET`)
-- Uncomment once secrets are configured in Supabase Dashboard -> Vault:
--
-- select cron.schedule(
--   'desapay-reconcile-digiflazz-5m',
--   '*/5 * * * *',
--   $$
--   select net.http_post(
--     url := (select decrypted_secret from vault.decrypted_secrets where name = 'reconcile_edge_url'),
--     headers := jsonb_build_object(
--       'Content-Type', 'application/json',
--       'x-reconcile-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'reconcile_cron_secret')
--     ),
--     body := jsonb_build_object('source', 'pg_cron', 'limit', 20)
--   );
--   $$
-- );
