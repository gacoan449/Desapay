-- Apply ONLY in the separate Supabase connector-vault project, never production.
create table if not exists public.user_supabase_connections (
 firebase_uid text primary key,
 project_ref text,
 token_ciphertext text not null,
 token_iv text not null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
alter table public.user_supabase_connections alter column project_ref drop not null;
alter table public.user_supabase_connections enable row level security;
revoke all on table public.user_supabase_connections from anon, authenticated;
grant all on table public.user_supabase_connections to service_role;

create table if not exists public.user_supabase_oauth_states (
 state_hash text primary key,
 firebase_uid text not null,
 verifier_ciphertext text not null,
 verifier_iv text not null,
 expires_at timestamptz not null,
 created_at timestamptz not null default now()
);
alter table public.user_supabase_oauth_states enable row level security;
revoke all on table public.user_supabase_oauth_states from anon, authenticated;
grant all on table public.user_supabase_oauth_states to service_role;
