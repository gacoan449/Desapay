create table if not exists public.user_integrations (
 id bigint generated always as identity primary key,
 user_id text not null check(length(user_id) between 1 and 128),
 provider text not null check(provider in ('github')),
 access_token text not null,
 github_username text,
 scopes text[] not null default '{}',
 is_active boolean not null default true,
 updated_at timestamptz not null default now(),
 created_at timestamptz not null default now(),
 unique(user_id,provider)
);
alter table public.user_integrations enable row level security;
revoke all on public.user_integrations from anon,authenticated;
grant all on public.user_integrations to service_role;
create table if not exists public.github_oauth_states(
 state_hash text primary key check(length(state_hash)=64),
 user_id text not null check(length(user_id) between 1 and 128),
 expires_at timestamptz not null,
 created_at timestamptz not null default now()
);
alter table public.github_oauth_states enable row level security;
revoke all on public.github_oauth_states from anon,authenticated;
grant all on public.github_oauth_states to service_role;
create or replace function public.consume_github_oauth_state(p_state_hash text) returns text
language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_user_id text;
begin
 delete from public.github_oauth_states where state_hash=p_state_hash and expires_at>now() returning user_id into v_user_id;
 return v_user_id;
end; $$;
revoke all on function public.consume_github_oauth_state(text) from public,anon,authenticated;
grant execute on function public.consume_github_oauth_state(text) to service_role;
create or replace function public.cleanup_github_oauth_states() returns integer
language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_count integer;
begin
 delete from public.github_oauth_states where expires_at<=now();
 get diagnostics v_count=row_count;
 return v_count;
end; $$;
revoke all on function public.cleanup_github_oauth_states() from public,anon,authenticated;
grant execute on function public.cleanup_github_oauth_states() to service_role;