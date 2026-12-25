-- Apply ONLY in the separate Supabase connector-vault project, never production.
create table if not exists public.user_supabase_connections (
 firebase_uid text primary key,
 project_ref text not null,
 token_ciphertext text not null,
 token_iv text not null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
alter table public.user_supabase_connections enable row level security;
revoke all on table public.user_supabase_connections from anon, authenticated;
grant all on table public.user_supabase_connections to service_role;
